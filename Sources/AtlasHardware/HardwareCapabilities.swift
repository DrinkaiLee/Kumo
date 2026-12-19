import Foundation
import IOKit
import IOKit.hid

/// Snapshot of one paired LIGHTSPEED mouse. Presence of 0x8110 says nothing
/// about whether the firmware currently emits button notifications.
package struct HardwareCapabilities: Equatable {
    package let registryID: String
    package let locationID: Int
    package let deviceIndex: UInt8 = 1
    package let spyIndex: UInt8?
    package let onboardIndex: UInt8?
    package let reprogrammableIndex: UInt8?
    package let gKeysIndex: UInt8?
    package let buttonCount: Int
    package let buttonMap: [UInt8]
    package let mode: UInt8?
    package let profile: UInt16?
    package let buttons: [Button]

    package struct Button: Equatable, CustomStringConvertible {
        package let slot: Int  // One-based physical slot, not a Quartz event number.
        package let controlID: String
        package let raw: UInt32  // Big-endian, 4-byte primary onboard assignment.

        package var mouseButton: Int? {
            let mask = raw & 0xffff
            guard raw >> 16 == 0x8001, mask.nonzeroBitCount == 1 else { return nil }
            return mask.trailingZeroBitCount
        }
        package var keyboardUsage: UInt8? { raw >> 16 == 0x8002 ? UInt8(raw & 255) : nil }
        package var keyboardModifiers: UInt8? { raw >> 16 == 0x8002 ? UInt8((raw >> 8) & 255) : nil }
        package var special: UInt8? { raw >> 24 == 0x90 ? UInt8((raw >> 16) & 255) : nil }

        package var description: String {
            if let index = mouseButton {
                let names = ["左键", "右键", "中键", "后退", "前进"]
                return index < names.count ? names[index] : "鼠标键 \(index + 1)"
            }
            if let code = keyboardUsage, let mods = keyboardModifiers {
                let labels = ["⌃", "⇧", "⌥", "⌘", "右⌃", "右⇧", "右⌥", "右⌘"]
                let prefix = labels.indices.filter { mods & (1 << $0) != 0 }.map { labels[$0] }.joined()
                switch code {
                case 0: return prefix.isEmpty ? "未分配" : prefix
                case 4...29: return prefix + String(UnicodeScalar(65 + code - 4))
                case 30...39: return prefix + String((code - 29) % 10)
                case 58...69: return prefix + "F\(code - 57)"
                case 104...115: return prefix + "F\(code - 91)"
                default: return prefix + String(format: "HID 0x%02X", code)
                }
            }
            if let code = special {
                let actions = [
                    "未分配", "左倾", "右倾", "DPI 加", "DPI 减", "DPI 循环", "默认 DPI",
                    "DPI 切换", "下一配置", "上一配置", "配置循环", "G-Shift", "电量指示",
                    "选择配置", "性能切换", "主机按键", "向下滚动", "向上滚动",
                ]
                if Int(code) < actions.count { return actions[Int(code)] }
            }
            if raw == .max { return "未分配" }
            if raw >> 16 == 0x8003 { return String(format: "媒体键 0x%04X", raw & 0xffff) }
            return String(format: "板载 0x%08X", raw)
        }
    }

    package func button(for controlID: String) -> Button? {
        buttons.first { $0.controlID == controlID }
    }

    // Verified against the 0x0101 factory tables on C547 and C53F. The X
    // places the thumb paddle *before* forward and differs from G502 HERO.
    fileprivate static let g502Slots = ["G1", "G2", "G3", "G4", "G6", "G5", "tiltL", "tiltR", "G9", "G8", "G7"]
    fileprivate static let g304Slots = ["G1", "G2", "G3", "G4", "G5", "G6"]

    /// 0x8110.getButtonMap describes native outputs, not physical bit IDs.
    /// A slot routed to software may have output 0 and still send its bit.
    /// Measured layouts: https://github.com/AprilNEA/OpenLogi/pull/2230
    /// and https://github.com/AprilNEA/OpenLogi/pull/2634.
    package var supportsButtonReports: Bool {
        guard let index = spyIndex, index > 1, index < 0xFE, index != onboardIndex else { return false }
        return buttonCount == Self.g502Slots.count || buttonCount == Self.g304Slots.count
    }

    package func controlID(forBit bit: Int) -> String? {
        guard supportsButtonReports, (0..<buttonCount).contains(bit) else { return nil }
        return (buttonCount == Self.g502Slots.count ? Self.g502Slots : Self.g304Slots)[bit]
    }

    /// Blocking one-shot query. Run on a worker and discard results if the
    /// selected registry entry changed in the meantime. No permission prompts.
    package static func read(_ device: DetectedMouse) -> HardwareCapabilities? {
        guard device.vendorID == 0x046D, DeviceDiscovery.receivers.contains(device.productID),
            device.isG502X || device.isG304, let entry = UInt64(device.id, radix: 16)
        else { return nil }
        // Repeated refresh and snapshot requests share one transfer. Two
        // uncoordinated readers would cycle through the same software IDs.
        return SnapshotReads.shared.load(device) { readOnce(device, entry: entry) }
    }

    private static func readOnce(_ device: DetectedMouse, entry: UInt64) -> HardwareCapabilities? {
        let mouse = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(entry))
        guard mouse != 0 else { return nil }
        defer { IOObjectRelease(mouse) }
        func property(_ key: String) -> Int? {
            IORegistryEntryCreateCFProperty(mouse, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Int
        }
        guard property("VendorID") == device.vendorID, property("ProductID") == device.productID,
            property("PrimaryUsagePage") == 1, property("PrimaryUsage") == 2,
            let port = property("LocationID")
        else { return nil }
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
        let match = [
            "VendorID": device.vendorID, "ProductID": device.productID, "LocationID": port,
            "PrimaryUsagePage": 0xFF00, "PrimaryUsage": 1,
        ]
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
        guard IOHIDManagerOpen(manager, 0) == kIOReturnSuccess else { return nil }
        defer { IOHIDManagerClose(manager, 0) }
        guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>, devices.count == 1,
            let receiver = devices.first,
            IOHIDDeviceGetProperty(receiver, "LocationID" as CFString) as? Int == port
        else { return nil }
        return CapabilitySession(receiver).snapshot(device, port: port)
    }
}

/// Only coalesce *in-flight* reads. Replugging or refreshing after a button
/// change must query again. Different receivers have independent requests.
private final class SnapshotReads {
    static let shared = SnapshotReads()
    private final class Pending {
        let done = DispatchGroup()
        let thread = Thread.current
        var result: HardwareCapabilities?
        init() { done.enter() }
    }
    private let lock = NSLock()
    private var pending = [String: Pending]()

    func load(_ mouse: DetectedMouse, perform: () -> HardwareCapabilities?) -> HardwareCapabilities? {
        lock.lock()
        if let existing = pending[mouse.id] {
            lock.unlock()
            // The HID run loop may re-enter its owner. Never wait on ourselves.
            guard existing.thread !== Thread.current, existing.done.wait(timeout: .now() + 5) == .success else {
                return nil
            }
            return existing.result
        }
        let task = Pending()
        pending[mouse.id] = task
        lock.unlock()
        task.result = perform()
        lock.lock()
        pending.removeValue(forKey: mouse.id)
        task.done.leave()
        lock.unlock()
        return task.result
    }
}

/// Normalize an IOKit HID++ receiver input report. Some backends supply the
/// report ID separately. Other backends pad a short report to the buffer size.
/// Never accept a truncated frame as a release, or guess a missing device ID.
enum LightspeedFrame {
    static func decode(_ payload: [UInt8], reportID: UInt32 = 0) -> [UInt8]? {
        guard let first = payload.first, payload.count <= 64 else { return nil }
        let id = reportID == 0 ? UInt32(first) : reportID
        let length: Int
        switch id {
        case 0x10: length = 7
        case 0x11: length = 20
        case 0x12: length = 64
        default: return nil
        }
        if first == id {
            guard payload.count >= length, payload[1] == 1 else { return nil }
            return payload.count == length ? payload : Array(payload.prefix(length))
        }
        guard first == 1, reportID != 0, payload.count >= length - 1 else { return nil }
        return [UInt8(id)] + payload.prefix(length - 1)
    }
}

/// Exactly one receiver, no seizure. Only replies to the in-flight query are
/// retained. The capability probe never starts or stops button notifications.
private final class CapabilitySession {
    private let receiver: IOHIDDevice
    private var expected = [UInt8]()
    private var reply: [UInt8]?
    private var failed = false
    private var softwareID: UInt8 = 2
    private var directory: UInt8 = 0
    private let deadline = DispatchTime.now() + 4.5
    private var spy: UInt8?
    private var onboard: UInt8?

    init(_ receiver: IOHIDDevice) { self.receiver = receiver }

    func snapshot(_ mouse: DetectedMouse, port: Int) -> HardwareCapabilities? {
        guard let loop = CFRunLoopGetCurrent() else { return nil }
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
        IOHIDDeviceRegisterInputReportCallback(
            receiver, buffer, 64,
            { context, status, _, _, reportID, bytes, count in
                guard let context, status == kIOReturnSuccess, (6...64).contains(count),
                    let packet = LightspeedFrame.decode(
                        Array(UnsafeBufferPointer(start: bytes, count: count)),
                        reportID: reportID)
                else { return }
                let session = Unmanaged<CapabilitySession>.fromOpaque(context).takeUnretainedValue()
                guard session.expected.count == 3, packet[1] == session.expected[0] else { return }
                if (packet[2] == 0xFF || packet[2] == 0x8F) && packet[3...4].elementsEqual(session.expected.dropFirst())
                {
                    session.failed = true
                } else if packet[1...3].elementsEqual(session.expected) {
                    session.reply = Array(packet.dropFirst(4).prefix(16))
                }
            }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDDeviceScheduleWithRunLoop(receiver, loop, CFRunLoopMode.defaultMode.rawValue)
        defer {
            IOHIDDeviceUnscheduleFromRunLoop(receiver, loop, CFRunLoopMode.defaultMode.rawValue)
            IOHIDDeviceRegisterInputReportCallback(receiver, buffer, 64, nil, nil)
            buffer.deallocate()
        }

        // Resolve every index on this connection. The same function number
        // can be a getter on one feature and a setter on a different feature.
        guard query(.root(0x0001))?.first == 1, query(.root(0x0001))?.first == 1 else { return nil }
        directory = 1
        let controls = feature(0x1B04)
        let keys = feature(0x8010)
        spy = feature(0x8110)
        onboard = feature(0x8100)
        guard spy != nil || onboard != nil || controls != nil || keys != nil else { return nil }

        let ids = mouse.isG502X ? HardwareCapabilities.g502Slots : HardwareCapabilities.g304Slots
        let count = query(.buttonCount)?.first.map(Int.init)
        if let count, count != ids.count { return nil }
        var mapping = [UInt8]()
        if let count, let map = query(.buttonMap), map.count >= count {
            mapping = Array(map.prefix(count))
        }

        let info = query(.info)
        if let info, info.count >= 6, Int(info[5]) != ids.count { return nil }
        var mode = query(.mode)?.first
        var profile: UInt16?
        var buttons = [HardwareCapabilities.Button]()
        if mode == 1, let info, info.count >= 9, let page = currentPage(info) {
            profile = page
            if info[0] == 1, [1, 2, 3, 10].contains(info[1]), info[2] == 1 {
                let sectorLength = (Int(info[7]) << 8) | Int(info[8])
                buttons = readButtons(page, length: sectorLength, ids: ids)
                // A profile change during the read would produce a mixed snapshot.
                if currentPage(info) != page || query(.mode)?.first != 1 {
                    // Discard only the unstable table. The physical layout and
                    // independently verified 0x8110 index remain usable.
                    profile = nil
                    mode = nil
                    buttons = []
                }
            }
        }
        guard count != nil || (info?.count ?? 0) >= 6 else { return nil }
        return HardwareCapabilities(
            registryID: mouse.id, locationID: port, spyIndex: spy, onboardIndex: onboard,
            reprogrammableIndex: controls, gKeysIndex: keys, buttonCount: ids.count,
            buttonMap: mapping, mode: mode, profile: profile, buttons: buttons)
    }

    private func feature(_ id: UInt16) -> UInt8? {
        guard let index = query(.root(id))?.first, index > 1, index < 0xFE,
            query(.root(id))?.first == index, let check = query(.featureID(index)),
            check.count >= 2, (UInt16(check[0]) << 8) | UInt16(check[1]) == id
        else { return nil }
        return index
    }

    private func currentPage(_ info: [UInt8]) -> UInt16? {
        guard let address = query(.profile), address.count >= 2, address[0] <= 1,
            address[1] > 0, address[1] <= info[address[0] == 0 ? 3 : 4]
        else { return nil }
        return UInt16(address[0]) << 8 | UInt16(address[1])
    }

    private func readButtons(_ page: UInt16, length: Int, ids: [String]) -> [HardwareCapabilities.Button] {
        var result = [HardwareCapabilities.Button]()
        // Each 16-byte response contains four complete assignments. Read only
        // the primary button table at offset 32, never names or macro contents.
        for start in stride(from: 0, to: ids.count, by: 4) {
            let offset = 32 + 4 * start
            guard offset + 16 <= length, let row = query(.buttons(page, UInt8(offset))), row.count == 16 else {
                return []
            }
            for index in start..<min(ids.count, start + 4) {
                let position = 4 * (index - start)
                let raw = row[position..<(position + 4)].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
                result.append(.init(slot: index + 1, controlID: ids[index], raw: raw))
            }
        }
        return result
    }

    // Closed list of HID++ getters. In particular, 0x8110 functions 1 and
    // 2 change notification state, and 4 modifies the map. None are used.
    private enum Read {
        case root(UInt16)
        case featureID(UInt8)
        case buttonCount, buttonMap
        case info, mode, profile
        case buttons(UInt16, UInt8)
    }

    private func query(_ read: Read) -> [UInt8]? {
        let feature: UInt8?
        let function: UInt8
        var arguments = [UInt8]()
        switch read {
        case .root(let id):
            feature = 0
            function = 0
            arguments = [UInt8(id >> 8), UInt8(id & 255)]
        case .featureID(let index):
            feature = directory
            function = 1
            arguments = [index]
        case .buttonCount:
            feature = spy
            function = 0
        case .buttonMap:
            feature = spy
            function = 3
        case .info:
            feature = onboard
            function = 0
        case .mode:
            feature = onboard
            function = 2
        case .profile:
            feature = onboard
            function = 4
        case .buttons(let page, let offset):
            feature = onboard
            function = 5
            arguments = [UInt8(page >> 8), UInt8(page & 255), 0, offset]
        }
        guard let feature else { return nil }
        // Read-only queries can retry once. Rotate the software ID on retries
        // and on every row, excluding IDs used by name, DPI and session traffic.
        for attempt in 0...1 {
            guard DispatchTime.now() < deadline else { return nil }
            softwareID = softwareID == 10 ? 2 : softwareID + 1
            expected = [1, feature, (function << 4) | softwareID]
            reply = nil
            failed = false
            let packet = [UInt8(0x11)] + expected + arguments + [UInt8](repeating: 0, count: 16 - arguments.count)
            // SetReport transports a getter, not a configuration write.
            let sent = IOHIDDeviceSetReport(receiver, kIOHIDReportTypeOutput, 0x11, packet, packet.count)
            guard sent == kIOReturnSuccess || sent == kIOReturnBusy else { return nil }
            if sent == kIOReturnBusy {
                Thread.sleep(forTimeInterval: 0.02)
                continue
            }
            let timeout = directory == 0 && attempt == 0 ? 2.6 : 0.45
            let end = min(deadline, DispatchTime.now() + timeout)
            while !failed && reply == nil && DispatchTime.now() < end {
                CFRunLoopRunInMode(.defaultMode, 0.012, true)
            }
            if failed { return nil }
            if let reply { return reply }
        }
        return nil
    }
}
