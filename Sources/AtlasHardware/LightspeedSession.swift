import Foundation
import IOKit
import IOKit.hid

/// One explicit, temporary HID++ 0x8110 session. Public methods and callbacks
/// run on the main thread. The HID queue serializes teardown before reconnect.
package final class LightspeedSession {
    package var onEvent: ((String, Bool) -> Void)?
    package var onState: ((Bool) -> Void)?
    private let mouse: DetectedMouse
    private let hardware: HardwareCapabilities
    private var connection: Connection?
    private static let queue = DispatchQueue(label: "MouseAtlas.lightspeed.buttons", qos: .userInitiated)

    package init(mouse: DetectedMouse, hardware: HardwareCapabilities) {
        self.mouse = mouse
        self.hardware = hardware
    }

    package func start() {
        precondition(Thread.isMainThread)
        guard connection == nil else { return }
        let next = Connection(owner: self, mouse: mouse, hardware: hardware)
        connection = next
        Self.queue.async { next.open() }
    }

    package func stop() {
        precondition(Thread.isMainThread)
        guard let old = connection else { return }
        connection = nil  // invalidate callbacks already waiting on the main queue
        Self.queue.async { old.finish() }
    }

    deinit {
        if let old = connection { Self.queue.async { old.finish() } }
    }

    /// Used during orderly termination. No synchronous wait for a sleeping mouse.
    package static func afterStops(_ completion: @escaping () -> Void) {
        queue.async { DispatchQueue.main.async(execute: completion) }
    }

    private final class Connection {
        private weak var owner: LightspeedSession?
        private let mouse: DetectedMouse
        private let hardware: HardwareCapabilities
        private var receiver: IOHIDDevice?
        private var wire: ButtonReports
        private var closed = false
        private var started = false
        private var announced = false
        private var requestNumber = 0
        // Accessed only on the HID queue. A stale second session must never
        // send stop to another owner's active subscription.
        private static var owners = [Int: ObjectIdentifier]()

        init(owner: LightspeedSession, mouse: DetectedMouse, hardware: HardwareCapabilities) {
            self.owner = owner
            self.mouse = mouse
            self.hardware = hardware
            wire = ButtonReports(hardware)
        }

        // Bind to the exact mouse and its one vendor interface. Do not open
        // either the pointer interface or the receiver's keyboard collection.
        private func vendorDevice() -> IOHIDDevice? {
            guard mouse.id == hardware.registryID, let entry = UInt64(mouse.id, radix: 16),
                mouse.vendorID == 0x046D, DeviceDiscovery.receivers.contains(mouse.productID),
                (mouse.isG502X && hardware.buttonCount == 11) || (mouse.isG304 && hardware.buttonCount == 6),
                hardware.deviceIndex == 1, wire.valid
            else { return nil }
            let service = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(entry))
            guard service != 0 else { return nil }
            defer { IOObjectRelease(service) }
            var properties = [
                "VendorID": mouse.vendorID, "ProductID": mouse.productID,
                "LocationID": hardware.locationID, "PrimaryUsagePage": 1, "PrimaryUsage": 2,
            ]
            for (key, value) in properties {
                guard
                    IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
                        .takeRetainedValue() as? Int == value
                else { return nil }
            }
            properties["PrimaryUsagePage"] = 0xFF00
            properties["PrimaryUsage"] = 1
            let match: [String: Any] = [kIOProviderClassKey: "IOHIDDevice", kIOPropertyMatchKey: properties]
            var iterator: io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault, match as CFDictionary, &iterator) == KERN_SUCCESS
            else { return nil }
            defer { IOObjectRelease(iterator) }
            let interface = IOIteratorNext(iterator)
            guard interface != 0 else { return nil }
            defer { IOObjectRelease(interface) }
            let duplicate = IOIteratorNext(iterator)
            guard duplicate == 0 else {
                IOObjectRelease(duplicate)
                return nil
            }
            // A receiver can be replaced on the same USB port during discovery.
            let live = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(entry))
            guard live != 0 else { return nil }
            defer { IOObjectRelease(live) }
            guard IOObjectIsEqualTo(service, live) != 0 else { return nil }
            return IOHIDDeviceCreate(kCFAllocatorDefault, interface)
        }

        func open() {
            guard !closed, Self.owners[hardware.locationID] == nil,
                let device = vendorDevice(), IOHIDDeviceOpen(device, 0) == kIOReturnSuccess
            else {
                finish(failed: true)
                return
            }
            Self.owners[hardware.locationID] = ObjectIdentifier(self)
            receiver = device
            let context = Unmanaged.passUnretained(self).toOpaque()
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
            IOHIDDeviceSetDispatchQueue(device, LightspeedSession.queue)
            IOHIDDeviceRegisterInputReportCallback(
                device, buffer, 64,
                { context, status, _, _, reportID, bytes, length in
                    guard let context else { return }
                    let link = Unmanaged<Connection>.fromOpaque(context).takeUnretainedValue()
                    if status == kIOReturnNoDevice || status == kIOReturnNotAttached {
                        link.finish(failed: true, removed: true)
                        return
                    }
                    guard status == kIOReturnSuccess, (6...64).contains(length) else { return }
                    link.receive(Array(UnsafeBufferPointer(start: bytes, count: length)), reportID: reportID)
                }, context)
            IOHIDDeviceRegisterRemovalCallback(
                device,
                { context, _, _ in
                    guard let context else { return }
                    Unmanaged<Connection>.fromOpaque(context).takeUnretainedValue().finish(failed: true, removed: true)
                }, context)
            // The callback context and buffer must outlive any queued reports.
            IOHIDDeviceSetCancelHandler(device) { [self] in
                if let receiver { IOHIDDeviceClose(receiver, 0) }
                receiver = nil
                buffer.deallocate()
            }
            IOHIDDeviceActivate(device)
            sendNext()
        }

        private func sendNext(retry: Bool = false) {
            guard !closed, let receiver, let packet = wire.request else { return }
            requestNumber += 1
            let sequence = requestNumber
            let status = IOHIDDeviceSetReport(receiver, kIOHIDReportTypeOutput, 0x11, packet, packet.count)
            guard status == kIOReturnSuccess || status == kIOReturnBusy else {
                finish(failed: true, removed: status == kIOReturnNoDevice || status == kIOReturnNotAttached)
                return
            }
            if wire.waitingForStart && status == kIOReturnSuccess { started = true }
            // A timer belongs to one request. Unrelated replies and delayed
            // duplicates never restart the timer or advance the handshake.
            let wait = status == kIOReturnBusy ? 0.04 : wire.timeout
            LightspeedSession.queue.asyncAfter(deadline: .now() + wait) { [weak self] in
                guard let self, !self.closed, !self.announced, sequence == self.requestNumber else { return }
                // Getters are idempotent. Never repeat an accepted start.
                if !retry && !self.started { self.sendNext(retry: true) } else { self.finish(failed: true) }
            }
        }

        private func receive(_ bytes: [UInt8], reportID: UInt32) {
            guard !closed else { return }
            switch wire.receive(bytes, reportID: reportID) {
            case .ignore: return
            case .advance: sendNext()
            case .failure:
                // An explicit rejection differs from a lost start response.
                if wire.waitingForStart { started = false }
                finish(failed: true)
            case .disconnected: finish(failed: true, removed: true)
            case .ready(let edges):
                let first = !announced
                announced = true
                guard first || !edges.isEmpty else { return }
                DispatchQueue.main.async { [self] in
                    guard let owner, owner.connection === self else { return }
                    if first { owner.onState?(true) }
                    for (id, down) in edges where owner.connection === self { owner.onEvent?(id, down) }
                }
            }
        }

        func finish(failed: Bool = false, removed: Bool = false) {
            guard !closed else { return }
            closed = true
            if Self.owners[hardware.locationID] == ObjectIdentifier(self) {
                Self.owners.removeValue(forKey: hardware.locationID)
            }
            if let receiver {
                if started && !removed {
                    let packet = wire.stopRequest
                    IOHIDDeviceSetReport(receiver, kIOHIDReportTypeOutput, 0x11, packet, packet.count)
                }
                IOHIDDeviceCancel(receiver)
            }
            if failed {
                let releases = wire.releaseHeld()
                DispatchQueue.main.async { [self] in
                    guard let owner, owner.connection === self else { return }
                    for (id, down) in releases where owner.connection === self { owner.onEvent?(id, down) }
                    guard owner.connection === self else { return }
                    owner.connection = nil
                    owner.onState?(false)
                }
            }
        }
    }
}

/// Packet handling stays separate so that --check never opens a HID device.
/// 0x8110 is firmware-dependent. An acknowledgement means that start was
/// accepted, not that every physical control is guaranteed to generate events.
private struct ButtonReports {
    private enum Phase { case lookup, directory, confirm, count, start, active }
    enum Result {
        case ignore, advance, failure, disconnected
        case ready([(String, Bool)])
    }
    private let hardware: HardwareCapabilities
    private let index: UInt8
    private var phase = Phase.lookup
    private var held: UInt16 = 0

    init(_ hardware: HardwareCapabilities) {
        self.hardware = hardware
        index = hardware.spyIndex ?? 0
    }

    var valid: Bool { hardware.supportsButtonReports }
    var timeout: TimeInterval {
        switch phase {
        case .lookup: return 1.4  // first radio reply may have to wake the mouse
        case .start: return 1.5
        default: return 0.5
        }
    }
    var waitingForStart: Bool { phase == .start }

    private func packet(_ feature: UInt8, _ functionAndID: UInt8, _ args: [UInt8] = []) -> [UInt8] {
        [0x11, 1, feature, functionAndID] + args + [UInt8](repeating: 0, count: 16 - args.count)
    }
    var request: [UInt8]? {
        // IDs C, E and F are separate from the capability, name and DPI readers.
        switch phase {
        case .lookup: return packet(0, 0x0C, [0x81, 0x10])
        case .directory: return packet(0, 0x0E, [0, 1])
        case .confirm: return packet(1, 0x1F, [index])
        case .count: return packet(index, 0x0C)
        case .start: return packet(index, 0x1F)
        case .active: return nil
        }
    }
    var stopRequest: [UInt8] { packet(index, 0x2C) }

    mutating func releaseHeld() -> [(String, Bool)] { edges(to: 0) }

    private mutating func edges(to next: UInt16) -> [(String, Bool)] {
        let changes = held ^ next
        held = next
        var result = [(String, Bool)]()
        for down in [false, true] {
            var bits = changes & (down ? next : ~next)
            while bits != 0 {
                let bit = bits.trailingZeroBitCount
                bits &= bits - 1
                if let key = hardware.controlID(forBit: bit) { result.append((key, down)) }
            }
        }
        return result
    }

    mutating func receive(_ payload: [UInt8], reportID: UInt32 = 0) -> Result {
        guard let bytes = LightspeedFrame.decode(payload, reportID: reportID) else { return .ignore }
        // The USB receiver stays connected when its paired mouse goes away.
        // Only slot 1 HID++ 1.0 unpair/link-loss reports invalidate this session.
        if bytes[0] == 0x10 {
            let unpaired = bytes[2] == 0x40 && bytes[3] == 2
            let linkLost = bytes[2] == 0x41 && bytes[3] != 0 && bytes[3] != 2 && bytes[4] & 0x40 != 0
            if unpaired || linkLost { return .disconnected }
        }
        if phase == .start || phase == .active, bytes[2] == index, bytes[3] == 0 {
            // Event 0 carries the entire BE16 held state. Ignore reserved bits
            // individually so they cannot suppress valid simultaneous presses.
            let bitmap = (UInt16(bytes[4]) << 8) | UInt16(bytes[5])
            let supported = bitmap & ((1 << hardware.buttonCount) - 1)
            phase = .active
            return .ready(edges(to: supported))
        }
        guard let sent = request else { return .ignore }
        if bytes[2] == 0xFF || bytes[2] == 0x8F, bytes[3] == sent[2], bytes[4] == sent[3] {
            return .failure
        }
        guard bytes[2] == sent[2], bytes[3] == sent[3] else { return .ignore }
        switch phase {
        case .lookup:
            guard bytes[4] == index else { return .failure }
            phase = .directory
        case .directory:
            guard bytes[4] == 1 else { return .failure }
            phase = .confirm
        case .confirm:
            guard bytes[4] == 0x81, bytes[5] == 0x10 else { return .failure }
            phase = .count
        case .count:
            guard Int(bytes[4]) == hardware.buttonCount else { return .failure }
            phase = .start
        case .start:
            phase = .active
            return .ready([])
        case .active: return .ignore
        }
        return .advance
    }
}

extension LightspeedSession {
    /// Pure protocol fixtures. No HID interfaces opened, no timers or output.
    package static func selfCheck() {
        checkLayout(["G1", "G2", "G3", "G4", "G5", "G6"], index: 8, map: [1, 2, 3, 4, 5, 0])
        checkLayout(
            ["G1", "G2", "G3", "G4", "G6", "G5", "tiltL", "tiltR", "G9", "G8", "G7"],
            index: 10, map: [1, 2, 3, 4, 0, 5, 0, 0, 0, 0, 0])
        print("PASS LIGHTSPEED handshake, 17 physical slots, report framing, concurrent readers and disconnects")
    }

    private static func checkLayout(_ keys: [String], index: UInt8, map: [UInt8]) {
        let count = keys.count
        func capabilities(_ outputs: [UInt8]) -> HardwareCapabilities {
            HardwareCapabilities(
                registryID: "1", locationID: 0, spyIndex: index,
                onboardIndex: index - 1, reprogrammableIndex: nil, gKeysIndex: nil, buttonCount: count,
                buttonMap: outputs, mode: 1, profile: 1, buttons: [])
        }
        func frame(_ fields: [UInt8]) -> [UInt8] {
            [0x11, 1] + fields + [UInt8](repeating: 0, count: 18 - fields.count)
        }
        func held(_ bits: UInt16) -> [UInt8] { frame([index, 0, UInt8(bits >> 8), UInt8(bits & 255)]) }
        for outputs in [map, [], [2, 1], Array((1...count).map(UInt8.init))] {
            let caps = capabilities(outputs)
            precondition(caps.supportsButtonReports && keys.indices.compactMap { caps.controlID(forBit: $0) } == keys)
            precondition(caps.controlID(forBit: -1) == nil && caps.controlID(forBit: count) == nil)
        }
        var reports = ButtonReports(capabilities(map))
        precondition(reports.valid && reports.timeout >= 1)
        var wrong = reports
        guard case .failure = wrong.receive(frame([0, 0x0C, index + 1])),
            case .ignore = reports.receive(held(1)),
            case .ignore = reports.receive(frame([0, 0x0B, index])),
            case .ignore = reports.receive(frame([0xFF, 0, 0x0D, 1]))
        else { preconditionFailure("Stale lookup or traffic for another HID++ client") }
        let replies: [[UInt8]] = [
            [0, 0x0C, index], [0, 0x0E, 1], [1, 0x1F, 0x81, 0x10], [index, 0x0C, UInt8(count)],
        ]
        for fields in replies {
            var rejected = reports
            guard case .failure = rejected.receive(frame([0xFF, fields[0], fields[1], 2])),
                case .advance = reports.receive(frame(fields)),
                case .ignore = reports.receive(frame(fields))
            else { preconditionFailure("HID++ request correlation") }
        }
        precondition(reports.waitingForStart && reports.request == frame([index, 0x1F]))
        precondition(reports.stopRequest == frame([index, 0x2C]))
        if count == 6 {
            guard case .ready(let edges) = reports.receive(frame([index, 0x1F])), edges.isEmpty
            else { preconditionFailure("Start acknowledgement") }
        }
        // When no acknowledgement arrives the first real report also starts
        // the session. Test every slot, including both high-byte DPI buttons.
        for bit in keys.indices {
            let press = held(1 << bit)
            var other = press
            other[1] = 2
            guard case .ignore = reports.receive(other),
                case .ready(let down) = reports.receive(press),
                case .ready(let duplicate) = reports.receive(Array(press.dropFirst()), reportID: 0x11),
                case .ignore = reports.receive(Array(held(0).prefix(6))),
                case .ready(let up) = reports.receive(held(0) + [UInt8](repeating: 0, count: 44)),
                down.count == 1, down[0] == (keys[bit], true), duplicate.isEmpty,
                up.count == 1, up[0] == (keys[bit], false)
            else { preconditionFailure("Physical button press/release") }
        }
        let short: [UInt8] = [0x10, 1, index, 0, 0x80, 0x18, 0]
        var long = held(1) + [UInt8](repeating: 0, count: 44)
        long[0] = 0x12
        guard case .ready(let pair) = reports.receive(short), pair.map({ $0.0 }) == [keys[3], keys[4]],
            case .ignore = reports.receive([0x10, 2, 0x41, 3, 0x40, 0, 0]),
            case .ignore = reports.receive(held(0), reportID: 0x12),
            case .ready(let swap) = reports.receive(long), swap.count == 3,
            swap[0] == (keys[3], false), swap[1] == (keys[4], false), swap[2] == ("G1", true),
            case .disconnected = reports.receive([0x10, 1, 0x41, 3, 0x40, 0, 0])
        else { preconditionFailure("Receiver isolation or simultaneous buttons") }
        let releases = reports.releaseHeld()
        precondition(releases.count == 1 && releases[0] == ("G1", false) && reports.releaseHeld().isEmpty)
        var fresh = ButtonReports(capabilities([]))
        guard case .ignore = fresh.receive(held(1)), case .disconnected = fresh.receive([0x10, 1, 0x40, 2, 0, 0, 0])
        else { preconditionFailure("Unpair or input before revalidation") }
    }
}
