import SwiftUI

@main
enum Main {
    static func main() {
        if let i = CommandLine.arguments.firstIndex(of: "--gesture"), CommandLine.arguments.count > i + 2,
           let code = Int(CommandLine.arguments[i + 2]) {
            SelfTest.setGesture(CommandLine.arguments[i + 1], code)
        } else if CommandLine.arguments.contains("--selftest") {
            SelfTest.run()
        } else if CommandLine.arguments.contains("--intents") {
            IntentTest.run()
        } else if CommandLine.arguments.contains("--dump") {
            dumpState()
        } else if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), CommandLine.arguments.count > i + 1 {
            snapshot(to: CommandLine.arguments[i + 1])
        } else {
            BudsBarApp.main()
        }
    }

    /// `BudsBar --snapshot <folder>` connects and saves a picture of every screen. For checking layout.
    private static func snapshot(to folder: String) {
        _ = NSApplication.shared
        let buds = Buds()
        buds.start()
        RunLoop.main.run(until: Date().addingTimeInterval(9))
        func save<V: View>(_ name: String, _ view: V, _ size: NSSize?) {
            let host = NSHostingView(rootView: view.environmentObject(buds))
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size ?? host.fittingSize),
                                  styleMask: [.titled], backing: .buffered, defer: false)
            window.contentView = host
            window.setFrameOrigin(NSPoint(x: -4000, y: -4000))
            window.orderBack(nil)
            RunLoop.main.run(until: Date().addingTimeInterval(1))
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
            window.orderOut(nil)
        }
        let pane = NSSize(width: 560, height: 760)
        save("menu", MenuView().background(Color(nsColor: .windowBackgroundColor)), nil)
        HUD.shared.show(symbol: NoiseMode.cancelling.symbol, title: NoiseMode.cancelling.longTitle)
        if let hud = NSApp.windows.first(where: { $0 is NSPanel })?.contentView,
           let rep = hud.bitmapImageRepForCachingDisplay(in: hud.bounds) {
            hud.cacheDisplay(in: hud.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: folder).appendingPathComponent("hud.png"))
        }
        save("overview", OverviewPane(), pane)
        save("sound", SoundPane(), pane)
        save("gestures", GesturesPane(), NSSize(width: 560, height: 980))
        save("devices", DevicesPane(), pane)
        save("fit", FitPane(), pane)
        save("eq-editor", Form { CustomEQEditor(eq: CustomEQ(id: 100, name: "Custom 1",
                                                            bands: [40, 25, 10, 0, -15, -30, 0, 20, 45, 60])) }
            .formStyle(.grouped), NSSize(width: 560, height: 320))
        save("general", GeneralPane(), pane)
        save("about", AboutPane(), pane)
        save("window", SettingsView(), NSSize(width: 760, height: 600))
    }

    /// `BudsBar --dump` connects, prints what the earbuds report, and exits. For troubleshooting from Terminal.
    private static func dumpState() {
        let buds = Buds()
        buds.start()
        RunLoop.main.run(until: Date().addingTimeInterval(12))
        print(buds.log.lines.joined(separator: "\n"))
        print("""

        phase: \(buds.phase)
        device: \(buds.deviceName), model \(buds.model ?? "?"), firmware \(buds.firmware ?? "?")
        battery: \(buds.battery)
        in ear: left \(String(describing: buds.leftInEar)), right \(String(describing: buds.rightInEar))
        noise: \(String(describing: buds.noiseMode)) level \(String(describing: buds.noiseLevel))
        auto pause: \(String(describing: buds.autoPause)), features: \(buds.features)
        low latency: \(String(describing: buds.lowLatency)), prefer quality: \(String(describing: buds.preferQuality))
        spatial: mode \(String(describing: buds.spatialMode)) effect \(String(describing: buds.spatialEffect))
        eq: current \(String(describing: buds.eqCurrent)), built in \(buds.eqBuiltIn), custom \(buds.eqCustom)
        dual connect: \(String(describing: buds.dualConnect))
        devices: \(buds.linkedDevices.map { "\($0.name)\($0.isThisMac ? " (this Mac)" : "")\($0.connected ? " connected" : "")" })
        gestures: \(buds.gestures.map { "\($0.key.rawValue)=\($0.value)" }.sorted())
        languages: \(buds.voiceLanguages)
        """)
    }
}

struct BudsBarApp: App {
    @StateObject private var buds: Buds
    private let firstLaunch: Bool

    init() {
        let model = Buds.shared
        model.start()
        Services.start(model)
        _buds = StateObject(wrappedValue: model)
        firstLaunch = !UserDefaults.standard.bool(forKey: "launchedBefore")
        UserDefaults.standard.set(true, forKey: "launchedBefore")
    }

    var body: some Scene {
        MenuBarExtra {
            MenuView().environmentObject(buds)
        } label: {
            MenuBarLabel(buds: buds)
        }
        .menuBarExtraStyle(.window)

        Window("BudsBar", id: "main") {
            SettingsView().environmentObject(buds)
        }
        .defaultSize(width: 760, height: 600)
        // The window shows itself the first time only; after that the app lives in the menu bar.
        .defaultLaunchBehavior(firstLaunch ? .presented : .suppressed)
    }
}
