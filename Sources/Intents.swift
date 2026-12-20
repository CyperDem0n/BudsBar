import AppIntents

// Actions for the Shortcuts app, Spotlight and Siri. They run inside the menu bar app,
// which macOS starts in the background when it isn't already running.

enum IntentFailure: Error, CustomLocalizedStringResourceConvertible {
    case notConnected, unknownPreset

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notConnected: "The earbuds aren't connected to this Mac."
        case .unknownPreset: "The earbuds don't have that equalizer preset."
        }
    }
}

@MainActor
private func connectedBuds() async throws -> Buds {
    let buds = Buds.shared
    buds.start()
    // The app may have been started just for this, so give the Bluetooth link time to come up.
    for _ in 0..<60 {
        if buds.phase == .connected, buds.noiseMode != nil, buds.battery.lowest != nil { return buds }
        if buds.phase == .noDevice || buds.phase == .unauthorized || buds.phase == .bluetoothOff { break }
        try await Task.sleep(for: .milliseconds(250))
    }
    throw IntentFailure.notConnected
}

/// Waits for the earbuds to confirm a change.
@MainActor
private func settled(_ done: () -> Bool) async {
    for _ in 0..<20 where !done() {
        try? await Task.sleep(for: .milliseconds(150))
    }
}

// MARK: Noise control

enum NoiseModeOption: String, AppEnum {
    case off, cancelling, awareness

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Noise Control Mode"
    static let caseDisplayRepresentations: [NoiseModeOption: DisplayRepresentation] = [
        .off: "Off",
        .cancelling: "Noise Cancelling",
        .awareness: "Awareness",
    ]

    var mode: NoiseMode {
        switch self {
        case .off: .off
        case .cancelling: .cancelling
        case .awareness: .awareness
        }
    }
}

struct SetNoiseControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Noise Control"
    static let description = IntentDescription("Switches your earbuds between noise cancelling, awareness and off.")

    @Parameter(title: "Mode")
    var mode: NoiseModeOption

    static var parameterSummary: some ParameterSummary {
        Summary("Set noise control to \(\.$mode)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let buds = try await connectedBuds()
        buds.setNoiseMode(mode.mode)
        await settled { buds.noiseLevel != nil }
        return .result()
    }
}

struct ToggleNoiseControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Switch Between Cancelling and Awareness"
    static let description = IntentDescription("Turns on awareness when noise cancelling is on, and noise cancelling otherwise.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<NoiseModeOption> {
        let buds = try await connectedBuds()
        let next: NoiseModeOption = buds.noiseMode == .cancelling ? .awareness : .cancelling
        buds.setNoiseMode(next.mode)
        await settled { buds.noiseLevel != nil }
        return .result(value: next)
    }
}

// MARK: Battery

struct GetBatteryIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Earbuds Battery Level"
    static let description = IntentDescription("Returns the battery percentage of the earbud with the least charge.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let buds = try await connectedBuds()
        let battery = buds.battery
        var parts: [String] = []
        if let v = battery.left, v > 0 { parts.append("left \(v)%") }
        if let v = battery.right, v > 0 { parts.append("right \(v)%") }
        if let v = battery.caseLevel, v > 0 { parts.append("case \(v)%") }
        let text = parts.isEmpty ? "The earbuds didn't report a battery level." : parts.joined(separator: ", ").capitalizedFirst + "."
        return .result(value: battery.lowest ?? 0, dialog: IntentDialog(stringLiteral: text))
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

// MARK: Equalizer

struct EQPreset: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Equalizer Preset"
    static let defaultQuery = EQPresetQuery()

    let id: Int
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct EQPresetQuery: EntityQuery {
    /// Presets the earbuds report, or the standard list while they aren't connected.
    @MainActor
    private var all: [EQPreset] {
        let buds = Buds.shared
        let builtIn = buds.eqBuiltIn.isEmpty ? EQ.order : buds.eqBuiltIn
        return builtIn.map { EQPreset(id: Int($0), name: EQ.name($0)) }
            + buds.eqCustom.map { EQPreset(id: Int($0.id), name: $0.name) }
    }

    @MainActor
    func entities(for identifiers: [Int]) async throws -> [EQPreset] {
        let known = all
        return identifiers.map { id in
            known.first { $0.id == id } ?? EQPreset(id: id, name: EQ.name(UInt8(clamping: id)))
        }
    }

    @MainActor
    func suggestedEntities() async throws -> [EQPreset] { all }
}

struct SetEqualizerIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Equalizer Preset"
    static let description = IntentDescription("Chooses one of the earbuds' built-in or custom equalizer presets.")

    @Parameter(title: "Preset")
    var preset: EQPreset

    static var parameterSummary: some ParameterSummary {
        Summary("Set the equalizer to \(\.$preset)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let buds = try await connectedBuds()
        await settled { !buds.eqBuiltIn.isEmpty }
        let id = UInt8(clamping: preset.id)
        guard buds.eqBuiltIn.contains(id) || buds.eqCustom.contains(where: { $0.id == id }) else {
            throw IntentFailure.unknownPreset
        }
        buds.selectEQ(id)
        await settled { buds.eqCurrent == id }
        return .result()
    }
}

// MARK: Spatial audio

enum SpatialOption: String, AppEnum {
    case off, fixed, headTracking

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Spatial Audio Mode"
    static let caseDisplayRepresentations: [SpatialOption: DisplayRepresentation] = [
        .off: "Off",
        .fixed: "Fixed",
        .headTracking: "Head Tracking",
    ]

    var code: Int {
        switch self {
        case .off: 0
        case .fixed: 2
        case .headTracking: 1
        }
    }
}

struct SetSpatialAudioIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Spatial Audio"
    static let description = IntentDescription("Turns spatial audio off, or on with or without head tracking.")

    @Parameter(title: "Mode")
    var mode: SpatialOption

    static var parameterSummary: some ParameterSummary {
        Summary("Set spatial audio to \(\.$mode)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let buds = try await connectedBuds()
        buds.setSpatialMode(mode.code)
        await settled { buds.spatialMode == mode.code }
        return .result()
    }
}

// MARK: Ready-made shortcuts for Spotlight and Siri

struct BudsShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SetNoiseControlIntent(),
                    phrases: ["Set \(.applicationName) noise control",
                              "Set \(.applicationName) to \(\.$mode)"],
                    shortTitle: "Noise Control", systemImageName: "waveform.slash")
        AppShortcut(intent: ToggleNoiseControlIntent(),
                    phrases: ["Switch \(.applicationName) noise control"],
                    shortTitle: "Cancelling ⇄ Awareness", systemImageName: "arrow.left.arrow.right")
        AppShortcut(intent: GetBatteryIntent(),
                    phrases: ["\(.applicationName) battery", "How much battery do my \(.applicationName) have"],
                    shortTitle: "Battery Level", systemImageName: "battery.75percent")
    }
}
