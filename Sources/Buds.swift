import Foundation
import IOBluetooth
import CoreBluetooth

// MARK: - Values

enum Phase: Equatable {
    case starting
    case unauthorized          // Bluetooth permission is off for this app
    case bluetoothOff
    case noDevice              // no FreeBuds paired with this Mac
    case deviceOffline         // paired, not connected to this Mac
    case connecting
    case connected
    case failed(String)
}

enum NoiseMode: UInt8, CaseIterable, Identifiable {
    case off = 0, cancelling = 1, awareness = 2
    var id: UInt8 { rawValue }
    var title: String {
        switch self {
        case .off: "Off"
        case .cancelling: "Cancelling"
        case .awareness: "Awareness"
        }
    }
    var symbol: String {
        switch self {
        case .off: "ear"
        case .cancelling: "waveform.slash"
        case .awareness: "person.wave.2.fill"
        }
    }
    /// Level codes the FreeBuds Pro 5 accepts for this mode.
    var levels: [Choice] {
        switch self {
        case .off: []
        case .cancelling: [Choice(1, "Cozy"), Choice(0, "General"), Choice(2, "Ultra"), Choice(3, "Dynamic")]
        case .awareness: [Choice(2, "Standard"), Choice(1, "Voice boost"), Choice(4, "Adaptive")]
        }
    }
}

struct Choice: Identifiable, Hashable {
    let code: Int
    let title: String
    var id: Int { code }
    init(_ code: Int, _ title: String) { self.code = code; self.title = title }
}

struct Battery: Equatable {
    var left: Int?
    var right: Int?
    var caseLevel: Int?
    var overall: Int?
    var leftCharging = false
    var rightCharging = false
    var caseCharging = false

    /// The lower of the two earbuds, for the menu bar.
    var lowest: Int? {
        [left, right].compactMap { $0 }.filter { $0 > 0 }.min() ?? overall
    }
}

struct LinkedDevice: Identifiable, Equatable {
    let address: [UInt8]       // as the earbuds send it; commands take it back unchanged
    var name: String
    var connected: Bool
    var playing: Bool
    var preferred: Bool
    var autoConnect: Bool
    var isThisMac: Bool
    var isComputer: Bool
    var id: String { address.map { String(format: "%02x", $0) }.joined() }
}

struct CustomEQ: Identifiable, Equatable {
    let id: UInt8
    var name: String
    var bands: [Int]           // ten bands, tenths of a dB, -60...60
}

enum Side: UInt8, CaseIterable {
    case left = 0, right = 1
    var title: String { self == .left ? "Left" : "Right" }
}

enum FitTest: Equatable {
    case idle, running, failed, noisy
    case done(left: Bool, right: Bool)
}

/// Feature switches of command 2BB4. Ids and names are the ones HUAWEI Audio Connect uses.
enum Feature: UInt8 {
    case adaptiveVolume = 2
    case smartCharge = 4
    case cancelInOneEar = 5
    case tipType = 8
    case headControl = 11
    case caseTone = 16
    case spatialAudio = 24
    case conversationAwareness = 27
}

enum Gesture: String, CaseIterable {
    case pinchOnce, pinchTwice, pinchThrice
    case pinchHoldLeft, pinchHoldRight
    case callPinchOnce, callPinchTwice
    case swipe
    case doubleTap, doubleTapCall
    case tripleTapLeft, tripleTapRight
    case longTapLeft, longTapRight
    case cycle

    var choices: [Choice] {
        let off = Choice(-1, "None")
        switch self {
        case .pinchOnce: return [Choice(2, "Play / Pause"), off]
        case .pinchTwice: return [Choice(4, "Next song"), off]
        case .pinchThrice: return [Choice(3, "Previous song"), off]
        case .pinchHoldLeft, .pinchHoldRight:
            return [Choice(6, "Noise control"), Choice(5, "Wake voice assistant"), off]
        case .callPinchOnce: return [Choice(0, "Answer / End call"), off]
        case .callPinchTwice: return [Choice(1, "Reject call"), off]
        case .swipe: return [Choice(0, "Adjust volume"), off]
        case .doubleTap: return [Choice(1, "Play / Pause"), off]
        case .doubleTapCall: return [Choice(0, "Answer / End call"), off]
        case .tripleTapLeft, .tripleTapRight:
            return [Choice(2, "Next song"), Choice(7, "Previous song"), off]
        case .longTapLeft, .longTapRight:
            return [Choice(10, "Noise control"), Choice(0, "Wake voice assistant"), off]
        case .cycle:
            return [Choice(2, "Off, Cancelling, Awareness"), Choice(1, "Off, Cancelling"),
                    Choice(3, "Cancelling, Awareness"), Choice(4, "Off, Awareness")]
        }
    }
}

enum EQ {
    static let symphony: UInt8 = 0xC9
    static let names: [UInt8: String] = [
        5: "Balanced", 9: "Voice", 2: "Bass", symphony: "Classical",
        13: "Movie", 15: "Podcast", 14: "Games", 16: "Impact",
        17: "Adaptive",
        18: "Tchaikovsky Balanced", 19: "Tchaikovsky Theatre",
    ]
    static let order: [UInt8] = [5, 9, 2, symphony, 13, 15, 14, 16, 17, 18, 19]
    static let bandLabels = ["31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
    static let maxCustom = 3
    static let maxNameBytes = 24

    static func name(_ id: UInt8) -> String { names[id] ?? "Preset \(id)" }
}

/// Lines of protocol traffic, for the Diagnostics pane. Kept apart from `Buds` so logging doesn't redraw the UI.
final class LogStore: ObservableObject {
    @Published private(set) var lines: [String] = []
    private let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    /// The same lines also go to ~/Library/Logs/BudsBar.log, started fresh on each launch.
    private let file: FileHandle? = {
        let url = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/BudsBar.log")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        return try? FileHandle(forWritingTo: url)
    }()

    func add(_ text: String) {
        let line = "\(formatter.string(from: Date()))  \(text)"
        lines.append(line)
        if lines.count > 500 { lines.removeFirst(lines.count - 500) }
        file?.write(Data((line + "\n").utf8))
    }
}

// MARK: - Model

final class Buds: NSObject, ObservableObject, CBCentralManagerDelegate {
    /// The one the menu bar app, its keyboard shortcuts and its Shortcuts actions all use.
    static let shared = Buds()

    @Published private(set) var phase: Phase = .starting
    @Published private(set) var deviceName = "FreeBuds"

    @Published private(set) var battery = Battery()
    @Published private(set) var leftInEar: Bool?
    @Published private(set) var rightInEar: Bool?

    @Published private(set) var noiseMode: NoiseMode?
    @Published private(set) var noiseLevel: Int?
    /// How much outside sound Adaptive awareness lets in, 0...10.
    @Published private(set) var awarenessStrength: Int?
    @Published private(set) var headNod: Int?
    /// 1 silicone, 2 memory foam.
    @Published private(set) var tipType: Int?
    /// Charging case tone record: [0] supported, [1] case-open tone on, [2] volume 0...15, [3...] tone ids.
    @Published private(set) var caseTone: [UInt8]?
    @Published private(set) var ringing: [Side: Bool] = [:]
    @Published private(set) var fit = FitTest.idle
    private var fitRun = 0
    @Published private(set) var headShake: Int?

    @Published private(set) var autoPause: Bool?
    @Published private(set) var features: [Feature: Bool] = [:]
    @Published private(set) var lowLatency: Bool?
    @Published private(set) var preferQuality: Bool?
    @Published private(set) var spatialMode: Int?
    @Published private(set) var spatialEffect: Int?

    @Published private(set) var eqCurrent: UInt8?
    @Published private(set) var eqBuiltIn: [UInt8] = []
    @Published private(set) var eqCustom: [CustomEQ] = []

    @Published private(set) var dualConnect: Bool?
    @Published private(set) var linkedDevices: [LinkedDevice] = []

    @Published private(set) var gestures: [Gesture: Int] = [:]

    @Published private(set) var voiceLanguages: [String] = []
    @Published private(set) var model: String?
    @Published private(set) var firmware: String?
    @Published private(set) var hardware: String?
    @Published private(set) var serial: String?

    let log = LogStore()

    private let link = Link()
    private var device: IOBluetoothDevice?
    private var central: CBCentralManager?
    private var ticker: Timer?
    private var lastAttempt = Date.distantPast
    private var lastBatteryRead = Date.distantPast
    private var pendingLinked: [Int: LinkedDevice] = [:]
    private var linkedPublish: Timer?
    private var connectingDevice = false

    static let awarenessAdaptive = 4
    static let tipChoices = [Choice(1, "Silicone tips"), Choice(2, "Memory foam tips")]
    static let nodChoices = [Choice(1, "Answer call"), Choice(0, "None")]
    static let shakeChoices = [Choice(2, "Reject call"), Choice(0, "None")]
    static let spatialModes = [Choice(0, "Off"), Choice(2, "Fixed"), Choice(1, "Head tracking")]
    static let spatialEffects = [Choice(0, "Default"), Choice(1, "Theater"), Choice(2, "Cinema"), Choice(3, "Concert hall")]

    func start() {
        guard ticker == nil else { return }
        link.log = { [weak self] in self?.log.add($0) }
        link.onOpen = { [weak self] error in self?.linkOpened(error) }
        link.onPacket = { [weak self] in self?.handle($0) }
        link.onClosed = { [weak self] in
            self?.log.add("Control channel closed")
            self?.phase = .deviceOffline
            self?.lastAttempt = Date()
        }
        // Asks for Bluetooth permission on first launch and reports when Bluetooth is switched off.
        central = CBCentralManager(delegate: self, queue: .main,
                                   options: [CBCentralManagerOptionShowPowerAlertKey: false])
        ticker = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.tick() }
        tick()
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        tick()
    }

    // MARK: Connection

    private func findDevice() -> IOBluetoothDevice? {
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        let buds = paired.filter { ($0.name ?? "").lowercased().contains("freebuds") }
        return buds.first { $0.isConnected() } ?? buds.first
    }

    private func tick() {
        switch CBCentralManager.authorization {
        case .denied, .restricted:
            link.close()
            phase = .unauthorized
            return
        case .notDetermined:
            phase = .starting       // the permission prompt is on screen
            return
        default:
            break
        }
        if central?.state == .poweredOff {
            link.close()
            phase = .bluetoothOff
            return
        }

        if phase == .connected {
            if device?.isConnected() != true {
                log.add("Earbuds left this Mac")
                link.close()
                phase = .deviceOffline
            } else if Date().timeIntervalSince(lastBatteryRead) > 30 {
                lastBatteryRead = Date()
                link.send(.read(Cmd.battery, [1, 2, 3]), expect: Cmd.battery)
                link.send(.read(Cmd.wearState, [1, 2]), expect: Cmd.wearState)
            }
            return
        }
        if phase == .connecting { return }

        guard let found = findDevice() else {
            phase = .noDevice
            return
        }
        device = found
        deviceName = found.name ?? "FreeBuds"
        guard found.isConnected() else {
            if !connectingDevice { phase = .deviceOffline }
            return
        }
        // After a failure, wait a little before the next try.
        guard Date().timeIntervalSince(lastAttempt) > 5 else { return }
        lastAttempt = Date()
        phase = .connecting
        link.open(found)
    }

    private func linkOpened(_ error: String?) {
        if let error {
            log.add("Connection failed: \(error)")
            phase = .failed(error)
            lastAttempt = Date()
            return
        }
        log.add("Connected to \(deviceName)")
        phase = .connected
        refresh()
    }

    /// Asks macOS to connect the earbuds to this Mac.
    func connectToMac() {
        guard let device, !connectingDevice else { return }
        connectingDevice = true
        phase = .connecting
        DispatchQueue.global(qos: .userInitiated).async {
            let result = device.openConnection()
            DispatchQueue.main.async {
                self.connectingDevice = false
                self.lastAttempt = .distantPast
                if result != kIOReturnSuccess {
                    self.phase = .failed("The earbuds did not connect. Open the case or put them in your ears, then try again.")
                    self.lastAttempt = Date()
                } else {
                    self.phase = .deviceOffline
                    self.tick()
                }
            }
        }
    }

    func retry() {
        lastAttempt = .distantPast
        if case .failed = phase { phase = .deviceOffline }
        tick()
    }

    /// Reads every setting from the earbuds.
    func refresh() {
        guard link.isOpen else { return }
        lastBatteryRead = Date()
        ask(.read(Cmd.battery, [1, 2, 3]))
        ask(.read(Cmd.ancRead, [1, 2]))
        ask(.read(Cmd.wearState, [1, 2]))
        ask(.read(Cmd.info, Array(0..<32)))
        ask(.read(Cmd.eqRead, Array(1...8)))
        ask(Packet(Cmd.feature, [(1, [Feature.spatialAudio.rawValue]), (2, []), (3, [])]))
        ask(.read(Cmd.autoPauseRead, [1]))
        for f in [Feature.adaptiveVolume, .cancelInOneEar, .conversationAwareness, .smartCharge] {
            ask(Packet(Cmd.feature, [(1, [f.rawValue]), (2, [])]))
        }
        ask(Packet(Cmd.feature, [(1, [Feature.headControl.rawValue])]))
        ask(Packet(Cmd.feature, [(1, [Feature.tipType.rawValue]), (2, [])]))
        ask(Packet(Cmd.feature, [(1, [Feature.caseTone.rawValue])]))
        for side in Side.allCases { ask(Packet(Cmd.ringState, [(1, [side.rawValue])])) }
        ask(.read(Cmd.qualityRead, [1]))
        ask(.read(Cmd.lowLatency, [2]))
        ask(.read(Cmd.dualEnabledRead, [1]))
        readLinkedDevices()
        ask(.read(Cmd.doubleTapRead, [1, 2]))
        ask(.read(Cmd.tripleTapRead, [1, 2]))
        ask(.read(Cmd.longTapRead, [1, 2]))
        ask(.read(Cmd.ancCycleRead, [1, 2]))
        ask(.read(Cmd.swipeRead, [1, 2]))
        for (slot, scene) in [(0, 2), (1, 2), (2, 2), (0, 1), (1, 1), (3, 0)] {
            readPinch(slot: UInt8(slot), scene: UInt8(scene))
        }
        ask(.read(Cmd.languageRead, [1, 2]))
    }

    private func ask(_ packet: Packet) {
        link.send(packet, expect: packet.cmd, retries: 1)
    }

    /// Sends a change, waits briefly for the earbuds to confirm, then reads the value back.
    private func change(_ packet: Packet, thenRead read: Packet? = nil) {
        link.send(packet, expect: packet.cmd, timeout: 0.6)
        if let read { ask(read) }
    }

    private func readPinch(slot: UInt8, scene: UInt8) {
        ask(Packet(Cmd.pinchRead, [(1, [slot]), (2, [scene])]))
    }

    private func readLinkedDevices() {
        pendingLinked = [:]
        ask(.read(Cmd.dualList, [1]))
    }

    // MARK: Changes

    func setNoiseMode(_ mode: NoiseMode) {
        noiseMode = mode
        noiseLevel = nil
        // 0xFF keeps the level the earbuds remember for that mode.
        change(Packet(Cmd.ancWrite, [(1, [mode.rawValue, 0xFF])]), thenRead: .read(Cmd.ancRead, [1, 2]))
    }

    func setNoiseLevel(_ level: Int) {
        guard let mode = noiseMode, mode != .off else { return }
        noiseLevel = level
        change(Packet(Cmd.ancWrite, [(1, [mode.rawValue, UInt8(level)])]), thenRead: .read(Cmd.ancRead, [1, 2]))
    }

    /// Sets the strength of Adaptive awareness. This also switches to Awareness › Adaptive, as the official app does.
    func setAwarenessStrength(_ value: Int) {
        let v = max(0, min(10, value))
        awarenessStrength = v
        noiseMode = .awareness
        noiseLevel = Buds.awarenessAdaptive
        change(Packet(Cmd.ancWrite, [(1, [NoiseMode.awareness.rawValue, UInt8(Buds.awarenessAdaptive)]),
                                     (3, [1]), (4, [UInt8(v)])]),
               thenRead: .read(Cmd.ancRead, [1, 2]))
    }

    func setHeadNod(_ code: Int) {
        headNod = code
        setHead(param: 3, code)
    }

    func setHeadShake(_ code: Int) {
        headShake = code
        setHead(param: 4, code)
    }

    private func setHead(param: UInt8, _ code: Int) {
        let id = Feature.headControl.rawValue
        change(Packet(Cmd.feature, [(1, [id]), (param, [UInt8(code)])]), thenRead: Packet(Cmd.feature, [(1, [id])]))
    }

    func setTipType(_ code: Int) {
        tipType = code
        let id = Feature.tipType.rawValue
        change(Packet(Cmd.feature, [(1, [id]), (2, [UInt8(code)])]), thenRead: Packet(Cmd.feature, [(1, [id]), (2, [])]))
    }

    var caseToneOn: Bool? { caseTone.map { $0[1] == 1 } }
    var caseVolume: Int? { caseTone.map { Int($0[2]) } }

    func setCaseTone(on: Bool? = nil, volume: Int? = nil) {
        guard var record = caseTone else { return }
        record[0] = 1
        if let on { record[1] = on ? 1 : 0 }
        if let volume { record[2] = UInt8(max(0, min(15, volume))) }
        caseTone = record
        let id = Feature.caseTone.rawValue
        change(Packet(Cmd.feature, [(1, [id]), (2, record)]), thenRead: Packet(Cmd.feature, [(1, [id])]))
    }

    /// Makes one earbud ring so it can be found. Stops by itself after a minute.
    func setRinging(_ side: Side, _ on: Bool) {
        ringing[side] = on
        change(Packet(Cmd.ringWrite, [(1, [side.rawValue, on ? 0 : 1])]),
               thenRead: Packet(Cmd.ringState, [(1, [side.rawValue])]))
        if on {
            DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in
                if self?.ringing[side] == true { self?.setRinging(side, false) }
            }
        }
    }

    func stopRinging() {
        for side in Side.allCases where ringing[side] == true { setRinging(side, false) }
    }

    /// Plays the test sound in both earbuds; they answer with one result per side.
    func startFitTest() {
        guard fit != .running else { return }
        fit = .running
        fitLeft = nil
        fitRight = nil
        fitRun += 1
        let run = fitRun
        change(Packet(Cmd.fitTest, [(1, [])]))
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            guard let self, self.fitRun == run, self.fit == .running else { return }
            self.finishFit(.failed)
        }
    }

    private var fitLeft: Bool?
    private var fitRight: Bool?

    private func finishFit(_ result: FitTest) {
        fit = result
        change(Packet(Cmd.fitTest, [(3, [])]))
    }

    func setAutoPause(_ on: Bool) {
        autoPause = on
        change(Packet(Cmd.autoPauseWrite, [(1, [on ? 1 : 0])]), thenRead: .read(Cmd.autoPauseRead, [1]))
    }

    func setFeature(_ feature: Feature, _ on: Bool) {
        features[feature] = on
        change(Packet(Cmd.feature, [(1, [feature.rawValue]), (2, [on ? 1 : 0])]),
               thenRead: Packet(Cmd.feature, [(1, [feature.rawValue]), (2, [])]))
    }

    func setSpatialMode(_ code: Int) {
        spatialMode = code
        setSpatial(param: 2, code)
    }

    func setSpatialEffect(_ code: Int) {
        spatialEffect = code
        setSpatial(param: 3, code)
    }

    private func setSpatial(param: UInt8, _ code: Int) {
        let id = Feature.spatialAudio.rawValue
        change(Packet(Cmd.feature, [(1, [id]), (param, [UInt8(code)])]),
               thenRead: Packet(Cmd.feature, [(1, [id]), (2, []), (3, [])]))
    }

    func setPreferQuality(_ on: Bool) {
        preferQuality = on
        change(Packet(Cmd.qualityWrite, [(1, [on ? 1 : 0])]), thenRead: .read(Cmd.qualityRead, [1]))
    }

    func setLowLatency(_ on: Bool) {
        lowLatency = on
        change(Packet(Cmd.lowLatency, [(1, [on ? 1 : 0])]))
        // The earbuds take a moment to switch.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            self?.ask(.read(Cmd.lowLatency, [2]))
        }
    }

    func setGesture(_ gesture: Gesture, _ value: Int) {
        gestures[gesture] = value
        let b = UInt8(bitPattern: Int8(value))
        func pinch(_ slot: UInt8, _ scene: UInt8, _ values: [(UInt8, [UInt8])]) {
            change(Packet(Cmd.pinchWrite, [(1, [slot]), (2, [scene])] + values),
                   thenRead: Packet(Cmd.pinchRead, [(1, [slot]), (2, [scene])]))
        }
        // A per-side gesture is only applied when both sides arrive in one packet:
        // a packet with just one side is stored and read back, but the earbud keeps its old behaviour.
        func both(_ left: Gesture, _ right: Gesture) -> [(UInt8, [UInt8])]? {
            guard let l = gestures[left], let r = gestures[right] else { return nil }
            return [(UInt8(1), [UInt8(bitPattern: Int8(l))]), (UInt8(2), [UInt8(bitPattern: Int8(r))])]
        }
        switch gesture {
        case .pinchOnce: pinch(0, 2, [(3, [b]), (4, [b])])
        case .pinchTwice: pinch(1, 2, [(3, [b]), (4, [b])])
        case .pinchThrice: pinch(2, 2, [(3, [b]), (4, [b])])
        case .callPinchOnce: pinch(0, 1, [(3, [b]), (4, [b])])
        case .callPinchTwice: pinch(1, 1, [(3, [b]), (4, [b])])
        case .pinchHoldLeft, .pinchHoldRight:
            guard let sides = both(.pinchHoldLeft, .pinchHoldRight) else { return }
            pinch(3, 0, [(3, sides[0].1), (4, sides[1].1)])
        case .swipe:
            change(Packet(Cmd.swipeWrite, [(1, [b]), (2, [b])]), thenRead: .read(Cmd.swipeRead, [1, 2]))
        case .doubleTap:
            change(Packet(Cmd.doubleTapWrite, [(1, [b]), (2, [b])]), thenRead: .read(Cmd.doubleTapRead, [1, 2]))
        case .doubleTapCall:
            change(Packet(Cmd.doubleTapWrite, [(4, [b])]), thenRead: .read(Cmd.doubleTapRead, [1, 2]))
        case .tripleTapLeft, .tripleTapRight:
            guard let sides = both(.tripleTapLeft, .tripleTapRight) else { return }
            change(Packet(Cmd.tripleTapWrite, sides), thenRead: .read(Cmd.tripleTapRead, [1, 2]))
        case .longTapLeft, .longTapRight:
            guard let sides = both(.longTapLeft, .longTapRight) else { return }
            change(Packet(Cmd.longTapWrite, sides), thenRead: .read(Cmd.longTapRead, [1, 2]))
        case .cycle:
            // The earbuds keep one list for both sides.
            change(Packet(Cmd.ancCycleWrite, [(1, [b]), (2, [b])]), thenRead: .read(Cmd.ancCycleRead, [1, 2]))
        }
    }

    // MARK: Equalizer

    func selectEQ(_ id: UInt8) {
        eqCurrent = id
        let read = Packet.read(Cmd.eqRead, Array(1...8))
        if id == EQ.symphony {
            // Symphony has no plain preset id. This is the frame HUAWEI AI Life sends for it.
            let curve: [UInt8] = [0xFB, 0x14, 0x1E, 0x0A, 0x00, 0x00, 0xE7, 0xF6, 0x0A, 0x00]
            link.send(Packet(Cmd.eqWrite, [(1, [id]), (2, [10]), (5, [1]), (3, curve), (4, Array("201".utf8))]))
            ask(read)
        } else if let custom = eqCustom.first(where: { $0.id == id }) {
            change(customPacket(custom, action: 1), thenRead: read)
        } else {
            change(Packet(Cmd.eqWrite, [(1, [id])]), thenRead: read)
        }
    }

    private func customPacket(_ eq: CustomEQ, action: UInt8) -> Packet {
        let bands = eq.bands.map { UInt8(bitPattern: Int8(max(-60, min(60, $0)))) }
        var name = eq.name
        while name.utf8.count > EQ.maxNameBytes { name.removeLast() }
        return Packet(Cmd.eqWrite, [(1, [eq.id]), (2, [UInt8(bands.count)]), (3, bands),
                                    (4, Array(name.utf8)), (5, [action])])
    }

    /// Creates a flat custom preset and switches to it. The earbuds hold up to three.
    func createCustomEQ() {
        guard eqCustom.count < EQ.maxCustom else { return }
        var id: UInt8 = 100
        while eqCustom.contains(where: { $0.id == id }) { id += 1 }
        var number = eqCustom.count + 1
        while eqCustom.contains(where: { $0.name == "Custom \(number)" }) { number += 1 }
        let eq = CustomEQ(id: id, name: "Custom \(number)", bands: Array(repeating: 0, count: 10))
        eqCustom.append(eq)
        eqCurrent = id
        change(customPacket(eq, action: 1), thenRead: .read(Cmd.eqRead, Array(1...8)))
    }

    /// Saves new bands or a new name. Saving a preset also makes it the active one.
    func updateCustomEQ(_ eq: CustomEQ) {
        guard let index = eqCustom.firstIndex(where: { $0.id == eq.id }) else { return }
        eqCustom[index] = eq
        eqCurrent = eq.id
        change(customPacket(eq, action: 1), thenRead: .read(Cmd.eqRead, Array(1...8)))
    }

    func deleteCustomEQ(_ eq: CustomEQ) {
        eqCustom.removeAll { $0.id == eq.id }
        change(customPacket(eq, action: 2), thenRead: .read(Cmd.eqRead, Array(1...8)))
    }

    // MARK: Linked devices

    func setDualConnect(_ on: Bool) {
        dualConnect = on
        change(Packet(Cmd.dualEnabledWrite, [(1, [on ? 1 : 0])]), thenRead: .read(Cmd.dualEnabledRead, [1]))
    }

    enum LinkedAction: UInt8 {
        case connect = 1, disconnect = 2, unpair = 3, autoConnectOn = 4, autoConnectOff = 5
    }

    func perform(_ action: LinkedAction, on device: LinkedDevice) {
        link.send(Packet(Cmd.dualExecute, [(action.rawValue, device.address)]))
        reloadLinkedSoon()
    }

    /// Passing nil clears the preferred device.
    func setPreferred(_ device: LinkedDevice?) {
        link.send(Packet(Cmd.dualPreferred, [(1, device?.address ?? Array(repeating: 0, count: 6))]))
        reloadLinkedSoon()
    }

    private func reloadLinkedSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.readLinkedDevices()
        }
    }

    func setVoiceLanguage(_ code: String) {
        change(Packet(Cmd.languageWrite, [(1, Array(code.utf8)), (2, [1])]))
    }

    // MARK: Incoming

    private func handle(_ p: Packet) {
        switch p.cmd {
        case Cmd.battery, Cmd.batteryEvent:
            var b = battery
            if let v = p.byte(1) { b.overall = Int(v) }
            if let v = p[2], v.count == 3 {
                b.left = Int(v[0]); b.right = Int(v[1]); b.caseLevel = Int(v[2])
            }
            if let v = p[3], v.count == 3 {
                b.leftCharging = v[0] == 1; b.rightCharging = v[1] == 1; b.caseCharging = v[2] == 1
            }
            battery = b

        case Cmd.ancRead:
            // Parameter 1 is [level, mode].
            if let v = p[1], v.count == 2 {
                noiseMode = NoiseMode(rawValue: v[1])
                noiseLevel = Int(v[0])
            }
            if let v = p.byte(2) { awarenessStrength = Int(v) }

        case Cmd.stateEvent:
            // Sent when the mode is changed on the earbuds or one is put in or taken out.
            ask(.read(Cmd.ancRead, [1, 2]))
            ask(.read(Cmd.wearState, [1, 2]))

        case Cmd.wearState:
            if let l = p.byte(1), let r = p.byte(2) {
                leftInEar = l == 1
                rightInEar = r == 1
            }

        case Cmd.autoPauseRead:
            if let v = p.byte(1) { autoPause = v == 1 }

        case Cmd.ringState:
            if let v = p[2], v.count == 2, let side = Side(rawValue: v[0]) { ringing[side] = v[1] == 0 }

        case Cmd.fitResult:
            guard fit == .running, let v = p.byte(1) else { break }
            switch v {
            case 0, 1: fitLeft = v == 0
            case 2, 3: fitRight = v == 2
            default: finishFit(.noisy)
            }
            if let fitLeft, let fitRight { finishFit(.done(left: fitLeft, right: fitRight)) }

        case Cmd.feature:
            guard let id = p.byte(1), let feature = Feature(rawValue: id) else { break }
            if feature == .spatialAudio {
                if let v = p.byte(2) { spatialMode = Int(v) }
                if let v = p.byte(3) { spatialEffect = Int(v) }
            } else if feature == .tipType {
                if let v = p.byte(2) { tipType = Int(v) }
            } else if feature == .caseTone {
                if let v = p[2], v.count == 12 { caseTone = v }
            } else {
                if let v = p.byte(2) { features[feature] = v == 1 }
                if feature == .headControl {
                    if let v = p.byte(3) { headNod = Int(v) }
                    if let v = p.byte(4) { headShake = Int(v) }
                }
            }

        case Cmd.qualityRead:
            if let v = p.byte(2) { preferQuality = v == 1 }

        case Cmd.lowLatency:
            if let v = p.byte(2) { lowLatency = v == 1 }

        case Cmd.eqRead:
            handleEQ(p)

        case Cmd.dualEnabledRead:
            if let v = p.byte(1) { dualConnect = v == 1 }

        case Cmd.dualList:
            handleLinked(p)

        case Cmd.dualChanged:
            readLinkedDevices()

        case Cmd.doubleTapRead:
            if let v = p.signed(1) { gestures[.doubleTap] = v }
            if let v = p.signed(4) { gestures[.doubleTapCall] = v }

        case Cmd.tripleTapRead:
            if let v = p.signed(1) { gestures[.tripleTapLeft] = v }
            if let v = p.signed(2) { gestures[.tripleTapRight] = v }

        case Cmd.longTapRead:
            if let v = p.signed(1) { gestures[.longTapLeft] = v }
            if let v = p.signed(2) { gestures[.longTapRight] = v }

        case Cmd.ancCycleRead:
            if let v = p.signed(1) { gestures[.cycle] = v }

        case Cmd.swipeRead:
            if let v = p.signed(1) { gestures[.swipe] = v }

        case Cmd.pinchRead:
            guard let slot = p.byte(1), let scene = p.byte(2) else { break }
            let left = p.signed(3), right = p.signed(4)
            switch (slot, scene) {
            case (0, 2): if let v = left ?? right { gestures[.pinchOnce] = v }
            case (1, 2): if let v = left ?? right { gestures[.pinchTwice] = v }
            case (2, 2): if let v = left ?? right { gestures[.pinchThrice] = v }
            case (0, 1): if let v = left ?? right { gestures[.callPinchOnce] = v }
            case (1, 1): if let v = left ?? right { gestures[.callPinchTwice] = v }
            case (3, 0):
                if let left { gestures[.pinchHoldLeft] = left }
                if let right { gestures[.pinchHoldRight] = right }
            default: break
            }

        case Cmd.languageRead:
            if let v = p[3], let text = String(bytes: v, encoding: .utf8), !text.isEmpty {
                voiceLanguages = text.split(separator: ",").map(String.init)
            }

        case Cmd.info:
            func text(_ type: UInt8) -> String? {
                guard let v = p[type], let s = String(bytes: v, encoding: .utf8), !s.isEmpty else { return nil }
                return s
            }
            hardware = text(3) ?? hardware
            firmware = text(7) ?? firmware
            serial = text(9) ?? serial
            model = text(15) ?? model

        default:
            break
        }
    }

    private func handleEQ(_ p: Packet) {
        if let v = p[3], !v.isEmpty {
            var ids = EQ.order.filter { v.contains($0) || $0 == EQ.symphony }
            ids += v.filter { !ids.contains($0) }
            eqBuiltIn = ids
        }
        if let v = p[8] {
            // Each custom preset is a 36-byte record: id, band count, bands, name padded with zeros.
            var custom: [CustomEQ] = []
            var offset = 0
            while offset + 36 <= v.count {
                let record = Array(v[offset..<offset + 36])
                offset += 36
                let count = Int(record[1])
                guard count <= 34, record[0] != EQ.symphony else { continue }
                let bands = record[2..<2 + count].map { Int(Int8(bitPattern: $0)) }
                let nameBytes = record[(2 + count)...].prefix { $0 != 0 }
                custom.append(CustomEQ(id: record[0], name: String(decoding: nameBytes, as: UTF8.self), bands: bands))
            }
            eqCustom = custom
        }
        if let v = p.byte(2) { eqCurrent = v }
    }

    private func handleLinked(_ p: Packet) {
        guard let address = p[4], address.count == 6, let index = p.signed(3) else { return }
        let state = p.byte(5) ?? 0
        // The earbuds send addresses back to front compared with how macOS writes them.
        let mine = IOBluetoothHostController.default()?.addressAsString()?
            .split(whereSeparator: { $0 == ":" || $0 == "-" }).compactMap { UInt8($0, radix: 16) } ?? []
        pendingLinked[index] = LinkedDevice(
            address: address,
            name: p[9].map { String(decoding: $0, as: UTF8.self) } ?? "Unknown device",
            connected: state > 0,
            playing: state == 9,
            preferred: p.byte(7) == 1,
            autoConnect: p.byte(8) == 1,
            isThisMac: !mine.isEmpty && Array(address.reversed()) == mine,
            isComputer: p.byte(6) == 4)        // 4 on the Mac and a Windows PC, 1 on phones

        let publish = { [weak self] in
            guard let self else { return }
            self.linkedPublish?.invalidate()
            self.linkedDevices = self.pendingLinked.values.sorted {
                if $0.connected != $1.connected { return $0.connected }
                return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
        }
        linkedPublish?.invalidate()
        if let total = p.signed(2), pendingLinked.count >= total {
            publish()
        } else {
            // If a row goes missing, show what arrived.
            linkedPublish = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { _ in publish() }
        }
    }
}
