import SwiftUI

// MARK: - Battery

struct BatteryCell: View {
    let symbol: String
    let label: String
    let level: Int?
    let charging: Bool
    var note: String?

    private var known: Bool { (level ?? 0) > 0 }
    private var tint: Color {
        guard let level, known else { return .secondary }
        return level <= 15 ? .red : level <= 30 ? .orange : .green
    }

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.1), lineWidth: 4.5)
                Circle()
                    .trim(from: 0, to: known ? CGFloat(level!) / 100 : 0)
                    .stroke(tint, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.4), value: level)
                Image(systemName: symbol)
                    .font(.system(size: 19))
                    .foregroundStyle(known ? .primary : .tertiary)
            }
            .frame(width: 52, height: 52)
            .padding(.bottom, 2)
            HStack(spacing: 2) {
                Text(known ? "\(level!)%" : "–")
                    .font(.system(.body, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                if charging && known {
                    Image(systemName: "bolt.fill").font(.caption2).foregroundStyle(.green)
                }
            }
            Text(note ?? label)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) battery")
        .accessibilityValue(known ? "\(level!) percent\(charging ? ", charging" : "")" : "unknown")
    }
}

struct BatteryRow: View {
    @EnvironmentObject var buds: Buds

    private func wear(_ inEar: Bool?, _ side: String) -> String {
        guard let inEar else { return side }
        return inEar ? "\(side) · in ear" : side
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            BatteryCell(symbol: "earbud.left", label: "Left", level: buds.battery.left,
                        charging: buds.battery.leftCharging, note: wear(buds.leftInEar, "Left"))
            BatteryCell(symbol: "earbud.right", label: "Right", level: buds.battery.right,
                        charging: buds.battery.rightCharging, note: wear(buds.rightInEar, "Right"))
            BatteryCell(symbol: "earbuds.case", label: "Case", level: buds.battery.caseLevel,
                        charging: buds.battery.caseCharging)
        }
    }
}

// MARK: - Noise control

struct NoiseControl: View {
    @EnvironmentObject var buds: Buds

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                ForEach(NoiseMode.allCases) { mode in
                    let selected = buds.noiseMode == mode
                    Button {
                        buds.setNoiseMode(mode)
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: mode.symbol).font(.system(size: 17)).frame(height: 20)
                            Text(mode.title).font(.caption)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(selected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary),
                                    in: RoundedRectangle(cornerRadius: 9))
                        .foregroundStyle(selected ? Color.white : Color.primary)
                        .contentShape(RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            if let mode = buds.noiseMode, !mode.levels.isEmpty {
                Picker(mode == .cancelling ? "Cancelling level" : "Awareness mode",
                       selection: Binding(get: { buds.noiseLevel ?? -100 }, set: { buds.setNoiseLevel($0) })) {
                    ForEach(mode.levels) { Text($0.title).tag($0.code) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
        .disabled(buds.noiseMode == nil)
    }
}

// MARK: - Pickers and toggles bound to the earbuds

/// A picker for a setting that may not have been read yet, or may hold a value this app has no name for.
struct ChoicePicker: View {
    let title: String
    let choices: [Choice]
    let value: Int?
    let set: (Int) -> Void

    private var all: [Choice] {
        guard let value, !choices.contains(where: { $0.code == value }) else { return choices }
        return choices + [Choice(value, "Other (\(value))")]
    }

    var body: some View {
        Picker(title, selection: Binding(get: { value ?? Int.min }, set: set)) {
            ForEach(all) { Text($0.title).tag($0.code) }
        }
        .disabled(value == nil)
    }
}

struct SettingToggle: View {
    let title: String
    var detail: String?
    let value: Bool?
    let set: (Bool) -> Void

    var body: some View {
        Toggle(isOn: Binding(get: { value ?? false }, set: set)) {
            Text(title)
            if let detail { Text(detail) }
        }
        .disabled(value == nil)
    }
}

// MARK: - Not connected

struct StatusCard: View {
    @EnvironmentObject var buds: Buds
    var compact = false

    private var content: (symbol: String, title: String, detail: String) {
        switch buds.phase {
        case .starting:
            ("earbuds", "Starting…", "If macOS asks, allow Bluetooth access.")
        case .unauthorized:
            ("lock.fill", "Bluetooth access is off",
             "Allow BudsBar in System Settings › Privacy & Security › Bluetooth.")
        case .bluetoothOff:
            ("dot.radiowaves.left.and.right", "Bluetooth is off", "Turn on Bluetooth to use your earbuds.")
        case .noDevice:
            ("earbuds", "No FreeBuds paired",
             "Pair your earbuds in System Settings › Bluetooth. They will show up here.")
        case .deviceOffline:
            ("earbuds", "\(buds.deviceName) not connected", "Put them in your ears or open the case, then connect.")
        case .connecting:
            ("earbuds", "Connecting…", buds.deviceName)
        case .failed(let message):
            ("exclamationmark.triangle.fill", "Couldn't connect", message)
        case .connected:
            ("earbuds", buds.deviceName, "Connected")
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: content.symbol)
                .font(.system(size: compact ? 28 : 44))
                .foregroundStyle(.secondary)
            Text(content.title).font(compact ? .headline : .title2.weight(.semibold))
            Text(content.detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            switch buds.phase {
            case .unauthorized:
                Button("Open Bluetooth Privacy Settings") {
                    NSWorkspace.shared.open(URL(string:
                        "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth")!)
                }
            case .noDevice:
                Button("Open Bluetooth Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings")!)
                }
            case .deviceOffline:
                Button("Connect") { buds.connectToMac() }.keyboardShortcut(.defaultAction)
            case .failed:
                Button("Try Again") { buds.retry() }
            case .connecting, .starting:
                ProgressView().controlSize(.small)
            default:
                EmptyView()
            }
        }
        .padding(compact ? 12 : 32)
        .frame(maxWidth: .infinity, maxHeight: compact ? nil : .infinity)
    }
}
