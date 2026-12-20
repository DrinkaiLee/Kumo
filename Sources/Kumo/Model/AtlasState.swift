import AppKit
import AtlasCore
import AtlasHardware

final class AtlasState: ObservableObject {
    let input = InputController()
    @Published var tab = WorkspaceTab.layout
    let library = MouseLibrary()
    @Published private(set) var preview: String?
    @Published private(set) var definition: MouseDefinition?
    private(set) var shell = Shell()
    private(set) var modelRevision = 0
    var onCatalogChange: (() -> Void)?
    var showingPreview: Bool { preview != nil || device == nil }
    var isCompact: Bool { definition?.id == "g304" }
    var hasWheelGroup: Bool { !(definition?.groups(true).isEmpty ?? true) }
    var allControls: [Control] { definition?.controls ?? Layout.generic(device).flatMap(\.rows) }
    var isBuiltin: Bool { definition.map { library.isBuiltin($0.id) } ?? false }

    private func display(_ candidate: MouseDefinition?) {
        let file = candidate.flatMap { try? library.file($0.id) }
        shell = file?.shell ?? MouseLibrary.fallback
        modelRevision &+= 1
        definition = file?.definition
        selected = nil
        hover = nil
        more = false
        orbit = Orbit()
    }
    func showModel(_ model: String?) {
        stopTesting(resume: false)
        suspendHardware()
        input.closeEditor()
        preview = model
        let candidate = model.flatMap { library.definition($0) } ?? device.flatMap { library.match($0) }
        display(candidate)
        resumeHardware()
        tab = .layout
    }
    func activateImported(_ id: String) {
        if let current = devices.first(where: { library.match($0)?.id == id }) {
            switchDevice(current)
            tab = .layout
        } else {
            showModel(id)
        }
        onCatalogChange?()
    }
    func count(extra: Bool) -> String {
        let n = definition?.groups(extra).reduce(0) { $0 + $1.rows.count } ?? 0
        return String(format: "%02d", n)
    }
    func control(_ id: String) -> Control? { allControls.first { $0.id == id } }
    private let discovery = DeviceDiscovery()
    private let probe = ButtonProbe()
    private let hardware = HardwareStatus()
    @Published var lastResolution: Int?
    @Published var lastProfile: Int?
    @Published var sleepingReceivers = 0
    private var interactive = false
    private var statusVisible = false
    private var foreground = false
    var supportsReceiverStatus: Bool {
        guard let device, !showingPreview else { return false }
        return (device.isG304 || device.isG502X) && DeviceDiscovery.receivers.contains(device.productID)
    }
    // A visible window can show sensor readings even when a different app
    // has focus. Button notifications, on the other hand, are foreground only.
    func setWindowVisible(_ visible: Bool) {
        guard statusVisible != visible else { return }
        statusVisible = visible
        if visible { resumeHardware() } else { suspendHardware() }
    }
    func setForeground(_ active: Bool) {
        guard foreground != active else { return }
        foreground = active
        if testing && statusVisible {
            suspendHardware()
            resumeHardware()
        }
    }
    // The rendering CLI also uses this reader, without activating button testing.
    func observeStatus() {
        guard supportsReceiverStatus, let device else { return }
        hardware.onSample = { [weak self] dpi, slot in
            guard let self, self.device?.id == device.id, !self.showingPreview else { return }
            self.sample(dpi, slot)
        }
        hardware.start(registryID: device.id, vendorID: device.vendorID, productID: device.productID, testing: testing && foreground)
    }
    @Published var feedback: String?
    @Published var unknown: String?
    private var downAliases = [String: String]()
    private var calibrationKey: String { "MouseAtlas.labels." + (definition?.name ?? "HID") }
    private var aliases: [String: String] {
        get {
            guard interactive else { return [:] }
            return UserDefaults.standard.dictionary(forKey: calibrationKey) as? [String: String] ?? [:]
        }
        set { if interactive { UserDefaults.standard.set(newValue, forKey: calibrationKey) } }
    }
    var hasAliases: Bool { !aliases.isEmpty }
    func mark(_ key: String) {
        guard let button = unknown, button.hasPrefix("B"), control(key) != nil else { return }
        var labels = aliases.filter { $0.value != key }
        labels[button] = key
        aliases = labels
        unknown = nil
        lastEvent = key
        seen.remove(button)
        seen.insert(key)
    }
    func forgetLabels() {
        aliases = [:]
        unknown = nil
        seen.removeAll()
        lastEvent = nil
    }
    func suspendHardware() {
        input.testHardware(nil)
        input.testing = false
        hardware.stop()
        hardware.onSample = nil
        feedback = nil
    }
    private func resumeHardware() {
        guard interactive, statusVisible, canTest, let device else { return }
        observeStatus()
        guard testing, foreground else { return }
        input.testing = true
        guard gaming else { return }
        // Request only the chosen receiver's vendor-defined button report.
        // macOS separately gates the optional standard HID listener.
        input.testHardware(device) { [weak self] key, down in
            guard let self, self.testing, NSApp.isActive, self.device?.id == device.id else { return }
            self.probe.receivePhysical(key, down: down)
        }
    }
    func sample(_ resolution: Int?, _ profileNumber: Int?) {
        if let slot = profileNumber, let old = lastProfile, old != slot {
            if interactive { input.reloadHardware() }
            if testing {
                feedback = "板载配置  \(old) → \(slot)"
                more = false
            }
        } else if testing, let dpi = resolution, let old = lastResolution, old != dpi {
            feedback = "DPI  \(old) → \(dpi)"
            more = false
        }
        if let resolution, resolution != lastResolution { lastResolution = resolution }
        if let profileNumber, profileNumber != lastProfile { lastProfile = profileNumber }
    }
    @Published var device: DetectedMouse?
    @Published var devices: [DetectedMouse] = []
    @Published var scanning = true
    @Published var orbit = Orbit()
    @Published var labels = true
    @Published var grid = true
    @Published var hidden = true
    @Published var selected: String?
    @Published var hover: String?
    @Published var more = false
    @Published var testing = false
    @Published var direct = false
    @Published var pressed: Set<String> = []
    @Published var lastEvent: String?
    @Published var info = false
    @Published var seen: Set<String> = []
    var gaming: Bool { definition != nil }
    var canTest: Bool { device != nil && preview == nil }
    var canRequestInput: Bool { !ButtonProbe.inputMonitoringGranted }
    func allowDirectInput() { PermissionHelper.shared.show(.inputMonitoring) }
    var focus: Set<String> {
        if testing { return Set(pressed.map { control($0)?.target ?? $0 }) }
        return Set([hover ?? selected].compactMap { $0 }.map { control($0)?.target ?? $0 })
    }
    var groups: [SectionGroup] {
        definition?.groups(more) ?? Layout.generic(device)
    }
    var heading: String {
        if let definition { return preview == nil && isBuiltin ? device?.name ?? definition.name : definition.name }
        return device?.name ?? (scanning ? "正在识别鼠标" : "未连接鼠标")
    }
    var details: String {
        if let definition {
            if preview == nil {
                let hardware = [lastResolution.map { "\($0) DPI" }, lastProfile.map { "板载配置 \($0)" }].compactMap { $0 }
                if !hardware.isEmpty {
                    let keys = definition.controls.filter {
                        $0.programmable && !["wheel:up", "wheel:down"].contains($0.input)
                    }.count
                    return hardware.joined(separator: "  ·  ") + "  ·  \(keys) 键"
                }
            }
            return definition.formattedSize
        }
        return device?.reportedButtons.map { "HID 上报 \($0) 个按键位" } ?? "通用 HID 鼠标"
    }
    var linkName: String {
        if preview != nil { return "机型预览" }
        guard let d = device else { return scanning ? "识别中" : "未连接" }
        if d.nameSource == "HID++" { return "无线" }
        return d.transport
    }
    func begin() {
        interactive = true
        library.loadUserModels()
        input.begin()
        statusVisible = true
        foreground = NSApp.isActive
        discovery.onChange = { [weak self] devices in self?.apply(devices) }
        discovery.start()
    }
    func apply(_ found: [DetectedMouse]) {
        scanning = false
        // A receiver that answered no name query is not a second live mouse.
        let available = found.filter { !$0.isUnresolvedReceiver }
        sleepingReceivers = found.count - available.count
        let previous = devices
        devices = available
        let added = available.first { candidate in !previous.contains(where: { $0.id == candidate.id }) }
        let previousChoice = available.first(where: { $0.id == device?.id })
        let next = (previous.isEmpty ? nil : added) ?? previousChoice ?? available.first
        if next != device {
            switchDevice(next)
        } else if previous != available {
            input.select(next, available: available)
        }
    }
    func switchDevice(_ next: DetectedMouse?) {
        stopTesting(resume: false)
        suspendHardware()
        if device != next {
            lastResolution = nil
            lastProfile = nil
        }
        device = next
        preview = nil
        display(next.flatMap { library.match($0) })
        input.select(next, available: devices)
        resumeHardware()
    }
    func refresh() {
        scanning = true
        discovery.refresh()
        if interactive && statusVisible { observeStatus() }
        input.reloadHardware()
    }
    func end() {
        interactive = false
        statusVisible = false
        stopTesting()
        suspendHardware()
        discovery.stop()
        input.end()
    }
    func setView(_ pose: Pose) {
        orbit.choose(pose)
        hover = nil
    }
    func zoom(_ factor: Double) { orbit.zoom = clamp(orbit.zoom * factor, 0.45, 3.5) }
    func select(_ key: String?, fromList: Bool = false) {
        if key == nil || key == selected {
            selected = nil
            return
        }
        guard let key else { return }
        selected = key
        let button = control(key)
        let target = button?.target ?? key
        if gaming { more = definition?.groups(true).contains { $0.rows.contains { $0.id == key } } == true }
        if fromList {
            if let pose = button?.preferredView {
                setView(pose)
            } else if shell.targets[target] != nil && (orbit.pose != .iso || orbit.zoom != 1 || orbit.pan != .zero) {
                setView(.top)
            }
        }
    }
    func event(_ key: String, _ down: Bool) {
        let resolved = allControls.first { $0.eventKey == key }
        var corrected = resolved?.id ?? key
        if resolved == nil && key.hasPrefix("B") && isBuiltin {
            if down {
                corrected = aliases[key] ?? key
                downAliases[key] = corrected
            } else {
                corrected = downAliases.removeValue(forKey: key) ?? key
            }
        } else if resolved == nil {
            return
        }
        if down {
            feedback = nil
            unknown = resolved == nil && corrected.hasPrefix("B") ? corrected : nil
            pressed.insert(corrected)
            lastEvent = corrected
            seen.insert(corrected)
            if gaming && control(corrected) != nil {
                more = definition?.groups(true).contains { $0.rows.contains { $0.id == corrected } } == true
            }
        } else {
            pressed.remove(corrected)
        }
    }
    func testClick(_ event: NSEvent) -> Bool {
        guard testing, NSApp.isActive else { return false }
        probe.receive(event)
        return true
    }
    func clearTestResults() {
        seen.removeAll()
        lastEvent = nil
        feedback = nil
        unknown = nil
    }
    func startTesting() {
        guard let device, canTest else { return }
        hover = nil
        selected = nil
        lastEvent = nil
        pressed = []
        seen = []
        more = false
        testing = true
        setView(.iso)
        probe.onButton = { [weak self] id, down in self?.event(id, down) }
        probe.onSourceChange = { [weak self] on in self?.direct = on }
        direct = probe.start(mouse: device, connected: devices) { [weak self] in self?.input.hardware }
        resumeHardware()
    }
    func stopTesting(resume: Bool = true) {
        if !testing { return }
        suspendHardware()
        unknown = nil
        downAliases.removeAll()
        probe.onButton = nil
        probe.onSourceChange = nil
        probe.stop()
        pressed = []
        seen = []
        testing = false
        direct = false
        lastEvent = nil
        if resume { resumeHardware() }
    }
}
