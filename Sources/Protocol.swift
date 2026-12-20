import Foundation

/// One Huawei SPP packet.
///
/// Wire format, big-endian:
///   0x5A | length (2) | 0x00 | command (2) | TLV params | CRC16-XMODEM (2)
/// length counts the 0x00 byte, the command and the params.
/// Each param is: type (1) | value length (1) | value.
///
/// The protocol was reverse-engineered by the OpenFreebuds project.
struct Packet: CustomStringConvertible {
    var cmd: UInt16
    var params: [(type: UInt8, value: [UInt8])] = []

    init(_ cmd: UInt16, _ params: [(UInt8, [UInt8])] = []) {
        self.cmd = cmd
        self.params = params.map { (type: $0.0, value: $0.1) }
    }

    /// A read request: every asked parameter is sent with an empty value.
    static func read(_ cmd: UInt16, _ types: [UInt8]) -> Packet {
        Packet(cmd, types.map { ($0, []) })
    }

    subscript(_ type: UInt8) -> [UInt8]? {
        params.first { $0.type == type }?.value
    }

    /// Value of a one-byte parameter.
    func byte(_ type: UInt8) -> UInt8? {
        guard let v = self[type], v.count == 1 else { return nil }
        return v[0]
    }

    /// Value of a one-byte parameter, read as a signed number (0xFF is -1, "off").
    func signed(_ type: UInt8) -> Int? {
        byte(type).map { Int(Int8(bitPattern: $0)) }
    }

    func encode() -> [UInt8] {
        var body: [UInt8] = [UInt8(cmd >> 8), UInt8(cmd & 0xFF)]
        for p in params {
            body.append(p.type)
            body.append(UInt8(p.value.count))
            body.append(contentsOf: p.value)
        }
        let length = body.count + 1
        var out: [UInt8] = [0x5A, UInt8(length >> 8), UInt8(length & 0xFF), 0x00] + body
        let crc = Packet.crc16(out)
        out.append(UInt8(crc >> 8))
        out.append(UInt8(crc & 0xFF))
        return out
    }

    /// Parses one whole frame, checksum included. Returns nil if it is damaged.
    static func decode(_ frame: [UInt8]) -> Packet? {
        guard frame.count >= 8, frame[0] == 0x5A, frame[3] == 0x00 else { return nil }
        let length = Int(frame[1]) << 8 | Int(frame[2])
        guard frame.count == length + 5 else { return nil }
        let crc = UInt16(frame[frame.count - 2]) << 8 | UInt16(frame[frame.count - 1])
        guard crc16(Array(frame.dropLast(2))) == crc else { return nil }

        var packet = Packet(UInt16(frame[4]) << 8 | UInt16(frame[5]))
        var pos = 6
        let end = length + 3
        while pos + 1 < end {
            let len = Int(frame[pos + 1])
            let start = pos + 2
            guard start + len <= end else { break }
            packet.params.append((type: frame[pos], value: Array(frame[start..<start + len])))
            pos = start + len
        }
        return packet
    }

    static func crc16(_ bytes: [UInt8]) -> UInt16 {
        var crc: UInt16 = 0
        for b in bytes {
            crc ^= UInt16(b) << 8
            for _ in 0..<8 {
                crc = (crc & 0x8000) != 0 ? (crc << 1) ^ 0x1021 : crc << 1
            }
        }
        return crc
    }

    var description: String {
        let ps = params.map { "\($0.type)=" + $0.value.map { String(format: "%02x", $0) }.joined() }
        return String(format: "%04x ", cmd) + ps.joined(separator: " ")
    }
}

/// Cuts the incoming byte stream into whole frames.
struct FrameAssembler {
    private var buffer: [UInt8] = []

    mutating func feed(_ bytes: [UInt8]) -> [[UInt8]] {
        buffer.append(contentsOf: bytes)
        var frames: [[UInt8]] = []
        while true {
            guard let start = buffer.firstIndex(of: 0x5A) else { buffer.removeAll(); break }
            if start > 0 { buffer.removeFirst(start) }
            guard buffer.count >= 3 else { break }
            let total = (Int(buffer[1]) << 8 | Int(buffer[2])) + 5
            guard buffer.count >= total else { break }
            frames.append(Array(buffer[0..<total]))
            buffer.removeFirst(total)
        }
        return frames
    }
}

/// Command ids.
enum Cmd {
    static let info: UInt16 = 0x0107
    static let battery: UInt16 = 0x0108
    static let batteryEvent: UInt16 = 0x0127
    static let doubleTapWrite: UInt16 = 0x011F
    static let doubleTapRead: UInt16 = 0x0120
    static let tripleTapWrite: UInt16 = 0x0125
    static let tripleTapRead: UInt16 = 0x0126
    static let languageWrite: UInt16 = 0x0C01
    static let languageRead: UInt16 = 0x0C02

    static let stateEvent: UInt16 = 0x2B03      // sent when something changes on the earbuds
    static let ancWrite: UInt16 = 0x2B04
    static let ancRead: UInt16 = 0x2B2A
    static let autoPauseWrite: UInt16 = 0x2B10
    static let autoPauseRead: UInt16 = 0x2B11
    static let longTapWrite: UInt16 = 0x2B16
    static let longTapRead: UInt16 = 0x2B17
    static let ancCycleWrite: UInt16 = 0x2B18
    static let ancCycleRead: UInt16 = 0x2B19
    static let swipeWrite: UInt16 = 0x2B1E
    static let swipeRead: UInt16 = 0x2B1F
    static let wearState: UInt16 = 0x2B25
    static let fitTest: UInt16 = 0x2B26         // [1] start, [3] leave the test
    static let fitResult: UInt16 = 0x2B27       // sent by the earbuds, one per side
    static let ringWrite: UInt16 = 0x2B5D
    static let ringState: UInt16 = 0x2B5E
    static let dualEnabledWrite: UInt16 = 0x2B2E
    static let dualEnabledRead: UInt16 = 0x2B2F
    static let dualList: UInt16 = 0x2B31
    static let dualPreferred: UInt16 = 0x2B32
    static let dualExecute: UInt16 = 0x2B33
    static let dualChanged: UInt16 = 0x2B36
    static let eqWrite: UInt16 = 0x2B49
    static let eqRead: UInt16 = 0x2B4A
    static let lowLatency: UInt16 = 0x2B6C
    static let pinchWrite: UInt16 = 0x2B92
    static let pinchRead: UInt16 = 0x2B93
    static let qualityWrite: UInt16 = 0x2BA2
    static let qualityRead: UInt16 = 0x2BA3
    static let feature: UInt16 = 0x2BB4
}
