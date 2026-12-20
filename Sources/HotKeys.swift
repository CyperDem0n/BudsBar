import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Things a global keyboard shortcut can do.
enum HotKeyAction: String, CaseIterable, Identifiable {
    case toggleNoise, cancelling, awareness, noiseOff

    var id: String { rawValue }
    var title: String {
        switch self {
        case .toggleNoise: "Switch between Cancelling and Awareness"
        case .cancelling: "Noise cancelling"
        case .awareness: "Awareness"
        case .noiseOff: "Noise control off"
        }
    }
    /// Stable number the system hands back when the keys are pressed.
    fileprivate var number: UInt32 { UInt32(HotKeyAction.allCases.firstIndex(of: self)! + 1) }
}

struct KeyCombo: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32      // Carbon modifier mask
    var label: String          // "⌃⌥N", built when the shortcut was recorded
}

/// System-wide keyboard shortcuts. Uses the Carbon hot key service, which needs no Accessibility permission.
final class HotKeys: ObservableObject {
    static let shared = HotKeys()

    @Published private(set) var combos: [HotKeyAction: KeyCombo] = [:]
    var perform: (HotKeyAction) -> Void = { _ in }

    private var registered: [HotKeyAction: EventHotKeyRef] = [:]
    private var installed = false
    private let signature: OSType = 0x4642_4453   // 'FBDS'

    private init() {
        for action in HotKeyAction.allCases {
            if let data = UserDefaults.standard.data(forKey: key(action)),
               let combo = try? JSONDecoder().decode(KeyCombo.self, from: data) {
                combos[action] = combo
            }
        }
    }

    private func key(_ action: HotKeyAction) -> String { "hotkey." + action.rawValue }

    /// Starts listening. Safe to call more than once.
    func install() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            if let action = HotKeyAction.allCases.first(where: { $0.number == id.id }) {
                DispatchQueue.main.async { HotKeys.shared.perform(action) }
            }
            return noErr
        }, 1, &spec, nil, nil)
        resume()
    }

    /// Assigns, replaces or (with nil) removes a shortcut. Returns false when the system refuses the keys,
    /// which happens when another app already holds them.
    @discardableResult
    func set(_ combo: KeyCombo?, for action: HotKeyAction) -> Bool {
        unregister(action)
        guard let combo else {
            combos[action] = nil
            UserDefaults.standard.removeObject(forKey: key(action))
            return true
        }
        // One set of keys can only do one thing.
        for (other, existing) in combos where other != action
            && existing.keyCode == combo.keyCode && existing.modifiers == combo.modifiers {
            set(nil, for: other)
        }
        guard register(action, combo) else {
            if let previous = combos[action] { register(action, previous) }
            return false
        }
        combos[action] = combo
        UserDefaults.standard.set(try? JSONEncoder().encode(combo), forKey: key(action))
        return true
    }

    /// Lets go of every shortcut while a new one is being recorded, so pressing an existing one doesn't fire it.
    func suspend() {
        for action in HotKeyAction.allCases { unregister(action) }
    }

    func resume() {
        guard installed else { return }
        for (action, combo) in combos where registered[action] == nil { register(action, combo) }
    }

    /// For the log: which shortcuts the system accepted.
    var summary: String {
        combos.isEmpty ? "none set" : HotKeyAction.allCases.compactMap { action in
            combos[action].map { "\($0.label) \(registered[action] != nil ? "active" : "refused") (\(action.rawValue))" }
        }.joined(separator: ", ")
    }

    @discardableResult
    private func register(_ action: HotKeyAction, _ combo: KeyCombo) -> Bool {
        guard installed else { return true }
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(combo.keyCode, combo.modifiers, EventHotKeyID(signature: signature, id: action.number),
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        registered[action] = ref
        return true
    }

    private func unregister(_ action: HotKeyAction) {
        if let ref = registered.removeValue(forKey: action) { UnregisterEventHotKey(ref) }
    }
}

extension KeyCombo {
    /// Builds a shortcut from a key press. Nil when the press can't be a global shortcut:
    /// it needs ⌘, ⌃ or ⌥ (or to be a function key), so it can't swallow ordinary typing.
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let functionKeys: Set<Int> = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
                                      kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19]
        let code = Int(event.keyCode)
        guard !flags.intersection([.command, .control, .option]).isEmpty || functionKeys.contains(code) else { return nil }

        var carbon: UInt32 = 0
        var label = ""
        if flags.contains(.control) { carbon |= UInt32(controlKey); label += "⌃" }
        if flags.contains(.option) { carbon |= UInt32(optionKey); label += "⌥" }
        if flags.contains(.shift) { carbon |= UInt32(shiftKey); label += "⇧" }
        if flags.contains(.command) { carbon |= UInt32(cmdKey); label += "⌘" }

        let named: [Int: String] = [
            kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "⎋",
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
            kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
            kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13",
            kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19",
        ]
        if let name = named[code] {
            label += name
        } else if let typed = event.characters(byApplyingModifiers: []), !typed.isEmpty {
            label += typed.uppercased()
        } else {
            return nil
        }
        self.init(keyCode: UInt32(code), modifiers: carbon, label: label)
    }
}

// MARK: - Recording a shortcut

/// One settings row: the action's name and a field that records its shortcut.
struct ShortcutRow: View {
    let action: HotKeyAction
    @ObservedObject private var keys = HotKeys.shared
    @State private var recording = false
    @State private var problem: String?
    @State private var monitor: Any?

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                Button(action: toggle) {
                    Text(recording ? "Press keys…" : (keys.combos[action]?.label ?? "Add Shortcut"))
                        .font(keys.combos[action] != nil && !recording ? .system(.body, design: .rounded).weight(.medium) : .body)
                        .foregroundStyle(recording ? AnyShapeStyle(.tint)
                                         : keys.combos[action] == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                        .frame(minWidth: 96)
                }
                .help(recording ? "Press the new shortcut, or Esc to cancel" : "Click, then press the keys to use")
                if keys.combos[action] != nil && !recording {
                    Button {
                        keys.set(nil, for: action)
                        problem = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Remove this shortcut")
                    .accessibilityLabel("Remove shortcut for \(action.title)")
                }
            }
        } label: {
            Text(action.title)
            if let problem { Text(problem).foregroundStyle(.red) }
        }
        .onDisappear(perform: stop)
    }

    private func toggle() {
        if recording { stop() } else { start() }
    }

    private func start() {
        problem = nil
        recording = true
        keys.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let plain = event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
            if plain && Int(event.keyCode) == kVK_Escape {
                stop()
            } else if plain && (Int(event.keyCode) == kVK_Delete || Int(event.keyCode) == kVK_ForwardDelete) {
                stop()
                keys.set(nil, for: action)
            } else if let combo = KeyCombo(event: event) {
                stop()
                if !keys.set(combo, for: action) {
                    problem = "\(combo.label) is used by another app. Try different keys."
                }
            } else {
                problem = "Include ⌘, ⌃ or ⌥."
            }
            return nil
        }
    }

    private func stop() {
        guard recording else { return }
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        keys.resume()
    }
}

// MARK: - On-screen confirmation

/// A short-lived bezel that confirms what a keyboard shortcut just did, since no window is open to show it.
final class HUD {
    static let shared = HUD()
    private var panel: NSPanel?
    private var run = 0

    func show(symbol: String, title: String, detail: String? = nil) {
        let size = NSSize(width: 200, height: 172)
        let panel = self.panel ?? {
            let p = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.level = .statusBar
            p.ignoresMouseEvents = true
            p.hidesOnDeactivate = false
            p.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
            self.panel = p
            return p
        }()

        let blur = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.wantsLayer = true
        blur.layer?.cornerRadius = 26
        blur.layer?.cornerCurve = .continuous
        blur.layer?.masksToBounds = true
        let host = NSHostingView(rootView: HUDContent(symbol: symbol, title: title, detail: detail))
        host.frame = blur.bounds
        host.autoresizingMask = [.width, .height]
        blur.addSubview(host)
        panel.contentView = blur

        let screen = NSScreen.main?.visibleFrame ?? .zero
        panel.setFrame(NSRect(x: screen.midX - size.width / 2, y: screen.minY + 120, width: size.width, height: size.height),
                       display: true)
        run += 1
        let current = run
        if !panel.isVisible { panel.alphaValue = 0 }
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; panel.animator().alphaValue = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { [weak self] in
            guard let self, self.run == current else { return }
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.35; panel.animator().alphaValue = 0 },
                                                 completionHandler: { if self.run == current { panel.orderOut(nil) } })
        }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: [title, detail].compactMap { $0 }.joined(separator: ", "),
                                        .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}

private struct HUDContent: View {
    let symbol: String
    let title: String
    let detail: String?

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 52, weight: .regular))
                .frame(height: 68)
            VStack(spacing: 2) {
                Text(title).font(.system(size: 15, weight: .semibold))
                if let detail { Text(detail).font(.system(size: 12)).foregroundStyle(.secondary) }
            }
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(.primary)
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
