import Foundation
import IOBluetooth

/// The RFCOMM control channel to the earbuds.
/// Packets go out one at a time; a request waits for its answer before the next one is sent.
/// Everything runs on the main thread, which is where IOBluetooth delivers its callbacks.
final class Link: NSObject, IOBluetoothRFCOMMChannelDelegate {
    var onOpen: ((_ error: String?) -> Void)?
    var onPacket: ((Packet) -> Void)?
    var onClosed: (() -> Void)?
    var log: ((String) -> Void)?

    private struct Op {
        let packet: Packet
        let expect: UInt16?
        let timeout: TimeInterval
        var retries: Int
    }

    private var channel: IOBluetoothRFCOMMChannel?
    private(set) var isOpen = false
    private var assembler = FrameAssembler()
    private var queue: [Op] = []
    private var current: Op?
    private var replyTimer: Timer?
    private var openTimer: Timer?

    /// The Serial Port service's channel from the earbuds' service list. FreeBuds Pro 5 uses 1.
    private static func controlChannel(of device: IOBluetoothDevice) -> BluetoothRFCOMMChannelID {
        for case let record as IOBluetoothSDPServiceRecord in device.services ?? [] {
            var id: BluetoothRFCOMMChannelID = 0
            if record.getServiceName() == "Serial Port",
               record.getRFCOMMChannelID(&id) == kIOReturnSuccess {
                return id
            }
        }
        return 1
    }

    func open(_ device: IOBluetoothDevice) {
        close()
        let id = Link.controlChannel(of: device)
        log?("Opening channel \(id)")
        var opened: IOBluetoothRFCOMMChannel?
        let result = device.openRFCOMMChannelAsync(&opened, withChannelID: id, delegate: self)
        guard result == kIOReturnSuccess, let opened else {
            onOpen?(String(format: "The earbuds refused the control channel (0x%08x).", result))
            return
        }
        channel = opened
        // Without this the app would wait forever if macOS never answers.
        openTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in
            guard let self, !self.isOpen else { return }
            self.close()
            self.onOpen?("The earbuds did not answer in time.")
        }
    }

    func close() {
        openTimer?.invalidate()
        replyTimer?.invalidate()
        if let channel {
            channel.setDelegate(nil)
            channel.close()
        }
        channel = nil
        isOpen = false
        queue.removeAll()
        current = nil
        assembler = FrameAssembler()
    }

    /// Queues a packet. With `expect`, the next packet waits until that command arrives or the wait runs out.
    func send(_ packet: Packet, expect: UInt16? = nil, timeout: TimeInterval = 1.5, retries: Int = 0) {
        guard isOpen else { return }
        queue.append(Op(packet: packet, expect: expect, timeout: timeout, retries: retries))
        pump()
    }

    private func pump() {
        guard isOpen, current == nil, !queue.isEmpty, let channel else { return }
        let op = queue.removeFirst()
        current = op
        var bytes = op.packet.encode()
        log?("TX \(op.packet)")
        let result = channel.writeSync(&bytes, length: UInt16(bytes.count))
        if result != kIOReturnSuccess {
            log?(String(format: "Write failed (0x%08x)", result))
        }
        replyTimer = Timer.scheduledTimer(withTimeInterval: op.expect == nil ? 0.08 : op.timeout,
                                          repeats: false) { [weak self] _ in
            guard let self, var op = self.current else { return }
            self.current = nil
            if op.expect != nil {
                self.log?("No answer to \(String(format: "%04x", op.packet.cmd))")
                if op.retries > 0 {
                    op.retries -= 1
                    self.queue.insert(op, at: 0)
                }
            }
            self.pump()
        }
    }

    // MARK: IOBluetoothRFCOMMChannelDelegate

    func rfcommChannelOpenComplete(_ rfcommChannel: IOBluetoothRFCOMMChannel!, status error: IOReturn) {
        guard rfcommChannel === channel else { return }
        openTimer?.invalidate()
        if error == kIOReturnSuccess {
            isOpen = true
            onOpen?(nil)
        } else {
            close()
            onOpen?(String(format: "The control channel could not be opened (0x%08x).", error))
        }
    }

    func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel!,
                           data dataPointer: UnsafeMutableRawPointer!, length dataLength: Int) {
        guard rfcommChannel === channel else { return }
        let bytes = Array(UnsafeRawBufferPointer(start: dataPointer, count: dataLength))
        for frame in assembler.feed(bytes) {
            guard let packet = Packet.decode(frame) else {
                log?("Dropped a damaged frame")
                continue
            }
            log?("RX \(packet)")
            if let expect = current?.expect, expect == packet.cmd {
                replyTimer?.invalidate()
                current = nil
            }
            onPacket?(packet)
        }
        pump()
    }

    func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        guard rfcommChannel === channel else { return }
        let wasOpen = isOpen
        close()
        if wasOpen { onClosed?() } else { onOpen?("The earbuds closed the control channel.") }
    }
}
