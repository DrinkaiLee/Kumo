import AppKit
import AtlasCore
import IOKit
import IOKit.hid

package struct DetectedMouse: Identifiable, Equatable {
    package let id: String
    package let name: String
    package let vendorID: Int
    package let productID: Int
    package let transport: String
    /// Capacity of the HID interface. On a receiver it need not match the physical controls.
    package let reportedButtons: Int?
    package let isG502X: Bool
    package let nameSource: String
    package var standardButtonCount: Int { isG502X || isG304 ? 5 : min(5, max(0, reportedButtons ?? 3)) }
    package var isUnresolvedReceiver: Bool {
        guard vendorID == 0x046D, DeviceDiscovery.receivers.contains(productID), nameSource != "HID++" else {
            return false
        }
        let product = name.lowercased()
        return product.contains("receiver") || product.contains("接收器") || product == "hid mouse"
    }
    package var isG304: Bool {
        vendorID == 0x046d && ["G304", "G305"].contains(String(name.uppercased().prefix(4)))
            && (name.count == 4 || name.dropFirst(4).first == " ")
    }
    package var profile: MouseProfile { isG502X ? .g502 : (isG304 ? .g304 : .generic) }
}

/// Lifecycle methods and onChange run on the main thread. All IOKit work runs off the UI thread.
package final class DeviceDiscovery {
    package init() {}
    package static let receivers: Set<Int> = [0xC547, 0xC53F, 0xC539]
    package var onChange: (([DetectedMouse]) -> Void)?
    private let worker = DispatchQueue(label: "MouseAtlas.discovery", qos: .utility)
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var previous: [DetectedMouse] = []
    private var generation = 0
    private var scanning = false
    private var refreshPending = false
    private var lastProbe: Date = .distantPast

    package func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in self?.schedule(force: false) }
        timer.tolerance = 0.5
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() }
        refresh()
    }

    package func refresh() { schedule(force: true) }

    package func stop() {
        generation += 1
        timer?.invalidate()
        timer = nil
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        previous = []
        scanning = false
        refreshPending = false
    }

    deinit { stop() }

    private func schedule(force: Bool) {
        if scanning {
            if force { refreshPending = true }
            return
        }
        scanning = true
        let token = generation
        // Check the registry for hotplug. Reuse the identity for the same receiver only,
        // periodically revalidating it in case its paired device changes.
        let unresolved = previous.contains { $0.isUnresolvedReceiver }
        let recheck = force || Date().timeIntervalSince(lastProbe) >= (unresolved ? 12 : 60)
        let cache = recheck ? [] : previous
        if recheck { lastProbe = Date() }
        worker.async { [weak self] in
            let devices = Self.scan(reusing: cache)
            DispatchQueue.main.async { [weak self] in
                guard let self, token == self.generation else { return }
                self.scanning = false
                if force || devices != self.previous {
                    self.previous = devices
                    self.onChange?(devices)
                }
                if self.refreshPending {
                    self.refreshPending = false
                    self.refresh()
                }
            }
        }
    }

    /// Synchronous for diagnostics. Only the vendor-specific receiver interface is opened.
    package static func scan() -> [DetectedMouse] { scan(reusing: []) }

    private static func scan(reusing cache: [DetectedMouse]) -> [DetectedMouse] {
        let matching: [String: Any] = [
            kIOProviderClassKey: "IOHIDDevice",
            kIOPropertyMatchKey: ["PrimaryUsagePage": 1, "PrimaryUsage": 2],
        ]
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching as CFDictionary, &iterator) == KERN_SUCCESS
        else {
            return []
        }
        defer { IOObjectRelease(iterator) }
        var result: [DetectedMouse] = []
        while true {
            let device = IOIteratorNext(iterator)
            guard device != 0 else { break }
            defer { IOObjectRelease(device) }
            var entryID: UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(device, &entryID) == KERN_SUCCESS else { continue }
            func property(_ key: String) -> Any? {
                IORegistryEntryCreateCFProperty(device, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
            }
            let product = (property("Product") as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let transport = property("Transport") as? String ?? "HID"
            let usages = property("DeviceUsagePairs") as? [[String: Int]] ?? []
            guard
                isExternalMouse(
                    product: product, transport: transport,
                    builtIn: property("Built-In") as? Bool ?? false, usages: usages)
            else { continue }
            let vendorID = property("VendorID") as? Int ?? 0
            let productID = property("ProductID") as? Int ?? 0
            let id = String(entryID, radix: 16)
            let buttonCount =
                IORegistryEntrySearchCFProperty(
                    device, kIOServicePlane, "HIDPointerButtonCount" as CFString, kCFAllocatorDefault,
                    IOOptionBits(kIORegistryIterateRecursively)
                ) as? Int
            var pairedName: String?
            if vendorID == 0x046D, Self.receivers.contains(productID), let location = property("LocationID") as? Int {
                if let cached = cache.first(where: { $0.id == id }) {
                    pairedName = cached.nameSource == "HID++" ? cached.name : nil
                } else {
                    pairedName = ReceiverNameQuery().read(location: location, productID: productID)
                }
            }
            result.append(
                identify(
                    id: id, vendorID: vendorID, productID: productID,
                    product: product, transport: transport,
                    buttons: buttonCount, pairedName: pairedName))
        }
        return result.sorted {
            if $0.isG502X != $1.isG502X { return $0.isG502X }
            if $0.isG304 != $1.isG304 { return $0.isG304 }
            return $0.id < $1.id
        }
    }

    package static func isExternalMouse(product: String, transport: String, builtIn: Bool, usages: [[String: Int]])
        -> Bool
    {
        let compact = product.lowercased().filter { $0.isLetter }
        let touchpad = usages.contains { $0["DeviceUsagePage"] == 0x0D && $0["DeviceUsage"] == 5 }
        return !builtIn && !touchpad && transport.lowercased() != "virtual"
            && !["trackpad", "touchpad", "触控板", "触摸板", "virtualmouse"].contains { compact.contains($0) }
    }

    package static func identify(
        id: String, vendorID: Int, productID: Int, product: String,
        transport: String, buttons: Int?, pairedName: String?
    ) -> DetectedMouse {
        // Logitech G502 X LIGHTSPEED specifications (support article 7639086777111).
        // C098 belongs to the wired mouse. C547 identifies only the receiver.
        let logitech = vendorID == 0x046D
        let receiver = logitech && Self.receivers.contains(productID)
        let wired = logitech && productID == 0xC098
        let fromRadio = receiver && pairedName != nil
        let rawName = (fromRadio ? pairedName : nil) ?? product
        let words = rawName.uppercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let family = words.contains("G502X") || zip(words, words.dropFirst()).contains { $0 == "G502" && $1 == "X" }
        let recognized = wired || (logitech && family && (!receiver || fromRadio))
        let name: String
        let compact = words.first { ["G304", "G305", "G304LIGHTSPEED", "G305LIGHTSPEED"].contains($0) }
        if logitech, let compact {
            name = String(compact.prefix(4)) + " LIGHTSPEED"
        } else if recognized {
            let suffix = words.contains("PLUS") ? " PLUS" : (wired || words.contains("LIGHTSPEED") ? " LIGHTSPEED" : "")
            name = "G502 X" + suffix
        } else {
            name = rawName.isEmpty ? "HID Mouse" : rawName
        }
        return DetectedMouse(
            id: id, name: name, vendorID: vendorID, productID: productID,
            transport: transport, reportedButtons: buttons.flatMap { $0 > 0 ? $0 : nil },
            isG502X: recognized, nameSource: fromRadio ? "HID++" : (wired ? "USB ID" : "HID"))
    }
}

/// Read-only HID++ 2.0 name queries on slot 1 of the LIGHTSPEED receiver.
/// No exclusive open, input diversion, button configuration or keyboard monitoring.
private final class ReceiverNameQuery {
    private var expected: [UInt8] = []
    private var reply: [UInt8] = []

    func read(location: Int, productID: Int) -> String? {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
        let matching = [
            "VendorID": 0x046D, "ProductID": productID, "LocationID": location,
            "PrimaryUsagePage": 0xFF00, "PrimaryUsage": 1,
        ]
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)
        guard IOHIDManagerOpen(manager, 0) == kIOReturnSuccess else { return nil }
        defer { IOHIDManagerClose(manager, 0) }
        guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>, devices.count == 1,
            let device = devices.first,
            IOHIDDeviceGetProperty(device, "LocationID" as CFString) as? Int == location
        else { return nil }
        guard let loop = CFRunLoopGetCurrent() else { return nil }
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
        IOHIDDeviceRegisterInputReportCallback(
            device, buffer, 64,
            { context, status, _, _, _, report, length in
                guard status == kIOReturnSuccess, let context, length >= 7, length <= 64 else { return }
                let query = Unmanaged<ReceiverNameQuery>.fromOpaque(context).takeUnretainedValue()
                let bytes = UnsafeBufferPointer(start: report, count: length)
                guard bytes[1...3].elementsEqual(query.expected) else { return }
                query.reply = Array(bytes.dropFirst(4))
            }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDDeviceScheduleWithRunLoop(device, loop, CFRunLoopMode.defaultMode.rawValue)
        defer {
            IOHIDDeviceUnscheduleFromRunLoop(device, loop, CFRunLoopMode.defaultMode.rawValue)
            IOHIDDeviceRegisterInputReportCallback(device, buffer, 64, nil, nil)
            buffer.deallocate()
        }
        // Resolve DEVICE_NAME_TYPE (0x0005) before issuing its getLength and getName functions.
        guard let index = query(device, feature: 0, function: 0, parameters: [0, 5]).first,
            index > 0 && index < 0xFE,
            let length = query(device, feature: index, function: 0).first,
            length > 0 && length < 128
        else { return nil }
        var bytes: [UInt8] = []
        while bytes.count < Int(length) {
            let part = query(device, feature: index, function: 1, parameters: [UInt8(bytes.count)])
            guard !part.isEmpty else { return nil }
            bytes += part.prefix(Int(length) - bytes.count)
        }
        guard let name = String(bytes: bytes, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
            !name.isEmpty, name.rangeOfCharacter(from: .controlCharacters) == nil
        else { return nil }
        return name
    }

    private func query(_ device: IOHIDDevice, feature: UInt8, function: UInt8, parameters: [UInt8] = []) -> [UInt8] {
        expected = [1, feature, (function << 4) | 0x0D]
        reply.removeAll(keepingCapacity: true)
        let message = [UInt8(0x11)] + expected + parameters + [UInt8](repeating: 0, count: 16 - parameters.count)
        guard IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 0x11, message, message.count) == kIOReturnSuccess
        else { return [] }
        // A resting LIGHTSPEED mouse can need more than a second for its first radio response.
        let deadline = ProcessInfo.processInfo.systemUptime + (feature == 0 ? 2.6 : 0.65)
        while reply.isEmpty && ProcessInfo.processInfo.systemUptime < deadline {
            CFRunLoopRunInMode(.defaultMode, 0.025, true)
        }
        return reply
    }
}
