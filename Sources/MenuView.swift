import SwiftUI

/// What the menu bar icon shows next to the earbuds symbol.
enum MenuBarDisplay: String, CaseIterable, Identifiable {
    case icon, lowest, both

    static let key = "menuBarDisplay"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .icon: "Icon only"
        case .lowest: "Battery percentage"
        case .both: "Left and right battery"
        }
    }
}

struct MenuBarLabel: View {
    @ObservedObject var buds: Buds
    @AppStorage(MenuBarDisplay.key) private var display = MenuBarDisplay.lowest

    private var text: String? {
        guard buds.phase == .connected else { return nil }
        switch display {
        case .icon:
            return nil
        case .lowest:
            return buds.battery.lowest.map { "\($0)%" }
        case .both:
            if let l = buds.battery.left, let r = buds.battery.right, l > 0, r > 0 { return "\(l) · \(r)" }
            return buds.battery.lowest.map { "\($0)%" }
        }
    }

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "earbuds")
            if let text { Text(text).monospacedDigit() }
        }
        .accessibilityLabel("BudsBar")
        .accessibilityValue(buds.phase == .connected
                            ? (buds.battery.lowest.map { "\($0) percent" } ?? "Connected") : "Not connected")
    }
}

/// The popover under the menu bar icon: the things you change many times a day.
struct MenuView: View {
    @EnvironmentObject var buds: Buds
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss

    private var wearText: String {
        if buds.battery.leftCharging && buds.battery.rightCharging { return "Charging in the case" }
        return switch (buds.leftInEar, buds.rightInEar) {
        case (true, true): "Both in ears"
        case (true, false): "Left in ear"
        case (false, true): "Right in ear"
        case (false, false): "Not in ears"
        default: "Connected"
        }
    }

    private var eqChoices: [Choice] {
        buds.eqBuiltIn.map { Choice(Int($0), EQ.name($0)) } + buds.eqCustom.map { Choice(Int($0.id), $0.name) }
    }

    private var eqName: String {
        guard let id = buds.eqCurrent else { return "–" }
        return buds.eqCustom.first { $0.id == id }?.name ?? EQ.name(id)
    }

    private var spatialName: String {
        Buds.spatialModes.first { $0.code == buds.spatialMode }?.title ?? "–"
    }

    private var adaptiveAwareness: Bool {
        buds.noiseMode == .awareness && buds.noiseLevel == Buds.awarenessAdaptive
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if buds.phase == .connected {
                HStack(spacing: 10) {
                    Image(systemName: "earbuds")
                        .font(.system(size: 17, weight: .medium))
                        .frame(width: 34, height: 34)
                        .background(Color.primary.opacity(0.08), in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text(buds.deviceName).font(.headline).lineLimit(1)
                        Text(wearText).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)

                BatteryRow()
                    .padding(.vertical, 12)
                    .padding(.horizontal, 8)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 8) {
                    MenuHeading("Noise Control")
                    NoiseControl()
                    if adaptiveAwareness, let strength = buds.awarenessStrength {
                        CompactStrengthSlider(value: strength)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    MenuHeading("Sound")
                    HStack(spacing: 8) {
                        MenuTile(symbol: "slider.vertical.3", title: "Equalizer", value: eqName) {
                            Picker("Equalizer", selection: Binding(get: { buds.eqCurrent.map(Int.init) ?? -1 },
                                                                   set: { buds.selectEQ(UInt8($0)) })) {
                                ForEach(eqChoices) { Text($0.title).tag($0.code) }
                            }
                            .pickerStyle(.inline)
                            .labelsHidden()
                        }
                        .disabled(buds.eqCurrent == nil)
                        MenuTile(symbol: "person.spatialaudio.fill", title: "Spatial Audio", value: spatialName,
                                 highlighted: (buds.spatialMode ?? 0) != 0) {
                            Picker("Spatial Audio", selection: Binding(get: { buds.spatialMode ?? -1 },
                                                                       set: { buds.setSpatialMode($0) })) {
                                ForEach(Buds.spatialModes) { Text($0.title).tag($0.code) }
                            }
                            .pickerStyle(.inline)
                            .labelsHidden()
                        }
                        .disabled(buds.spatialMode == nil)
                    }
                    HStack(spacing: 8) {
                        ToggleTile(symbol: "bolt.fill", title: "Low Latency", isOn: buds.lowLatency) {
                            buds.setLowLatency($0)
                        }
                        ToggleTile(symbol: "speaker.wave.2.fill", title: "Adaptive Volume",
                                   isOn: buds.features[.adaptiveVolume]) {
                            buds.setFeature(.adaptiveVolume, $0)
                        }
                    }
                }
            } else {
                StatusCard(compact: true)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            Divider()
            HStack {
                Button("Settings…") {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                    dismiss()
                }
                .keyboardShortcut(",")
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
            }
            .buttonStyle(.borderless)
        }
        .padding(14)
        .frame(width: 336)
    }
}

private struct MenuHeading: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 2)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The look shared by the popover's tiles: a round symbol, a small title and the current value.
private struct TileLabel: View {
    let symbol: String
    let title: String
    let value: String
    let highlighted: Bool
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 28, height: 28)
                .background(highlighted ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.primary.opacity(0.1)),
                            in: Circle())
                .foregroundStyle(highlighted ? Color.white : Color.primary)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Text(value).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.tail)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .opacity(enabled ? 1 : 0.5)
    }
}

/// A tile that opens a menu of choices.
private struct MenuTile<Items: View>: View {
    let symbol: String
    let title: String
    let value: String
    var highlighted = false
    @ViewBuilder let items: () -> Items

    var body: some View {
        Menu(content: items) {
            TileLabel(symbol: symbol, title: title, value: value, highlighted: highlighted)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}

/// A tile that turns one setting on or off.
private struct ToggleTile: View {
    let symbol: String
    let title: String
    let isOn: Bool?
    let set: (Bool) -> Void

    var body: some View {
        Button {
            set(!(isOn ?? false))
        } label: {
            TileLabel(symbol: symbol, title: title, value: isOn == nil ? "–" : isOn! ? "On" : "Off",
                      highlighted: isOn == true)
        }
        .buttonStyle(.plain)
        .disabled(isOn == nil)
        .accessibilityLabel(title)
        .accessibilityValue(isOn == true ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

/// Adaptive awareness strength without a label, for the popover. Saved when the slider is released.
private struct CompactStrengthSlider: View {
    @EnvironmentObject var buds: Buds
    let value: Int
    @State private var draft: Double = 5

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "speaker.fill")
            Slider(value: $draft, in: 0...10) { editing in
                if !editing, Int(draft.rounded()) != value { buds.setAwarenessStrength(Int(draft.rounded())) }
            }
            .controlSize(.small)
            .accessibilityLabel("Awareness strength")
            Image(systemName: "speaker.wave.3.fill")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .help("How much outside sound Adaptive awareness lets in")
        .onAppear { draft = Double(value) }
        .onChange(of: value) { draft = Double(value) }
    }
}
