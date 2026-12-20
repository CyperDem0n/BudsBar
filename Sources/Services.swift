import AppKit
import Combine
import UserNotifications

/// What the app does in the background while it sits in the menu bar:
/// keyboard shortcuts and low-battery notifications.
enum Services {
    private static var watchers: Set<AnyCancellable> = []

    static func start(_ buds: Buds) {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [BatteryAlerts.enabledKey: true, BatteryAlerts.thresholdKey: 20])
        // Carry over the older on/off setting for the battery level in the menu bar.
        if defaults.object(forKey: "showBatteryInMenuBar") != nil, defaults.object(forKey: MenuBarDisplay.key) == nil {
            let shown = defaults.bool(forKey: "showBatteryInMenuBar")
            defaults.set((shown ? MenuBarDisplay.lowest : .icon).rawValue, forKey: MenuBarDisplay.key)
        }

        HotKeys.shared.perform = { run($0, on: buds) }
        HotKeys.shared.install()
        buds.log.add("Keyboard shortcuts: \(HotKeys.shared.summary)")

        BatteryAlerts.shared.log = { [weak buds] in buds?.log.add($0) }
        if BatteryAlerts.enabled { BatteryAlerts.shared.askPermission() }
        buds.$battery.removeDuplicates()
            .sink { [weak buds] battery in
                guard let buds, buds.phase == .connected else { return }
                BatteryAlerts.shared.check(battery, deviceName: buds.deviceName)
            }
            .store(in: &watchers)
    }

    private static func run(_ action: HotKeyAction, on buds: Buds) {
        guard buds.phase == .connected else {
            HUD.shared.show(symbol: "earbuds", title: "Not Connected", detail: buds.deviceName)
            return
        }
        let mode: NoiseMode = switch action {
        case .toggleNoise: buds.noiseMode == .cancelling ? .awareness : .cancelling
        case .cancelling: .cancelling
        case .awareness: .awareness
        case .noiseOff: .off
        }
        buds.log.add("Keyboard shortcut: \(action.rawValue)")
        buds.setNoiseMode(mode)
        HUD.shared.show(symbol: mode.symbol, title: mode.longTitle)
    }
}

extension NoiseMode {
    /// Name that makes sense on its own, away from the "Noise Control" heading.
    var longTitle: String {
        switch self {
        case .off: "Noise Control Off"
        case .cancelling: "Noise Cancelling"
        case .awareness: "Awareness"
        }
    }
}

/// Posts one notification when an earbud or the case runs low, and stays quiet until it has been charged again.
final class BatteryAlerts {
    static let shared = BatteryAlerts()
    static let enabledKey = "lowBatteryAlerts"
    static let thresholdKey = "lowBatteryThreshold"
    static var enabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }
    static var threshold: Int { UserDefaults.standard.integer(forKey: thresholdKey) }

    var log: (String) -> Void = { _ in }
    private var warned: Set<String> = []

    /// Decides what, if anything, is newly low. Kept apart from posting so it can be checked on its own.
    func newlyLow(_ battery: Battery, threshold: Int) -> [(part: String, level: Int)] {
        let parts: [(String, Int?, Bool)] = [
            ("Left", battery.left, battery.leftCharging),
            ("Right", battery.right, battery.rightCharging),
            ("Case", battery.caseLevel, battery.caseCharging),
        ]
        var fresh: [(String, Int)] = []
        for (part, level, charging) in parts {
            guard let level, level > 0 else { continue }       // 0 means the earbuds don't know
            if charging || level > threshold + 5 {
                warned.remove(part)                              // charged again: the next dip counts
            } else if level <= threshold, !warned.contains(part) {
                warned.insert(part)
                fresh.append((part, level))
            }
        }
        return fresh
    }

    func check(_ battery: Battery, deviceName: String) {
        guard BatteryAlerts.enabled else { return }
        let fresh = newlyLow(battery, threshold: BatteryAlerts.threshold)
        guard !fresh.isEmpty else { return }

        let content = UNMutableNotificationContent()
        let onlyCase = fresh.allSatisfy { $0.part == "Case" }
        content.title = onlyCase ? "Charging case battery low" : "\(deviceName) battery low"
        content.body = fresh.map { "\($0.part) \($0.level)%" }.joined(separator: " · ")
        content.sound = .default
        // One id per kind, so a newer level replaces the older banner instead of stacking.
        let request = UNNotificationRequest(identifier: onlyCase ? "low-case" : "low-earbuds", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { [log] error in
            DispatchQueue.main.async {
                log(error.map { "Low battery notification failed: \($0.localizedDescription)" }
                    ?? "Low battery notification: \(content.body)")
            }
        }
    }

    func askPermission(_ done: ((Bool) -> Void)? = nil) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            DispatchQueue.main.async { done?(granted) }
        }
    }

    /// Whether macOS will actually show our notifications.
    func allowed(_ done: @escaping (Bool) -> Void) {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            DispatchQueue.main.async { done(settings.authorizationStatus != .denied) }
        }
    }
}
