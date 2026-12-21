import Foundation
import IOKit
import IOKit.hid

/// Read-only feedback for the foreground window. A DPI change cannot
/// distinguish a DPI step from a temporary shift or a change made by software.
package final class HardwareStatus {
    package init() {}
    package var onSample: ((Int?, Int?) -> Void)?
    package var onBattery: ((BatteryReading?) -> Void)?
    private var current: StatusReader?
    private let queue = DispatchQueue(label: "MouseAtlas.receiver-status", qos: .utility)

    package func start(registryID: String, vendorID: Int, productID: Int, testing: Bool = false) {
        precondition(Thread.isMainThread)
        stop()
        guard vendorID == 0x046D, DeviceDiscovery.receivers.contains(productID),
            let entry = UInt64(registryID, radix: 16)
        else { return }
        let reader = StatusReader()
        current = reader
        reader.onBattery = { [weak self, weak reader] value in
            DispatchQueue.main.async { [weak self, weak reader] in
                guard let self, let reader, self.current === reader else { return }
                self.onBattery?(value)
            }
        }
        queue.async { [weak self] in
            reader.poll(entry: entry, product: productID, testing: testing) { dpi, profile in
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.current === reader else { return }
                    self.onSample?(dpi, profile)
                }
            }
        }
    }

    package func stop() {
        precondition(Thread.isMainThread)
        current?.cancel()
        current = nil
    }

    deinit { current?.cancel() }
}

/// One receiver, one worker run loop. Only the cancellation signal crosses
/// threads. The first successful sample is a baseline, then only changes emit.
private final class StatusReader {
    var onBattery: ((BatteryReading?) -> Void)?
    private let cancellation = DispatchSemaphore(value: 0)
    private var stopped = false
    private var expected: [UInt8] = []
    private var reply: [UInt8]?
    private var failed = false

    func cancel() { cancellation.signal() }

    private func cancelled(until deadline: DispatchTime = .now()) -> Bool {
        if !stopped && cancellation.wait(timeout: deadline) == .success { stopped = true }
        return stopped
    }

    // The ID is that of the mouse service. Bind the vendor interface to
    // that exact USB location, even if several receivers share a product ID.
    private func location(_ entry: UInt64, _ product: Int) -> Int? {
        let mouse = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(entry))
        guard mouse != 0 else { return nil }
        defer { IOObjectRelease(mouse) }
        func value(_ key: String) -> Int? {
            IORegistryEntryCreateCFProperty(mouse, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Int
        }
        guard value("VendorID") == 0x046D, value("ProductID") == product,
            value("PrimaryUsagePage") == 1, value("PrimaryUsage") == 2
        else { return nil }
        return value("LocationID")
    }

    func poll(entry: UInt64, product: Int, testing: Bool, emit: (Int?, Int?) -> Void) {
        // Transient contention and sleeping receivers are common at launch.
        // Close the old handle before retrying; cancellation interrupts the wait.
        var delay = 1
        while !cancelled() {
            observe(entry: entry, product: product, testing: testing) { dpi, profile in
                delay = 1
                emit(dpi, profile)
            }
            if cancelled(until: .now() + .seconds(delay)) { return }
            delay = min(8, delay * 2)
        }
    }

    private func observe(entry: UInt64, product: Int, testing: Bool, emit: (Int?, Int?) -> Void) {
        guard !cancelled(), let port = location(entry, product) else { return }
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
        let match = [
            "VendorID": 0x046D, "ProductID": product, "LocationID": port,
            "PrimaryUsagePage": 0xFF00, "PrimaryUsage": 1,
        ]
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
        guard IOHIDManagerOpen(manager, 0) == kIOReturnSuccess else { return }
        defer { IOHIDManagerClose(manager, 0) }
        guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>, devices.count == 1,
            let device = devices.first, let loop = CFRunLoopGetCurrent(),
            IOHIDDeviceGetProperty(device, "LocationID" as CFString) as? Int == port
        else { return }
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
        IOHIDDeviceRegisterInputReportCallback(
            device, buffer, 64,
            { context, status, _, _, reportID, bytes, count in
                guard let context, status == kIOReturnSuccess, (6...64).contains(count),
                    let packet = LightspeedFrame.decode(
                        Array(UnsafeBufferPointer(start: bytes, count: count)), reportID: reportID)
                else { return }
                let session = Unmanaged<StatusReader>.fromOpaque(context).takeUnretainedValue()
                guard session.expected.count == 3, packet[1] == session.expected[0] else { return }
                if (packet[2] == 0xFF || packet[2] == 0x8F) && packet[3...4].elementsEqual(session.expected.dropFirst()) {
                    session.failed = true
                } else if packet[1...3].elementsEqual(session.expected) {
                    session.reply = Array(packet.dropFirst(4).prefix(5))
                }
            }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDDeviceScheduleWithRunLoop(device, loop, CFRunLoopMode.defaultMode.rawValue)
        defer {
            IOHIDDeviceUnscheduleFromRunLoop(device, loop, CFRunLoopMode.defaultMode.rawValue)
            IOHIDDeviceRegisterInputReportCallback(device, buffer, 64, nil, nil)
            buffer.deallocate()
        }
        // Discover feature indices independently for each receiver session.
        let interval: DispatchTimeInterval = .milliseconds(testing ? 200 : 1000)
        guard let dpiID = read(device, .findDPI)?.first, dpiID < 0xFE else { return }
        var lastDPI: Int?
        var lastSlot: Int?
        var profiles: UInt8?
        var nextProfileDiscovery = DispatchTime.now()
        var battery: BatterySource?
        var nextBattery = DispatchTime.now()
        var failedDPI = 0

        while !cancelled() {
            let next = DispatchTime.now() + interval
            // Publish DPI before probing optional onboard profiles. A missing or
            // slow secondary feature must not suppress a valid sensor reading.
            if dpiID != 0 {
                if let dpi = ReceiverReading.dpi(read(device, .dpi(dpiID))) {
                    failedDPI = 0
                    if lastDPI != dpi {
                        lastDPI = dpi
                        emit(dpi, lastSlot)
                    }
                } else {
                    failedDPI += 1
                    if failedDPI >= 3 {
                        onBattery?(nil)
                        return
                    }
                }
            }
            if profiles == nil, DispatchTime.now() >= nextProfileDiscovery {
                nextProfileDiscovery = .now() + .seconds(15)
                if let id = read(device, .findProfiles)?.first, (1..<0xFE).contains(id),
                    read(device, .mode(id))?.first == 1 {
                    profiles = id
                }
            }
            if let id = profiles {
                if let slot = ReceiverReading.profile(read(device, .profile(id))) {
                    if slot != lastSlot {
                        lastSlot = slot
                        emit(lastDPI, slot)
                    }
                } else {
                    profiles = nil
                    nextProfileDiscovery = .now() + .seconds(5)
                }
            }
            if DispatchTime.now() >= nextBattery {
                if battery == nil { battery = batterySource(device) }
                let sample = battery.flatMap { source in
                    source.feature.decode(capabilities: source.capabilities,
                        status: read(device, .battery(source.id, source.feature.statusFunction)))
                }
                onBattery?(sample)
                // Rediscover after a failed read, never at the button test cadence.
                if sample == nil { battery = nil }
                nextBattery = .now() + .seconds(sample?.refreshSeconds ?? 30)
            }
            if dpiID == 0 && profiles == nil && battery == nil { return }
            if cancelled(until: next) { return }
        }
    }

    private struct BatterySource {
        let feature: BatteryFeature
        let id: UInt8
        let capabilities: [UInt8]
    }

    private func batterySource(_ device: IOHIDDevice) -> BatterySource? {
        for feature in BatteryFeature.allCases {
            guard let id = read(device, .findBattery(feature))?.first else { return nil }
            if id == 0 { continue }
            guard id < 0xFE,
                let caps = read(device, .battery(id, feature.capabilitiesFunction)), caps.count >= 2
            else { return nil }
            return BatterySource(feature: feature, id: id, capabilities: caps)
        }
        return nil
    }

    private enum Request {
        case findDPI, findProfiles
        case findBattery(BatteryFeature), battery(UInt8, UInt8)
        case dpi(UInt8)
        case mode(UInt8)
        case profile(UInt8)
        var fields: [UInt8] {
            // Software ID 0xB differs from the name reader's ID 0xD.
            switch self {
            case .findDPI: return [0, 0x0B, 0x22, 0x01]
            case .findProfiles: return [0, 0x0B, 0x81, 0x00]
            case .findBattery(let feature): return [0, 0x0B, 0x10, feature.rawValue]
            case .battery(let id, let function): return [id, function << 4 | 0x0B, 0, 0]
            case .dpi(let id), .mode(let id): return [id, 0x2B, 0, 0]
            case .profile(let id): return [id, 0x4B, 0, 0]
            }
        }
    }

    private func read(_ device: IOHIDDevice, _ request: Request) -> [UInt8]? {
        guard !cancelled() else { return nil }
        let packet = [UInt8(0x11), 1] + request.fields + [UInt8](repeating: 0, count: 14)
        expected = Array(packet[1...3])
        reply = nil
        failed = false
        // SetReport is the receiver's transport for these read requests.
        guard
            IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 0x11, packet, packet.count)
                == kIOReturnSuccess
        else { return nil }
        // Allow a sleeping receiver time to wake only for initial discovery.
        let timeout: Double
        if case .findDPI = request { timeout = 2.6 } else { timeout = 0.3 }
        let end = DispatchTime.now() + timeout
        while !cancelled() && !failed && DispatchTime.now() < end {
            if let reply { return reply }
            CFRunLoopRunInMode(.defaultMode, 0.012, true)
        }
        return nil
    }
}

enum ReceiverReading {
    static func dpi(_ bytes: [UInt8]?) -> Int? {
        guard let bytes, bytes.count >= 5, bytes[0] == 0 else { return nil }
        let current = Int(bytes[1]) * 256 + Int(bytes[2])
        let value = current == 0 ? Int(bytes[3]) * 256 + Int(bytes[4]) : current
        return value > 0 ? value : nil
    }

    static func profile(_ bytes: [UInt8]?) -> Int? {
        guard let bytes, bytes.count >= 2, bytes[0] <= 1, (1...15).contains(bytes[1]) else { return nil }
        return Int(bytes[1])
    }
}
