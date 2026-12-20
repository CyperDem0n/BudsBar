import SwiftUI
import ServiceManagement

enum Pane: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case sound = "Sound"
    case gestures = "Gestures"
    case fit = "Fit & Find"
    case devices = "Devices"
    case general = "General"
    case about = "About"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .overview: "earbuds"
        case .sound: "slider.vertical.3"
        case .gestures: "hand.tap"
        case .fit: "ear"
        case .devices: "laptopcomputer.and.iphone"
        case .general: "gearshape"
        case .about: "info.circle"
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var buds: Buds
    @State private var pane: Pane? = .overview

    var body: some View {
        NavigationSplitView {
            List(Pane.allCases, selection: $pane) { pane in
                Label(pane.rawValue, systemImage: pane.symbol).tag(pane)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180, max: 220)
        } detail: {
            Group {
                if pane == .about {
                    AboutPane()
                } else if pane == .general {
                    GeneralPane()
                } else if buds.phase != .connected {
                    StatusCard()
                } else {
                    switch pane ?? .overview {
                    case .overview: OverviewPane()
                    case .sound: SoundPane()
                    case .gestures: GesturesPane()
                    case .fit: FitPane()
                    case .devices: DevicesPane()
                    case .general: GeneralPane()
                    case .about: AboutPane()
                    }
                }
            }
            .navigationTitle(pane?.rawValue ?? "BudsBar")
            .toolbar {
                ToolbarItem {
                    Button { buds.refresh() } label: { Label("Reload from Earbuds", systemImage: "arrow.clockwise") }
                        .help("Read every setting from the earbuds again")
                        .disabled(buds.phase != .connected)
                }
            }
        }
        .frame(minWidth: 680, minHeight: 480)
    }
}

// MARK: - Overview

struct OverviewPane: View {
    @EnvironmentObject var buds: Buds

    var body: some View {
        Form {
            Section("Battery") {
                BatteryRow().padding(.vertical, 6)
            }
            Section("Noise Control") {
                NoiseControl().padding(.vertical, 4)
                if buds.noiseMode == .awareness, buds.noiseLevel == Buds.awarenessAdaptive,
                   let strength = buds.awarenessStrength {
                    AwarenessStrengthSlider(value: strength)
                }
                SettingToggle(title: "Noise cancelling with one earbud",
                              detail: "Keep cancelling on when only one earbud is in your ear.",
                              value: buds.features[.cancelInOneEar]) { buds.setFeature(.cancelInOneEar, $0) }
            }
            Section("Listening") {
                SettingToggle(title: "Pause when an earbud is taken out",
                              value: buds.autoPause) { buds.setAutoPause($0) }
                SettingToggle(title: "Adaptive volume",
                              detail: "Turns the volume up in noisy places and back down when it gets quiet.",
                              value: buds.features[.adaptiveVolume]) { buds.setFeature(.adaptiveVolume, $0) }
                SettingToggle(title: "Conversation awareness",
                              detail: "Lets the outside in and lowers the volume when you start talking.",
                              value: buds.features[.conversationAwareness]) { buds.setFeature(.conversationAwareness, $0) }
            }
            Section("Battery Care") {
                SettingToggle(title: "Smart charge",
                              detail: "Waits to finish charging until you usually need the earbuds, which is easier on the battery.",
                              value: buds.features[.smartCharge]) { buds.setFeature(.smartCharge, $0) }
            }
        }
        .formStyle(.grouped)
    }
}

/// Strength of Adaptive awareness, saved when the slider is released.
struct AwarenessStrengthSlider: View {
    @EnvironmentObject var buds: Buds
    let value: Int
    @State private var draft: Double = 5

    var body: some View {
        Slider(value: $draft, in: 0...10, step: 1) {
            Text("Awareness strength")
            Text("How much outside sound Adaptive awareness lets in.")
        } minimumValueLabel: {
            Image(systemName: "speaker.fill").accessibilityLabel("Less")
        } maximumValueLabel: {
            Image(systemName: "speaker.wave.3.fill").accessibilityLabel("More")
        } onEditingChanged: { editing in
            if !editing, Int(draft) != value { buds.setAwarenessStrength(Int(draft)) }
        }
        .onAppear { draft = Double(value) }
        .onChange(of: value) { draft = Double(value) }
    }
}

// MARK: - General

/// How the app behaves on this Mac. Nothing here is stored on the earbuds.
struct GeneralPane: View {
    @AppStorage(MenuBarDisplay.key) private var menuBar = MenuBarDisplay.lowest
    @AppStorage(BatteryAlerts.enabledKey) private var alerts = true
    @AppStorage(BatteryAlerts.thresholdKey) private var threshold = 20
    @State private var alertsBlocked = false
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("Menu Bar") {
                Picker("Show", selection: $menuBar) {
                    ForEach(MenuBarDisplay.allCases) { Text($0.title).tag($0) }
                }
                Toggle(isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin)) {
                    Text("Open at login")
                    if let loginError { Text(loginError).foregroundStyle(.red) }
                }
            }

            Section {
                Toggle("Notify when the battery is low", isOn: $alerts)
                Picker("Notify at", selection: $threshold) {
                    ForEach([10, 15, 20, 30], id: \.self) { Text("\($0)%").tag($0) }
                }
                .disabled(!alerts)
                if alerts && alertsBlocked {
                    LabeledContent {
                        Button("Open Notification Settings") {
                            NSWorkspace.shared.open(URL(string:
                                "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
                        }
                    } label: {
                        Label("Notifications are turned off for BudsBar.", systemImage: "bell.slash")
                    }
                }
            } header: {
                Text("Battery")
            } footer: {
                Text("You get one notification when an earbud or the case drops to this level, and no more until it has been charged.")
            }

            Section {
                ForEach(HotKeyAction.allCases) { ShortcutRow(action: $0) }
            } header: {
                Text("Keyboard Shortcuts")
            } footer: {
                Text("These work in any app. Click a shortcut, then press the keys you want. Press Delete to clear it.")
            }

            Section {
                LabeledContent {
                    Button("Open Shortcuts") {
                        NSWorkspace.shared.open(URL(string: "shortcuts://")!)
                    }
                } label: {
                    Text("Shortcuts and Siri")
                    Text("Switch noise control, pick an equalizer preset, set spatial audio or check the battery from the Shortcuts app and Siri.")
                }
            } header: {
                Text("Automation")
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: checkAlerts)
        .onChange(of: alerts) {
            if alerts { BatteryAlerts.shared.askPermission { _ in checkAlerts() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in checkAlerts() }
    }

    private func checkAlerts() {
        BatteryAlerts.shared.allowed { alertsBlocked = !$0 }
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "Couldn't change this. Move the app to Applications and try again."
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

// MARK: - Fit & Find

struct FitPane: View {
    @EnvironmentObject var buds: Buds

    private var bothIn: Bool { buds.leftInEar == true && buds.rightInEar == true }

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    Button(buds.fit == .running ? "Testing…" : (buds.fit == .idle ? "Start" : "Test Again")) {
                        buds.startFitTest()
                    }
                    .disabled(buds.fit == .running || !bothIn)
                } label: {
                    Text("Tip fit test")
                    Text(bothIn ? "Plays a short sound to check how well the tips seal."
                                : "Put both earbuds in your ears to start.")
                }
                switch buds.fit {
                case .idle, .running: EmptyView()
                case .failed: Label("The earbuds didn't send a result. Try again.", systemImage: "exclamationmark.triangle")
                case .noisy: Label("It's too noisy here for a reliable result. Try again somewhere quieter.",
                                   systemImage: "exclamationmark.triangle")
                case .done(let left, let right):
                    FitResultRow(side: "Left", good: left)
                    FitResultRow(side: "Right", good: right)
                }
                ChoicePicker(title: "Tip type", choices: Buds.tipChoices, value: buds.tipType) { buds.setTipType($0) }
            } header: {
                Text("Fit")
            } footer: {
                Text("Lets the earbuds adjust their sound and noise cancelling to the tips you use.")
            }

            Section {
                ForEach(Side.allCases, id: \.self) { side in
                    RingRow(side: side, inEar: side == .left ? buds.leftInEar : buds.rightInEar)
                }
            } header: {
                Text("Find Earbuds")
            } footer: {
                Text("Makes an earbud ring so you can find it. It's loud, so you can't ring one that's in your ear. Ringing stops after a minute.")
            }

            if let volume = buds.caseVolume {
                Section {
                    SettingToggle(title: "Case open tone", value: buds.caseToneOn) { buds.setCaseTone(on: $0) }
                    CaseVolumeSlider(value: volume)
                } header: {
                    Text("Charging Case")
                } footer: {
                    Text("Put both earbuds in the case and leave the lid open for the case to pick up a change.")
                }
            }
        }
        .formStyle(.grouped)
        .onDisappear { buds.stopRinging() }
    }
}

struct FitResultRow: View {
    let side: String
    let good: Bool

    var body: some View {
        LabeledContent(side) {
            Label(good ? "Good fit" : "Poor fit. Reseat it or try a different tip size.",
                  systemImage: good ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(good ? .green : .orange)
        }
    }
}

struct RingRow: View {
    @EnvironmentObject var buds: Buds
    let side: Side
    let inEar: Bool?

    var body: some View {
        let ringing = buds.ringing[side] == true
        LabeledContent {
            Button(ringing ? "Stop" : "Ring") { buds.setRinging(side, !ringing) }
                .disabled(inEar == true && !ringing)
        } label: {
            Text("\(side.title) earbud")
            if ringing { Text("Ringing…") } else if inEar == true { Text("In your ear") }
        }
    }
}

/// Charging case tone volume, saved when the slider is released.
struct CaseVolumeSlider: View {
    @EnvironmentObject var buds: Buds
    let value: Int
    @State private var draft: Double = 15

    var body: some View {
        Slider(value: $draft, in: 0...15, step: 1) {
            Text("Case tone volume")
        } minimumValueLabel: {
            Image(systemName: "speaker.fill").accessibilityLabel("Quieter")
        } maximumValueLabel: {
            Image(systemName: "speaker.wave.3.fill").accessibilityLabel("Louder")
        } onEditingChanged: { editing in
            if !editing, Int(draft) != value { buds.setCaseTone(volume: Int(draft)) }
        }
        .onAppear { draft = Double(value) }
        .onChange(of: value) { draft = Double(value) }
    }
}

// MARK: - Sound

struct SoundPane: View {
    @EnvironmentObject var buds: Buds

    private var currentCustom: CustomEQ? {
        buds.eqCustom.first { $0.id == buds.eqCurrent }
    }

    var body: some View {
        Form {
            Section("Equalizer") {
                Picker("Preset", selection: Binding(get: { buds.eqCurrent ?? 0 }, set: { buds.selectEQ($0) })) {
                    ForEach(buds.eqBuiltIn, id: \.self) { Text(EQ.name($0)).tag($0) }
                    if !buds.eqCustom.isEmpty {
                        Divider()
                        ForEach(buds.eqCustom) { Text($0.name).tag($0.id) }
                    }
                    if let current = buds.eqCurrent, !buds.eqBuiltIn.contains(current),
                       !buds.eqCustom.contains(where: { $0.id == current }) {
                        Text(EQ.name(current)).tag(current)
                    }
                }
                .disabled(buds.eqCurrent == nil)

                if let custom = currentCustom {
                    CustomEQEditor(eq: custom).id(custom.id)
                }
                LabeledContent {
                    Button("New Custom Preset") { buds.createCustomEQ() }
                        .disabled(buds.eqCustom.count >= EQ.maxCustom || buds.eqCurrent == nil)
                } label: {
                    Text("Custom presets")
                    Text("\(buds.eqCustom.count) of \(EQ.maxCustom) saved on the earbuds")
                }
            }
            Section("Spatial Audio") {
                ChoicePicker(title: "Mode", choices: Buds.spatialModes, value: buds.spatialMode) {
                    buds.setSpatialMode($0)
                }
                ChoicePicker(title: "Sound stage", choices: Buds.spatialEffects, value: buds.spatialEffect) {
                    buds.setSpatialEffect($0)
                }
                .disabled(buds.spatialMode == 0)
            }
            Section("Connection") {
                Picker(selection: Binding(get: { buds.preferQuality ?? false }, set: { buds.setPreferQuality($0) })) {
                    Text("Stable connection").tag(false)
                    Text("Sound quality").tag(true)
                } label: {
                    Text("Prioritize")
                }
                .disabled(buds.preferQuality == nil)
                SettingToggle(title: "Low latency",
                              detail: "Less delay between picture and sound, for games and video.",
                              value: buds.lowLatency) { buds.setLowLatency($0) }
            }
        }
        .formStyle(.grouped)
    }
}

/// Ten sliders for the active custom preset. Changes are saved to the earbuds when a slider is released.
struct CustomEQEditor: View {
    @EnvironmentObject var buds: Buds
    let eq: CustomEQ
    @State private var bands: [Double] = []
    @State private var name = ""
    @State private var confirmDelete = false

    private func save() {
        var updated = eq
        updated.bands = bands.map { Int($0.rounded()) }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { updated.name = trimmed }
        if updated != eq { buds.updateCustomEQ(updated) }
    }

    private func load() {
        bands = eq.bands.map(Double.init)
        name = eq.name
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(bands.indices, id: \.self) { index in
                    VStack(spacing: 4) {
                        Text(String(format: "%+.1f", bands[index] / 10))
                            .font(.system(size: 9)).monospacedDigit().foregroundStyle(.secondary)
                        BandSlider(value: $bands[index], onRelease: save)
                            .frame(height: 130)
                            .accessibilityLabel("\(EQ.bandLabels[safe: index] ?? "") hertz")
                        Text(EQ.bandLabels[safe: index] ?? "")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            HStack {
                TextField("Name", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 200)
                    .onSubmit(save)
                Spacer()
                Button("Flat") {
                    bands = bands.map { _ in 0 }
                    save()
                }
                Button("Delete", role: .destructive) { confirmDelete = true }
            }
        }
        .padding(.vertical, 6)
        .onAppear(perform: load)
        .onChange(of: eq) { load() }
        .confirmationDialog("Delete “\(eq.name)” from the earbuds?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { buds.deleteCustomEQ(eq) }
        }
    }
}

struct BandSlider: View {
    @Binding var value: Double          // -60...60
    let onRelease: () -> Void

    var body: some View {
        GeometryReader { geo in
            let height = geo.size.height
            let y = (1 - (value + 60) / 120) * (height - 14) + 7
            ZStack {
                Capsule().fill(.quaternary).frame(width: 4)
                Rectangle().fill(.tertiary).frame(width: 10, height: 1)
                Capsule().fill(Color.accentColor)
                    .frame(width: 4, height: abs(y - height / 2))
                    .position(x: geo.size.width / 2, y: (y + height / 2) / 2)
                Circle().fill(.white)
                    .shadow(color: .black.opacity(0.3), radius: 1.5, y: 0.5)
                    .frame(width: 14, height: 14)
                    .position(x: geo.size.width / 2, y: y)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    let fraction = 1 - (drag.location.y - 7) / (height - 14)
                    let raw = max(-60, min(60, fraction * 120 - 60))
                    value = abs(raw) < 3 ? 0 : (raw / 5).rounded() * 5     // half-dB steps, snapping to flat
                }
                .onEnded { _ in onRelease() })
        }
        .accessibilityValue(String(format: "%+.1f decibels", value / 10))
        .accessibilityAdjustableAction { direction in
            value = max(-60, min(60, value + (direction == .increment ? 5 : -5)))
            onRelease()
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

// MARK: - Gestures

struct GesturesPane: View {
    @EnvironmentObject var buds: Buds

    private func picker(_ title: String, _ gesture: Gesture) -> some View {
        ChoicePicker(title: title, choices: gesture.choices, value: buds.gestures[gesture]) {
            buds.setGesture(gesture, $0)
        }
    }

    var body: some View {
        Form {
            Section("Pinch") {
                picker("Pinch once", .pinchOnce)
                picker("Pinch twice", .pinchTwice)
                picker("Pinch three times", .pinchThrice)
            }
            Section("Pinch & Hold") {
                picker("Left earbud", .pinchHoldLeft)
                picker("Right earbud", .pinchHoldRight)
                picker("Noise control cycles through", .cycle)
            }
            Section("Swipe") {
                picker("Swipe up or down", .swipe)
            }
            Section {
                SettingToggle(title: "Head control", value: buds.features[.headControl]) {
                    buds.setFeature(.headControl, $0)
                }
                ChoicePicker(title: "Nod head", choices: Buds.nodChoices, value: buds.headNod) { buds.setHeadNod($0) }
                    .disabled(buds.features[.headControl] != true)
                ChoicePicker(title: "Shake head", choices: Buds.shakeChoices, value: buds.headShake) { buds.setHeadShake($0) }
                    .disabled(buds.features[.headControl] != true)
            } header: {
                Text("Head Control")
            } footer: {
                Text("Nod to pick up a call, shake your head to decline it.")
            }
            Section("During a Call") {
                picker("Pinch once", .callPinchOnce)
                picker("Pinch twice", .callPinchTwice)
                picker("Double-tap", .doubleTapCall)
            }
            Section("Tap") {
                picker("Double-tap", .doubleTap)
                picker("Triple-tap left", .tripleTapLeft)
                picker("Triple-tap right", .tripleTapRight)
            }
            Section("Press & Hold") {
                picker("Left earbud", .longTapLeft)
                picker("Right earbud", .longTapRight)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Devices

struct DevicesPane: View {
    @EnvironmentObject var buds: Buds
    @State private var unpairing: LinkedDevice?

    var body: some View {
        Form {
            Section {
                SettingToggle(title: "Connect to two devices at once",
                              detail: "Stay connected to two devices and switch to whichever is playing.",
                              value: buds.dualConnect) { buds.setDualConnect($0) }
            }
            Section("Paired With These Earbuds") {
                if buds.linkedDevices.isEmpty {
                    Text("No devices reported yet.").foregroundStyle(.secondary)
                }
                ForEach(buds.linkedDevices) { device in
                    HStack(spacing: 10) {
                        Image(systemName: device.isThisMac || device.isComputer ? "laptopcomputer" : "iphone")
                            .font(.title3)
                            .foregroundStyle(device.connected ? Color.accentColor : Color.secondary)
                            .frame(width: 26)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 5) {
                                Text(device.name)
                                if device.preferred {
                                    Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow)
                                        .help("Preferred device")
                                }
                            }
                            Text(status(device)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !device.isThisMac {
                            Button(device.connected ? "Disconnect" : "Connect") {
                                buds.perform(device.connected ? .disconnect : .connect, on: device)
                            }
                        }
                        Menu {
                            Toggle("Connect Automatically", isOn: Binding(
                                get: { device.autoConnect },
                                set: { buds.perform($0 ? .autoConnectOn : .autoConnectOff, on: device) }))
                            Toggle("Preferred Device", isOn: Binding(
                                get: { device.preferred },
                                set: { buds.setPreferred($0 ? device : nil) }))
                            if !device.isThisMac {
                                Divider()
                                Button("Unpair…", role: .destructive) { unpairing = device }
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .accessibilityLabel("More options for \(device.name)")
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Unpair “\(unpairing?.name ?? "")” from the earbuds?",
                            isPresented: Binding(get: { unpairing != nil }, set: { if !$0 { unpairing = nil } }),
                            presenting: unpairing) { device in
            Button("Unpair", role: .destructive) { buds.perform(.unpair, on: device) }
        } message: { _ in
            Text("You will need to pair that device with the earbuds again to use them with it.")
        }
    }

    private func status(_ device: LinkedDevice) -> String {
        var parts: [String] = []
        if device.isThisMac { parts.append("This Mac") }
        parts.append(device.playing ? "Playing" : device.connected ? "Connected" : "Not connected")
        return parts.joined(separator: " · ")
    }
}

// MARK: - About

struct AboutPane: View {
    @EnvironmentObject var buds: Buds
    @State private var showLog = false

    var body: some View {
        Form {
            if buds.phase == .connected {
                Section("Earbuds") {
                    LabeledContent("Name", value: buds.deviceName)
                    LabeledContent("Model", value: buds.model ?? "–")
                    LabeledContent("Firmware", value: buds.firmware ?? "–")
                    LabeledContent("Hardware", value: buds.hardware ?? "–")
                    LabeledContent("Serial number", value: buds.serial ?? "–")
                }
                if !buds.voiceLanguages.isEmpty {
                    Section {
                        LabeledContent("Voice prompt language") {
                            Menu("Change…") {
                                ForEach(buds.voiceLanguages, id: \.self) { code in
                                    Button(Locale.current.localizedString(forIdentifier: code) ?? code) {
                                        buds.setVoiceLanguage(code)
                                    }
                                }
                            }
                            .fixedSize()
                        }
                    } footer: {
                        Text("The earbuds don't report which language is set, so none is shown as selected.")
                    }
                }
            }
            Section {
                Button("Show Bluetooth Log…") { showLog = true }
            } footer: {
                Text("BudsBar is an independent, open-source app that builds on what the OpenFreebuds project worked out about these earbuds. It is not made or endorsed by HUAWEI.")
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showLog) { LogSheet(log: buds.log) }
    }
}

struct LogSheet: View {
    @ObservedObject var log: LogStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(log.lines.enumerated()), id: \.offset) { index, line in
                            Text(line).font(.system(size: 11, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(index)
                        }
                    }
                    .padding(10)
                }
                .onAppear { proxy.scrollTo(log.lines.count - 1) }
            }
            Divider()
            HStack {
                Button("Copy All") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(log.lines.joined(separator: "\n"), forType: .string)
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 640, height: 420)
    }
}
