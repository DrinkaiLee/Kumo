//
//  VirtualTrackpadIdentity.swift
//  Kumo
//

import Foundation
import IOKit
import IOKit.hid

/// Sender for simulated scrolling. Only looks up existing IORegistry entries.
/// No HID device is opened or created, and no input reports are requested.
final class VirtualTrackpadIdentity: @unchecked Sendable {
    static let shared = VirtualTrackpadIdentity()
    private init() {}

    // Scrolling threads read only the cache. Registry work and all IOKit
    // notification lifetimes are confined to one serial queue.
    private let lock = NSLock()
    private var users = 0
    private var cachedSender: Int64?
    private let queue = DispatchQueue(label: "Kumo.trackpad.registry", qos: .utility)
    private var port: IONotificationPortRef?
    private var iterators: [io_iterator_t] = []

    var sender: Int64? { lock.withLock { cachedSender } }

    func retain() {
        let first = lock.withLock {
            users += 1
            return users == 1
        }
        if first { queue.async { self.reconcile() } }
    }

    func release() {
        let last = lock.withLock {
            guard users > 0 else { return false }
            users -= 1
            if users == 0 { cachedSender = nil }
            return users == 0
        }
        if last { queue.async { self.reconcile() } }
    }

    private func reconcile() {
        guard lock.withLock({ users > 0 }) else {
            stopWatching()
            return
        }
        if port == nil { startWatching() }
        refresh()
    }

    private func refresh() {
        // Without both arrival and removal notifications we cannot safely
        // keep a physical sender cached. Let the normal scroll path handle it.
        let id = port == nil ? nil : Self.multitouchDeviceID()
        lock.withLock { if users > 0 { cachedSender = id } }
    }

    private func startWatching() {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        self.port = port
        IONotificationPortSetDispatchQueue(port, queue)
        for kind in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            let status = IOServiceAddMatchingNotification(
                port, kind, IOServiceMatching("AppleMultitouchDevice"),
                { context, changed in
                    guard let context else { return }
                    // The singleton outlives all registered callbacks.
                    let owner = Unmanaged<VirtualTrackpadIdentity>.fromOpaque(context).takeUnretainedValue()
                    guard owner.iterators.contains(changed) else { return }
                    VirtualTrackpadIdentity.drain(changed)
                    owner.refresh()
                }, Unmanaged.passUnretained(self).toOpaque(), &iterator)
            guard status == KERN_SUCCESS else {
                stopWatching()
                return
            }
            iterators.append(iterator)
            Self.drain(iterator)  // Draining the initial result arms the notification.
        }
    }

    private func stopWatching() {
        guard let port else { return }
        IONotificationPortSetDispatchQueue(port, nil)
        for iterator in iterators { IOObjectRelease(iterator) }
        iterators.removeAll()
        IONotificationPortDestroy(port)
        self.port = nil
    }

    private static func drain(_ iterator: io_iterator_t) {
        while case let device = IOIteratorNext(iterator), device != 0 { IOObjectRelease(device) }
    }

    static func multitouchDeviceID() -> Int64? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleMultitouchDevice"), &iterator)
            == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var external: Int64?
        while case let device = IOIteratorNext(iterator), device != 0 {
            defer { IOObjectRelease(device) }
            guard let builtIn = trackpadIsBuiltIn(device) else { continue }
            var id: UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(device, &id) == KERN_SUCCESS, id != 0 else { continue }
            if builtIn { return Int64(bitPattern: id) }
            external = min(external ?? Int64.max, Int64(bitPattern: id))
        }
        return external
    }

    /// AppleMultitouchDevice also matches mice. Require a Touch Pad collection
    /// and a trackpad driver or product, and reject any Touch Screen collection.
    private static func trackpadIsBuiltIn(_ device: io_service_t) -> Bool? {
        var driver: io_registry_entry_t = 0
        guard IORegistryEntryGetParentEntry(device, kIOServicePlane, &driver) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(driver) }
        func property(_ entry: io_registry_entry_t, _ key: String) -> AnyObject? {
            IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }
        var touchpad = false
        var connected = false
        var builtIn = false
        var named = IOObjectConformsTo(driver, "AppleMultitouchTrackpadHIDEventDriver") != 0
        for entry in [device, driver] {
            if let transport = property(entry, "Transport") as? String {
                switch transport {
                case "Virtual": return nil
                case "USB", "Bluetooth", "BluetoothLowEnergy", "Bluetooth Low Energy": connected = true
                default: break
                }
            }
            if let name = property(entry, "Product") as? String, name.localizedCaseInsensitiveContains("trackpad") {
                named = true
            }
            if property(entry, "Built-In") as? Bool == true { builtIn = true }
            let usages = property(entry, "DeviceUsagePairs") as? [[String: Int]] ?? []
            for usage in usages where usage["DeviceUsagePage"] == kHIDPage_Digitizer {
                if usage["DeviceUsage"] == kHIDUsage_Dig_TouchScreen { return nil }
                if usage["DeviceUsage"] == kHIDUsage_Dig_TouchPad { touchpad = true }
            }
        }
        guard touchpad, named, builtIn || connected else { return nil }
        // CoreHID virtual devices can advertise a physical transport. Reject
        // user-created ancestors instead of relying only on their product name.
        func physical(_ entry: io_registry_entry_t, depth: Int) -> Bool {
            if IOObjectConformsTo(entry, "IOHIDUserDevice") != 0
                || IOObjectConformsTo(entry, "IOHIDResource") != 0
                || property(entry, "VirtualDevice") as? Bool == true { return false }
            var parent: io_registry_entry_t = 0
            guard depth > 0,
                  IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent) == KERN_SUCCESS else { return true }
            defer { IOObjectRelease(parent) }
            return physical(parent, depth: depth - 1)
        }
        return physical(device, depth: 5) ? builtIn : nil
    }
}
