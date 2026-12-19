import AppKit

/// One non-exclusive session per USB receiver, only while it has an assigned
/// firmware key or during an explicit foreground test. Never edits flash.
package final class LightspeedHub {
    package init() {}
    package var onChange: (() -> Void)?
    package var onButton: ((DetectedMouse, String, Bool) -> Void)?
    package var onTest: ((String, Bool) -> Void)?
    private var devices = [String: DetectedMouse]()
    package private(set) var tables = [String: HardwareCapabilities]()
    private var sessions = [String: LightspeedSession]()
    private var retries = [String: Int]()
    private var pending = [String: DispatchWorkItem]()
    private var active = Set<String>()
    private var failed = Set<String>()
    private var reading = Set<String>()
    private var assignments = [String: Set<String>]()
    private var held = [String: Set<String>]()
    private var testDevice: String?
    private var foregroundTest = false
    private var closed = false
    private let worker = DispatchQueue(label: "MouseAtlas.capabilities", qos: .utility)
    package func streaming(_ id: String) -> Bool { active.contains(id) }
    package func notice(_ mouse: DetectedMouse) -> String? {
        let id = mouse.id
        if pending[id] != nil { return "正在重连按键接口…" }
        if failed.contains(id) { return "按键接口未响应，请唤醒鼠标并刷新。" }
        if testDevice == id && !active.contains(id) && devices[id] != nil {
            if reading.contains(id) || sessions[id] != nil { return "正在连接硬件按键…" }
            return "硬件接口不可用，正在使用系统事件。"
        }
        if !(assignments[id] ?? []).isEmpty && !reading.contains(id) && tables[id]?.spyIndex == nil {
            return "专用按键接口未响应，普通按键仍可使用。"
        }
        return nil
    }
    package func discover(_ found: [DetectedMouse], force: Bool = false) {
        guard !closed else { return }
        let supported = found.filter { ($0.isG304 || $0.isG502X) && DeviceDiscovery.receivers.contains($0.productID) }
        let next = Dictionary(uniqueKeysWithValues: supported.map { ($0.id, $0) })
        for (id, mouse) in devices where next[id] != mouse {
            close(id)
            tables[id] = nil
            resetRetry(id)
            assignments[id] = nil
        }
        devices = next
        for mouse in supported where force || tables[mouse.id] == nil {
            let id = mouse.id
            guard reading.insert(id).inserted else { continue }
            if force { resetRetry(id) }
            worker.async { [weak self] in
                let result = HardwareCapabilities.read(mouse)
                DispatchQueue.main.async { [weak self] in
                    guard let self, !self.closed else { return }
                    self.reading.remove(id)
                    guard self.devices[id] == mouse else {
                        if self.devices[id] != nil { self.discover(Array(self.devices.values)) }
                        return
                    }
                    if self.tables[id] != result { self.close(id) }
                    self.tables[id] = result
                    self.failed.remove(id)
                    if result == nil { self.scheduleRetry(mouse) }
                    self.reconcile()
                    self.onChange?()
                }
            }
        }
    }
    /// Snapshot banner only. This never requests a stream.
    package func seed(_ table: HardwareCapabilities) { tables[table.registryID] = table }
    package func configure(_ requests: [String: Set<String>]) {
        if assignments != requests {
            assignments = requests
            for id in devices.keys { resetRetry(id) }
        }
        reconcile()
    }
    package func test(_ mouse: DetectedMouse?, receive: ((String, Bool) -> Void)? = nil) {
        if foregroundTest != (mouse != nil) || mouse?.id != testDevice {
            for id in Array(held.keys) { release(id) }
        }
        foregroundTest = mouse != nil
        testDevice = mouse?.id
        onTest = receive
        if let mouse {
            resetRetry(mouse.id)
            if tables[mouse.id] == nil { discover(Array(devices.values)) }
        }
        reconcile()
    }
    private func reconcile() {
        guard !closed else { return }
        for (id, mouse) in devices {
            guard let table = tables[id], table.supportsButtonReports else {
                close(id)
                continue
            }
            let wanted = (assignments[id] ?? []).filter { table.needsPhysicalNotification($0) }
            let needed = foregroundTest ? testDevice == id : !wanted.isEmpty
            if !needed {
                close(id)
                continue
            }
            guard sessions[id] == nil, !failed.contains(id) else { continue }
            let stream = LightspeedSession(mouse: mouse, hardware: table)
            sessions[id] = stream
            stream.onEvent = { [weak self, weak stream] key, down in
                guard let self, let stream, self.sessions[id] === stream else { return }
                self.receive(key, down: down, from: mouse)
            }
            stream.onState = { [weak self, weak stream] ready in
                guard let self, let stream, self.sessions[id] === stream else { return }
                if ready {
                    self.active.insert(id)
                    self.resetRetry(id)
                } else {
                    self.close(id)
                    self.scheduleRetry(mouse)
                }
                self.onChange?()
            }
            stream.start()
        }
    }
    /// The tester shows the entire physical report, including native buttons.
    /// Outside testing the regular HID path already handles those controls.
    private func receive(_ key: String, down: Bool, from mouse: DetectedMouse) {
        let id = mouse.id
        guard !closed, let table = tables[id], table.registryID == id else { return }
        if foregroundTest {
            if testDevice == id { onTest?(key, down) }
            return
        }
        if down {
            guard assignments[id]?.contains(key) == true, table.needsPhysicalNotification(key),
                held[id, default: []].insert(key).inserted
            else { return }
        } else if held[id]?.remove(key) == nil {
            return
        }
        onButton?(mouse, key, down)
    }

    private func resetRetry(_ id: String) {
        pending.removeValue(forKey: id)?.cancel()
        failed.remove(id)
        retries[id] = nil
    }

    /// A waking receiver may answer the model query before its button service.
    /// Retry only while a consumer needs that physical device.
    private func scheduleRetry(_ mouse: DetectedMouse) {
        let id = mouse.id
        failed.insert(id)
        let count = retries[id, default: 0]
        guard pending[id] == nil, count < 2, testDevice == id || assignments[id]?.isEmpty == false else { return }
        retries[id] = count + 1
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pending[id] = nil
            guard self.devices[id] == mouse, !self.closed,
                self.testDevice == id || self.assignments[id]?.isEmpty == false
            else { return }
            self.failed.remove(id)
            self.tables[id] = nil
            self.discover(Array(self.devices.values))
        }
        pending[id] = item
        DispatchQueue.main.asyncAfter(deadline: .now() + (count == 0 ? 0.5 : 2.0), execute: item)
    }

    private func release(_ id: String) {
        let keys = held.removeValue(forKey: id) ?? []
        if let mouse = devices[id] { for key in keys { onButton?(mouse, key, false) } }
    }
    private func close(_ id: String) {
        release(id)
        active.remove(id)
        guard let stream = sessions.removeValue(forKey: id) else { return }
        stream.onEvent = nil
        stream.onState = nil
        stream.stop()
    }
    package func finish() {
        closed = true
        for task in pending.values { task.cancel() }
        pending.removeAll()
        for id in Array(sessions.keys) { close(id) }
        onButton = nil
        onChange = nil
        onTest = nil
    }
}

extension HardwareCapabilities {
    package func needsPhysicalNotification(_ key: String) -> Bool {
        switch key {
        case "G6", "G7", "G8", "G9": return true
        case "tiltL", "tiltR":
            // A factory tilt already generates horizontal Quartz wheel events.
            // Use the physical path only for relocated onboard functions.
            guard let button = button(for: key) else { return false }
            return button.special != 1 && button.special != 2
        default: return false
        }
    }
}

extension HardwareCapabilities {
    // USB keyboard usages A...Z in macOS physical key-code order. Unknown
    // usages and duplicate button assignments pass through unchanged.
    /// Resolve only a unique, single-modifier onboard assignment. Left and
    /// right key codes are distinguished before the CG modifier mask is used.
    package func modifierControl(scanCode: UInt16) -> (String, CGEventFlags)? {
        let codes: [UInt16] = [59, 56, 58, 55, 62, 60, 61, 54]
        let flags: [CGEventFlags] = [.maskControl, .maskShift, .maskAlternate, .maskCommand]
        guard let index = codes.firstIndex(of: scanCode) else { return nil }
        let candidates = buttons.filter { $0.keyboardUsage == 0 && $0.keyboardModifiers == UInt8(1 << index) }
        guard candidates.count == 1 else { return nil }
        return (candidates[0].controlID, flags[index % 4])
    }
    private static let letterCodes: [UInt16] = [
        0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46, 45, 31, 35, 12, 15, 1, 17, 32, 9, 13, 7, 16, 6,
    ]
    package func shortcutControl(scanCode: UInt16, flags: CGEventFlags) -> String? {
        let masked = flags.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift])
        var match: String?
        for entry in buttons {
            guard let key = entry.keyboardUsage, (4...29).contains(key), let mods = entry.keyboardModifiers,
                Self.letterCodes[Int(key - 4)] == scanCode
            else { continue }
            var expected = CGEventFlags()
            if mods & 0x11 != 0 { expected.insert(.maskControl) }
            if mods & 0x22 != 0 { expected.insert(.maskShift) }
            if mods & 0x44 != 0 { expected.insert(.maskAlternate) }
            if mods & 0x88 != 0 { expected.insert(.maskCommand) }
            guard !expected.isEmpty, expected == masked else { continue }
            if match != nil || !needsPhysicalNotification(entry.controlID) { return nil }
            match = entry.controlID
        }
        return match
    }
}

extension LightspeedHub {
    package static func selfCheck() {
        func mouse(_ name: String, _ product: Int) -> DetectedMouse {
            DeviceDiscovery.identify(
                id: String(product), vendorID: 0x046D, productID: product,
                product: "USB Receiver", transport: "USB", buttons: 16, pairedName: name)
        }
        let large = mouse("G502 X LIGHTSPEED", 0xC547)
        let compact = mouse("G304 LIGHTSPEED", 0xC53F)
        let receiverInfo = HardwareCapabilities(
            registryID: large.id, locationID: 1, spyIndex: 10,
            onboardIndex: 9, reprogrammableIndex: nil, gKeysIndex: nil, buttonCount: 11,
            buttonMap: (1...11).map { UInt8($0) }, mode: 1, profile: 1,
            buttons: [
                .init(slot: 11, controlID: "G7", raw: 0x8002_0807),
                .init(slot: 5, controlID: "G6", raw: 0x8002_0100),
                .init(slot: 7, controlID: "tiltL", raw: 0x8002_080c),
                .init(slot: 8, controlID: "tiltR", raw: 0x9002_0000),
            ])
        precondition(receiverInfo.shortcutControl(scanCode: 2, flags: .maskCommand) == "G7")
        precondition(receiverInfo.shortcutControl(scanCode: 2, flags: [.maskShift, .maskCommand]) == nil)
        precondition(receiverInfo.shortcutControl(scanCode: 2, flags: .maskControl) == nil)
        precondition(receiverInfo.shortcutControl(scanCode: 34, flags: .maskCommand) == "tiltL")
        precondition(receiverInfo.modifierControl(scanCode: 59)?.0 == "G6")
        precondition(receiverInfo.modifierControl(scanCode: 59)?.1 == .maskControl)
        precondition(receiverInfo.modifierControl(scanCode: 62) == nil)
        precondition(
            receiverInfo.needsPhysicalNotification("tiltL") && !receiverInfo.needsPhysicalNotification("tiltR"))
        precondition(receiverInfo.controlID(forBit: 4) == "G6" && receiverInfo.controlID(forBit: 5) == "G5")
        precondition(receiverInfo.controlID(forBit: 10) == "G7")

        // Seed lookup tables only. Without discovered devices, configure/test
        // cannot open a receiver. Drive the same callback as a live session.
        let hub = LightspeedHub()
        hub.seed(receiverInfo)
        hub.seed(
            HardwareCapabilities(
                registryID: compact.id, locationID: 2, spyIndex: 8,
                onboardIndex: 7, reprogrammableIndex: nil, gKeysIndex: nil, buttonCount: 6,
                buttonMap: [1, 2, 3, 4, 5, 0], mode: 1, profile: 1, buttons: []))
        let all = ["G1", "G2", "G3", "G4", "G5", "G6", "G7", "G8", "G9", "tiltL", "tiltR"]
        var tested = [String]()
        var routed = [String]()
        hub.onButton = { source, key, down in
            routed.append(source.id + (down ? "+" : "-") + key)
        }
        hub.configure([large.id: ["G4", "G5", "G7", "tiltL", "tiltR"], compact.id: ["G6"]])
        for (selected, other, keys) in [(large, compact, all), (compact, large, Array(all.prefix(6)))] {
            tested.removeAll()
            hub.test(selected) { key, down in tested.append((down ? "+" : "-") + key) }
            for key in keys {
                for down in [true, false] {
                    hub.receive(key, down: down, from: other)
                    hub.receive(key, down: down, from: selected)
                }
            }
            precondition(tested == keys.flatMap { ["+" + $0, "-" + $0] } && routed.isEmpty)
        }
        hub.test(nil)
        for key in all {
            for down in [true, true, false, false] { hub.receive(key, down: down, from: large) }
        }
        hub.receive("G6", down: true, from: compact)
        hub.configure([:])
        hub.receive("G6", down: false, from: compact)
        precondition(
            routed == [
                large.id + "+G7", large.id + "-G7", large.id + "+tiltL", large.id + "-tiltL",
                compact.id + "+G6", compact.id + "-G6",
            ])
        precondition(hub.sessions.isEmpty && hub.reading.isEmpty)
        hub.finish()
        print("PASS physical button testing, selected mouse isolation and assigned-key dispatch")
    }
}
