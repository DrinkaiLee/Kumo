import AppKit
import AtlasCore
import IOKit.hid
import IOKit.hidsystem

/// Passive feedback while testing in the foreground. Open only the selected
/// mouse and its associated navigation controls, without seizing either.
package final class ButtonProbe {
    package init() {}
    package var onButton: ((String, Bool) -> Void)?
    package var onSourceChange: ((Bool) -> Void)?

    package static var inputMonitoringGranted: Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    /// This is called only by the user's explicit permission button.
    package static func requestInputMonitoring() {
        guard !inputMonitoringGranted else { return }
        _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        if !inputMonitoringGranted,
            let pane = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")
        {
            NSWorkspace.shared.open(pane)
        }
    }

    private struct Selection {
        let vendor, product: Int
        let registry: String?
    }

    private var devices: [IOHIDDevice] = []
    private var selectedID: String?
    private let identity = PointerIdentity()
    private var hardware: (() -> HardwareCapabilities?)?
    private var localMonitor: Any?
    private weak var lastWindowEvent: NSEvent?
    private var observers: [NSObjectProtocol] = []
    private var feedback = ButtonFeedback()
    private var receiverKeys = [UInt16: String]()
    private var timer: Timer?

    /// A registry ID disambiguates multiple receivers with identical VID/PID.
    /// The return value means that direct, device-specific feedback is available.
    @discardableResult
    package func start(
        mouse: DetectedMouse, connected: [DetectedMouse], hardware: @escaping () -> HardwareCapabilities?
    ) -> Bool {
        precondition(Thread.isMainThread)
        stop()
        selectedID = mouse.id
        identity.update(connected)
        self.hardware = hardware
        let selection = Selection(vendor: mouse.vendorID, product: mouse.productID, registry: mouse.id)
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) {
                [weak self] _ in self?.suspend()
            },
            center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) {
                [weak self] _ in
                guard let self else { return }
                let direct = self.connect(selection)
                self.onSourceChange?(direct)
            },
        ]
        // The local path supplements HID when the receiver advertises but
        // never emits a particular usage. Deduplication happens on real edges.
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [
            .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
            .otherMouseDown, .otherMouseUp, .scrollWheel, .keyDown, .keyUp, .flagsChanged,
        ]) { [weak self] event in
            if NSApp.isActive { self?.receive(event) }
            return event
        }
        return NSApp.isActive && connect(selection)
    }

    package func stop() {
        for token in observers { NotificationCenter.default.removeObserver(token) }
        observers.removeAll()
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        localMonitor = nil
        lastWindowEvent = nil
        selectedID = nil
        hardware = nil
        identity.update([])
        suspend()
    }

    deinit {
        onButton = nil
        stop()
    }

    private func suspend() {
        for device in devices {
            IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDDeviceRegisterInputValueCallback(device, nil, nil)
            IOHIDDeviceClose(device, 0)
        }
        devices.removeAll()
        receiverKeys.removeAll()
        timer?.invalidate()
        timer = nil
        let previous = feedback.visible
        feedback = ButtonFeedback()
        for id in previous { onButton?(id, false) }
    }

    private static func registryID(_ device: IOHIDDevice) -> String? {
        var entry: UInt64 = 0
        guard IORegistryEntryGetRegistryEntryID(IOHIDDeviceGetService(device), &entry) == KERN_SUCCESS else {
            return nil
        }
        return String(entry, radix: 16)
    }

    private static func matching(_ selection: Selection) -> [IOHIDDevice] {
        // Enumerate metadata first; do not open every device with this VID/PID.
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOHIDManagerOptions.independentDevices.rawValue)
        func criterion(_ page: Int, _ usage: Int) -> [String: Int] {
            [
                kIOHIDVendorIDKey: selection.vendor, kIOHIDProductIDKey: selection.product,
                kIOHIDDeviceUsagePageKey: page, kIOHIDDeviceUsageKey: usage,
            ]
        }
        IOHIDManagerSetDeviceMatchingMultiple(
            manager,
            [
                criterion(kHIDPage_GenericDesktop, kHIDUsage_GD_Mouse),
                criterion(kHIDPage_Consumer, kHIDUsage_Csmr_ConsumerControl),
            ] as CFArray)
        guard let all = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return [] }
        // A composite G304 matches both predicates. Match by registry service,
        // not IOHIDDevice wrapper identity; multiple physical devices stay distinct.
        var handled = Set<String>()
        let found = all.filter { item in
            guard let id = registryID(item) else { return false }
            return handled.insert(id).inserted
        }
        func mouse(_ device: IOHIDDevice) -> Bool {
            IOHIDDeviceConformsTo(device, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Mouse))
        }
        let candidates = found.filter { device in
            mouse(device) && (selection.registry == nil || registryID(device) == selection.registry)
        }
        guard candidates.count == 1, let selected = candidates.first else { return [] }
        func location(_ device: IOHIDDevice) -> Int? {
            IOHIDDeviceGetProperty(device, kIOHIDLocationIDKey as CFString) as? Int
        }
        // On a composite USB receiver AC Back/Forward can live on the
        // Consumer Control collection of a different interface. Never pair
        // by name or VID/PID alone, and never subscribe to the keyboard page.
        guard let port = location(selected), port != 0,
            IOHIDDeviceGetProperty(selected, kIOHIDTransportKey as CFString) as? String == "USB"
        else { return [selected] }
        let companions = found.filter {
            !mouse($0) && location($0) == port
                && IOHIDDeviceGetProperty($0, kIOHIDTransportKey as CFString) as? String == "USB"
        }
        return [selected] + Array(companions)
    }

    /// Read descriptors only. This diagnostic never opens an input stream.
    package static func report(vendorID: Int, productID: Int, registryID: String) -> [String] {
        let selection = Selection(vendor: vendorID, product: productID, registry: registryID)
        return matching(selection).enumerated().compactMap { index, device in
            let keys = capabilities(device, filters(mouse: index == 0))
            if keys.isEmpty { return nil }
            let group = index == 0 ? "Pointer" : "Consumer"
            let names = keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            return group + " " + names.joined(separator: " ")
        }
    }
    private func connect(_ selection: Selection) -> Bool {
        suspend()
        guard selection.vendor > 0, selection.product > 0, Self.inputMonitoringGranted else { return false }
        let candidates = Self.matching(selection)
        for (index, device) in candidates.enumerated() {
            if index != 0 && devices.isEmpty { break }
            let filters = Self.filters(mouse: index == 0)
            let keys = Self.capabilities(device, filters)
            guard !keys.isEmpty, IOHIDDeviceOpen(device, 0) == kIOReturnSuccess else { continue }
            devices.append(device)
            IOHIDDeviceSetInputValueMatchingMultiple(device, filters as CFArray)
            IOHIDDeviceRegisterInputValueCallback(
                device,
                { context, status, _, value in
                    guard status == kIOReturnSuccess, let context, NSApp.isActive else { return }
                    let probe = Unmanaged<ButtonProbe>.fromOpaque(context).takeUnretainedValue()
                    let element = IOHIDValueGetElement(value)
                    guard probe.devices.contains(where: { $0 === IOHIDElementGetDevice(element) }),
                        let action = ButtonProbe.classify(element)
                    else { return }
                    probe.apply(action, IOHIDValueGetIntegerValue(value))
                }, Unmanaged.passUnretained(self).toOpaque())
            IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        }
        return !devices.isEmpty
    }

    private static func filters(mouse: Bool) -> [[String: Int]] {
        let navigation = [
            kHIDUsage_Csmr_ACBack, kHIDUsage_Csmr_ACForward,
            kHIDUsage_Csmr_ACPanLeft, kHIDUsage_Csmr_ACPanRight,
        ]
        var result = navigation.map { [kIOHIDElementUsagePageKey: kHIDPage_Consumer, kIOHIDElementUsageKey: $0] }
        if mouse {
            result += [
                [kIOHIDElementUsagePageKey: kHIDPage_Button],
                [kIOHIDElementUsagePageKey: kHIDPage_GenericDesktop, kIOHIDElementUsageKey: kHIDUsage_GD_Wheel],
                [kIOHIDElementUsagePageKey: kHIDPage_Consumer, kIOHIDElementUsageKey: kHIDUsage_Csmr_ACPan],
            ]
        }
        return result
    }

    private static func capabilities(_ device: IOHIDDevice, _ filters: [[String: Int]]) -> Set<String> {
        var result = Set<String>()
        for match in filters {
            let elements = IOHIDDeviceCopyMatchingElements(device, match as CFDictionary, 0) as? [IOHIDElement] ?? []
            for element in elements {
                switch classify(element) {
                case .button(let id): result.insert(id)
                case .vertical: result.formUnion(["up", "down"])
                case .horizontal: result.formUnion(["tiltL", "tiltR"])
                case nil: break
                }
            }
        }
        return result
    }

    private enum Action: Equatable {
        case button(String)
        case vertical, horizontal
    }

    private static func buttonID(_ n: Int) -> String {
        // Higher HID slots are not automatically the corresponding G keys.
        n <= 5 ? "G\(n)" : "B\(n)"
    }

    private static func classify(_ element: IOHIDElement) -> Action? {
        classify(
            Int(IOHIDElementGetUsagePage(element)), Int(IOHIDElementGetUsage(element)),
            relative: IOHIDElementIsRelative(element))
    }

    private static func classify(_ page: Int, _ usage: Int, relative: Bool) -> Action? {
        switch (page, usage) {
        case (kHIDPage_Button, 1...): return .button(buttonID(usage))
        case (kHIDPage_GenericDesktop, kHIDUsage_GD_Wheel): return .vertical
        case (kHIDPage_Consumer, kHIDUsage_Csmr_ACPan) where relative: return .horizontal
        case (kHIDPage_Consumer, kHIDUsage_Csmr_ACBack): return .button("G4")
        case (kHIDPage_Consumer, kHIDUsage_Csmr_ACForward): return .button("G5")
        case (kHIDPage_Consumer, kHIDUsage_Csmr_ACPanLeft): return .button("tiltL")
        case (kHIDPage_Consumer, kHIDUsage_Csmr_ACPanRight): return .button("tiltR")
        default: return nil
        }
    }

    package func receive(_ event: NSEvent) {
        // The canvas may also receive a click delivered directly by AppKit.
        // The normal local monitor and the responder share the same event.
        guard lastWindowEvent !== event else { return }
        lastWindowEvent = event
        if let cg = event.cgEvent, let sender = identity.confirmedReceiver(cg), sender.id != selectedID { return }
        switch event.type {
        case .keyDown, .keyUp, .flagsChanged:
            // Only translate a key emitted by this very receiver's USB interface.
            // Never infer the sender from the character or a nearby mouse movement.
            guard event.type == .flagsChanged || !event.isARepeat, let cg = event.cgEvent,
                let mouse = identity.confirmedReceiver(cg), mouse.id == selectedID,
                let table = hardware?(), table.registryID == mouse.id
            else { return }
            if event.type == .flagsChanged {
                guard let (key, flag) = table.modifierControl(scanCode: event.keyCode) else { return }
                apply(.button(key), cg.flags.contains(flag) ? 1 : 0, local: true)
            } else if event.type == .keyDown,
                let control = table.shortcutControl(scanCode: event.keyCode, flags: cg.flags)
            {
                receiverKeys[event.keyCode] = control
                apply(.button(control), 1, local: true)
            } else if event.type == .keyUp, let control = receiverKeys.removeValue(forKey: event.keyCode) {
                apply(.button(control), 0, local: true)
            }
        case .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseUp, .rightMouseUp, .otherMouseUp:
            // An NSEvent down/up type already identifies a mouse button.
            // Bridged devices and accessibility input can use a different subtype.
            let number: Int
            switch event.type {
            case .leftMouseDown, .leftMouseUp: number = 1
            case .rightMouseDown, .rightMouseUp: number = 2
            default: number = max(3, event.buttonNumber + 1)
            }
            let id = Self.buttonID(number)
            let down = event.type == .leftMouseDown || event.type == .rightMouseDown || event.type == .otherMouseDown
            // An AppKit menu or tracking loop may have consumed the last up.
            // A fresh mouseDown must still start a new visible click.
            apply(.button(id), down ? 1 : 0, local: true)
        case .scrollWheel where event.phase.isEmpty && event.momentumPhase.isEmpty:
            let sign: CGFloat = event.isDirectionInvertedFromDevice ? -1 : 1
            let x = event.scrollingDeltaX * sign
            let y = event.scrollingDeltaY * sign
            // AppKit horizontal deltas use the opposite sign to HID AC Pan.
            if abs(x) > abs(y) {
                guard !event.modifierFlags.contains(.shift) else { return }
                apply(.horizontal, x > 0 ? -1 : 1)
            } else if y != 0 {
                apply(.vertical, y > 0 ? 1 : -1)
            }
        default: break
        }
    }

    package func receivePhysical(_ key: String, down: Bool) {
        deliver(feedback.button(key, down: down, at: ProcessInfo.processInfo.systemUptime, source: .receiver))
    }

    private func apply(_ action: Action, _ amount: Int, local: Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        let changes: [(String, Bool)]
        switch action {
        case .button(let key):
            changes = feedback.button(key, down: amount != 0, at: now, source: local ? .window : .hid)
        case .vertical where amount != 0:
            changes = feedback.pulse(amount > 0 ? "up" : "down", at: now)
        case .horizontal where amount != 0:
            changes = feedback.pulse(amount > 0 ? "tiltR" : "tiltL", at: now)
        default: return
        }
        deliver(changes)
    }
    private func deliver(_ changes: [ButtonFeedback.Edge]) {
        for (id, down) in changes { onButton?(id, down) }
        if timer == nil && feedback.needsTimer {
            let clock = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
                guard let self else { return }
                let keys = self.feedback.expire(at: ProcessInfo.processInfo.systemUptime)
                for key in keys { self.onButton?(key, false) }
                if !self.feedback.needsTimer {
                    self.timer?.invalidate()
                    self.timer = nil
                }
            }
            timer = clock
            RunLoop.main.add(clock, forMode: .common)
        }
    }

    package static func selfCheck() {
        precondition(classify(9, 4, relative: false) == .button("G4"))
        precondition(classify(9, 6, relative: false) == .button("B6"))
        precondition(classify(12, 0x224, relative: false) == .button("G4"))
        precondition(classify(12, 0x225, relative: false) == .button("G5"))
        precondition(classify(12, 0x236, relative: false) == .button("tiltL"))
        precondition(classify(12, 0x237, relative: false) == .button("tiltR"))
        precondition(classify(12, 0x238, relative: true) == .horizontal)
        precondition(classify(12, 0x238, relative: false) == nil)
        precondition(classify(7, 4, relative: false) == nil && classify(1, 0x30, relative: true) == nil)
        var state = ButtonFeedback()
        precondition(state.button("G4", down: true, at: 0).count == 1)
        precondition(state.button("G4", down: true, at: 0.001).isEmpty)
        precondition(state.button("G4", down: false, at: 0.01).isEmpty)
        precondition(state.expire(at: 0.05).isEmpty)
        precondition(state.button("G4", down: true, at: 0.08).map { $0.1 } == [false, true])
        precondition(state.expire(at: 0.2).isEmpty)
        precondition(state.button("G4", down: false, at: 0.3).count == 1)
        _ = state.button("G2", down: true, at: 0.4, source: .window)
        precondition(state.button("G2", down: true, at: 0.6, source: .window).map { $0.1 } == [false, true])
        _ = state.button("G2", down: false, at: 0.8, source: .window)
        _ = state.pulse("tiltR", at: 1.0)
        _ = state.pulse("tiltR", at: 1.1)
        precondition(state.expire(at: 1.2).isEmpty && state.expire(at: 1.27) == ["tiltR"])
        _ = state.pulse("up", at: 2.0)
        _ = state.pulse("down", at: 2.01)
        precondition(state.pulse("up", at: 2.02).last?.1 == true)
        precondition(filters(mouse: false).allSatisfy { $0[kIOHIDElementUsagePageKey] == kHIDPage_Consumer })
        print("PASS mouse, navigation and tilt usage filters, quick clicks, held buttons and repeated wheel pulses")
    }
}
