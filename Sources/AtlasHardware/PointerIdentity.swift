import AppKit
import IOKit.hid
import IOKit.hidsystem

extension DetectedMouse {
    /// Per-model preferences survive unplug/replug. USB receivers can advertise
    /// the same VID/PID for different paired models, and often have no serial.
    /// Never store the per-boot IORegistry entry ID as a preferences key.
    package var profileID: String {
        let model = name.precomposedStringWithCanonicalMapping.lowercased()
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let escaped = model.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? model
        return String(format: "%04X-%04X-", vendorID, productID) + escaped
    }
}

/// Refresh the registry snapshot on the main thread when devices change. The
/// event tap only consults this in-memory snapshot. No IOKit calls on its path.
package final class PointerIdentity {
    package init() {}
    // Quartz exposes no public hardware identifier on a mouse event. Field 87
    // is undocumented, can be absent, and is trusted only after an exact match
    // to a connected HID service. Unknown nonzero senders always pass through.
    private static let senderField = CGEventField(rawValue: 87)
    private let lock = NSLock()
    private var sources = Sources()
    private var connected = [DetectedMouse]()
    private var enabled = false
    private var devices = [ObjectIdentifier: (device: IOHIDDevice, owner: String)]()
    private var timebase = mach_timebase_info_data_t()
    package private(set) var hasHIDFallback = false

    private enum Kind: Hashable {
        case vertical, horizontal
        case down(Int)
        case up(Int)
    }

    private struct Sources {
        var mice: [String: DetectedMouse] = [:]
        var keys: [String: String] = [:]
        var senders: [UInt64: String] = [:]
        var ambiguous = Set<UInt64>()
        // One timestamp per input kind and receiver. No trajectory or history.
        var stamps: [Kind: [String: UInt64]] = [:]

        mutating func add(sender: UInt64, owner: String) {
            guard sender > 0, !ambiguous.contains(sender) else { return }
            if let old = senders[sender], old != owner {
                senders.removeValue(forKey: sender)
                ambiguous.insert(sender)
            } else {
                senders[sender] = owner
            }
        }

        func match(_ sender: UInt64, kind: Kind, at timestamp: UInt64) -> DetectedMouse? {
            if sender != 0 { return senders[sender].flatMap { mice[$0] } }
            if mice.count == 1 { return mice.values.first }
            guard timestamp > 0, let candidates = stamps[kind] else { return nil }
            // Match the actual report time, not the most recently active mouse.
            // Decline a match when another device did the same thing nearby.
            var hit: String?
            for (id, sample) in candidates {
                let difference = timestamp > sample ? timestamp - sample : sample - timestamp
                if difference > 2_000_000 { continue }
                guard hit == nil, difference <= 500_000 else { return nil }
                hit = id
            }
            return hit.flatMap { mice[$0] }
        }
    }

    /// For a shortcut emitted by a receiver, never use a timing guess or the
    /// single-mouse fallback. An ordinary keyboard must stay independent.
    package func confirmedReceiver(_ event: CGEvent) -> DetectedMouse? {
        guard let field = Self.senderField else { return nil }
        let sender = UInt64(bitPattern: event.getIntegerValueField(field))
        guard sender != 0 else { return nil }
        lock.lock()
        defer { lock.unlock() }
        guard let id = sources.senders[sender] else { return nil }
        return sources.mice[id]
    }

    package func device(for event: CGEvent) -> DetectedMouse? { resolve(event)?.mouse }

    /// Cached at discovery time to avoid text normalization inside the tap.
    package func profileID(for event: CGEvent) -> String? { resolve(event)?.key }

    private func resolve(_ event: CGEvent) -> (mouse: DetectedMouse, key: String)? {
        let kind: Kind
        switch event.type {
        case .scrollWheel:
            guard event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0,
                event.getIntegerValueField(.scrollWheelEventScrollPhase) == 0,
                event.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0
            else { return nil }
            kind =
                event.getIntegerValueField(.scrollWheelEventDeltaAxis2) != 0
                    || event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2) != 0 ? .horizontal : .vertical
        case .leftMouseDown: kind = .down(1)
        case .leftMouseUp: kind = .up(1)
        case .rightMouseDown: kind = .down(2)
        case .rightMouseUp: kind = .up(2)
        case .otherMouseDown, .otherMouseUp:
            let n = Int(event.getIntegerValueField(.mouseEventButtonNumber))
            guard (2...63).contains(n) else { return nil }
            kind = event.type == .otherMouseDown ? .down(n + 1) : .up(n + 1)
        default: return nil
        }
        let sender = Self.senderField.map { UInt64(bitPattern: event.getIntegerValueField($0)) } ?? 0
        let timestamp = event.timestamp
        lock.lock()
        defer { lock.unlock() }
        guard let mouse = sources.match(sender, kind: kind, at: timestamp),
            let key = sources.keys[mouse.id]
        else { return nil }
        return (mouse, key)
    }

    package func update(_ connected: [DetectedMouse]) {
        precondition(Thread.isMainThread)
        self.connected = connected
        rebuild()
    }

    /// No input stream is opened before explicit activation. Calling again
    /// after a permission change re-evaluates the optional sender-less path.
    package func setEnabled(_ enabled: Bool) {
        precondition(Thread.isMainThread)
        let allowed = enabled && connected.count > 1 && Self.canObserve
        guard enabled != self.enabled || allowed != hasHIDFallback else { return }
        self.enabled = enabled
        rebuild()
    }

    private static var canObserve: Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    private func rebuild() {
        stopObserving()
        var next = Sources()
        var roots = [(UInt64, String)]()
        for mouse in connected {
            guard let root = UInt64(mouse.id, radix: 16), root != 0 else { continue }
            next.mice[mouse.id] = mouse
            next.keys[mouse.id] = mouse.profileID
            next.add(sender: root, owner: mouse.id)
            let service = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(root))
            guard service != 0 else { continue }
            defer { IOObjectRelease(service) }
            roots.append((root, mouse.id))
            Self.mapServices(service, owner: mouse.id, into: &next)
            Self.mapCompanions(of: service, mouse: mouse, into: &next)
        }
        lock.lock()
        sources = next
        lock.unlock()
        guard enabled, connected.count > 1, roots.count == connected.count, Self.canObserve,
            mach_timebase_info(&timebase) == KERN_SUCCESS, timebase.denom > 0
        else { return }
        // A partial observer would favour one of two otherwise indistinguishable mice.
        for (root, id) in roots where !observe(root, owner: id) {
            stopObserving()
            return
        }
        hasHIDFallback = true
    }

    /// The event sender is usually an IOHIDEventService under the IOHIDDevice
    /// from discovery. Do not claim unrelated USB siblings or user clients.
    private static func mapServices(_ root: io_service_t, owner: String, into next: inout Sources) {
        var iterator = io_iterator_t()
        guard
            IORegistryEntryCreateIterator(
                root, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively),
                &iterator) == KERN_SUCCESS
        else { return }
        defer { IOObjectRelease(iterator) }
        while true {
            let child = IOIteratorNext(iterator)
            if child == 0 { break }
            defer { IOObjectRelease(child) }
            guard
                IOObjectConformsTo(child, "IOHIDInterface") != 0 || IOObjectConformsTo(child, "IOHIDEventService") != 0
            else { continue }
            var id = UInt64(0)
            if IORegistryEntryGetRegistryEntryID(child, &id) == KERN_SUCCESS {
                next.add(sender: id, owner: owner)
            }
        }
    }

    private static func mapCompanions(of service: io_service_t, mouse: DetectedMouse, into next: inout Sources) {
        guard mouse.transport == "USB", mouse.vendorID == 0x046D,
            DeviceDiscovery.receivers.contains(mouse.productID),
            let location = IORegistryEntryCreateCFProperty(
                service, "LocationID" as CFString,
                kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int, location != 0
        else { return }
        let matching: [String: Any] = [
            kIOProviderClassKey: "IOHIDDevice",
            kIOPropertyMatchKey: ["VendorID": mouse.vendorID, "ProductID": mouse.productID, "LocationID": location],
        ]
        var iterator = io_iterator_t()
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching as CFDictionary, &iterator) == KERN_SUCCESS
        else { return }
        defer { IOObjectRelease(iterator) }
        while true {
            let other = IOIteratorNext(iterator)
            if other == 0 { break }
            defer { IOObjectRelease(other) }
            guard
                let pairs = IORegistryEntryCreateCFProperty(
                    other, "DeviceUsagePairs" as CFString,
                    kCFAllocatorDefault, 0)?.takeRetainedValue() as? [[String: Int]],
                pairs.contains(where: {
                    ($0["DeviceUsagePage"] == 12 && $0["DeviceUsage"] == 1)
                        || ($0["DeviceUsagePage"] == 1 && $0["DeviceUsage"] == 6)
                }),
                !pairs.contains(where: { $0["DeviceUsagePage"] == 1 && $0["DeviceUsage"] == 2 })
            else { continue }
            var id = UInt64(0)
            guard IORegistryEntryGetRegistryEntryID(other, &id) == KERN_SUCCESS else { continue }
            next.add(sender: id, owner: mouse.id)
            mapServices(other, owner: mouse.id, into: &next)
        }
    }

    /// Nonexclusive, narrow filters. Never request a permission, open a
    /// keyboard, or observe motion or keyboard HID elements.
    private func observe(_ root: UInt64, owner: String) -> Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(root))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        guard let device = IOHIDDeviceCreate(kCFAllocatorDefault, service),
            IOHIDDeviceConformsTo(device, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Mouse)),
            IOHIDDeviceOpen(device, 0) == kIOReturnSuccess
        else { return false }
        let filters =
            [
                [kIOHIDElementUsagePageKey: kHIDPage_GenericDesktop, kIOHIDElementUsageKey: kHIDUsage_GD_Wheel],
                [kIOHIDElementUsagePageKey: kHIDPage_Consumer, kIOHIDElementUsageKey: kHIDUsage_Csmr_ACPan],
            ] + (1...64).map { [kIOHIDElementUsagePageKey: kHIDPage_Button, kIOHIDElementUsageKey: $0] }
        IOHIDDeviceSetInputValueMatchingMultiple(device, filters as CFArray)
        devices[ObjectIdentifier(device)] = (device, owner)
        IOHIDDeviceRegisterInputValueCallback(
            device,
            { context, status, _, value in
                guard status == kIOReturnSuccess, let context else { return }
                let manager = Unmanaged<PointerIdentity>.fromOpaque(context).takeUnretainedValue()
                manager.sample(value)
            }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        return true
    }

    private func sample(_ value: IOHIDValue) {
        let element = IOHIDValueGetElement(value)
        guard let owner = devices[ObjectIdentifier(IOHIDElementGetDevice(element))]?.owner else { return }
        let page = Int(IOHIDElementGetUsagePage(element))
        let usage = Int(IOHIDElementGetUsage(element))
        let amount = IOHIDValueGetIntegerValue(value)
        let kind: Kind
        switch (page, usage) {
        case (kHIDPage_Button, 1...64): kind = amount == 0 ? .up(usage) : .down(usage)
        case (kHIDPage_GenericDesktop, kHIDUsage_GD_Wheel) where amount != 0: kind = .vertical
        case (kHIDPage_Consumer, kHIDUsage_Csmr_ACPan) where amount != 0: kind = .horizontal
        default: return
        }
        // IOHIDValue uses mach absolute time. Quartz timestamps are nanoseconds.
        let ticks = IOHIDValueGetTimeStamp(value)
        let n = UInt64(timebase.numer)
        let d = UInt64(timebase.denom)
        let stamp = (ticks / d) * n + (ticks % d) * n / d
        lock.lock()
        sources.stamps[kind, default: [:]][owner] = stamp
        lock.unlock()
    }

    private func stopObserving() {
        for (device, _) in devices.values {
            IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDDeviceRegisterInputValueCallback(device, nil, nil)
            IOHIDDeviceClose(device, 0)
        }
        devices.removeAll()
        hasHIDFallback = false
    }

    deinit { stopObserving() }

    package static func selfCheck() {
        func fixture(_ entry: String, _ model: String) -> DetectedMouse {
            DeviceDiscovery.identify(
                id: entry, vendorID: 0x046D, productID: 0xC547, product: "USB Receiver",
                transport: "USB", buttons: 16, pairedName: model)
        }
        let a = fixture("a", "G502 X LIGHTSPEED")
        let b = fixture("b", "G304 LIGHTSPEED")
        precondition(a.profileID != b.profileID && a.profileID == fixture("c", a.name).profileID)
        var table = Sources()
        table.mice[a.id] = a
        table.add(sender: 0xa1, owner: a.id)
        precondition(table.match(0, kind: .vertical, at: 0) == a)
        precondition(table.match(0xff, kind: .vertical, at: 0) == nil)
        table.mice[b.id] = b
        table.add(sender: 0xb1, owner: b.id)
        precondition(table.match(0, kind: .vertical, at: 0) == nil)
        precondition(table.match(0xa1, kind: .vertical, at: 0) == a)
        precondition(table.match(0xb1, kind: .down(4), at: 0) == b)
        table.add(sender: 0xa1, owner: b.id)
        precondition(table.match(0xa1, kind: .vertical, at: 0) == nil)
        let now: UInt64 = 100_000_000
        table.stamps[.vertical] = [a.id: now]
        precondition(table.match(0, kind: .vertical, at: now + 200_000) == a)
        precondition(table.match(0, kind: .horizontal, at: now) == nil)
        precondition(table.match(0, kind: .vertical, at: now + 4_000_000) == nil)
        table.stamps[.vertical]?[b.id] = now - 150_000
        precondition(table.match(0, kind: .vertical, at: now) == nil)
        print("PASS per-mouse profiles, registry senders, ambiguous and missing source isolation")
    }
}
