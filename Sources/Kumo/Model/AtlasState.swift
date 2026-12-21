import AppKit
import AtlasCore
import AtlasHardware

final class PanelNavigation: ObservableObject {
    @Published var current = WorkspaceTab.layout
}

enum DeviceWorkspace: String, CaseIterable {
    case keyboard = "键盘"
    case mouse = "鼠标"
}

/// Changing the visible page should not invalidate the mouse inspector.
final class WorkspaceNavigation: ObservableObject {
    @Published fileprivate(set) var current = DeviceWorkspace.mouse
}

final class AtlasState: ObservableObject {
    let input = InputController()
    let navigation = PanelNavigation()
    let keyboardView = KeyboardScene()
    let workspaceNavigation = WorkspaceNavigation()
    var workspace: DeviceWorkspace { workspaceNavigation.current }

    func selectWorkspace(_ next: DeviceWorkspace) {
        guard next != workspace else { return }
        // Leave the active mouse and its driver running, but never capture a
        // test press or shortcut from the keyboard workspace.
        if next == .keyboard {
            stopTesting()
            AtlasBindingsRecorder.Coordinator.cancelActive()
            input.closeEditor()
            hover = nil
            if locatedKey != nil { locatedKey = nil }
            if scrubPose != nil { scrubPose = nil }
            if info { info = false }
        } else if keyboardView.scrubPose != nil {
            keyboardView.scrubPose = nil
        }
        workspaceNavigation.current = next
    }

    var tab: WorkspaceTab {
        get { navigation.current }
        set {
            guard newValue != navigation.current else { return }
            stopTesting()
            if hover != nil { hover = nil }
            if locatedKey != nil { locatedKey = nil }
            navigation.current = newValue
        }
    }
    let library: MouseLibrary
    init(library: MouseLibrary = MouseLibrary()) {
        self.library = library
    }
    @Published private(set) var preview: String?
    @Published private(set) var definition: MouseDefinition?
    private(set) var shell = Shell()
    private(set) var modelRevision = 0
    var onCatalogChange: (() -> Void)?
    var onOpeningFrame: ((ModelViewport) -> Void)?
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
        locatedKey = nil
        hover = nil
        more = false
        scrubPose = nil
        orbit = Orbit()
    }
    func showModel(_ model: String?) {
        selectWorkspace(.mouse)
        // Both built-in mice are editable in the preview. Opening one via
        // Settings must use the same device as the header switcher.
        if input.editingPreview, let model, let sample = devices.first(where: { library.match($0)?.id == model }) {
            if sample != device || preview != nil { switchDevice(sample) }
            tab = .layout
            return
        }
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
        selectWorkspace(.mouse)
        if let current = devices.first(where: { library.match($0)?.id == id }) {
            switchDevice(current)
            tab = .layout
        } else {
            showModel(id)
        }
        onCatalogChange?()
    }
    func count(extra: Bool) -> Int {
        let n = definition?.groups(extra).reduce(0) { $0 + $1.rows.count } ?? 0
        return n
    }
    func control(_ id: String) -> Control? { allControls.first { $0.id == id } }
    private let discovery = DeviceDiscovery()
    private let probe = ButtonProbe()
    private let hardware = HardwareStatus()
    @Published var lastResolution: Int?
    @Published private(set) var lastBattery: BatteryReading? {
        didSet { input.updateBattery(lastBattery) }
    }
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
        if !active { hover = nil }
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
        hardware.onBattery = { [weak self] value in
            guard let self, self.device == device, !self.showingPreview, self.lastBattery != value else { return }
            self.lastBattery = value
        }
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
        hardware.onBattery = nil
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
    // A temporary view changes neither manual rotation nor the saved zoom and pan.
    @Published var scrubPose: Pose?
    var displayOrbit: Orbit {
        guard let scrubPose, scrubPose != orbit.pose else { return orbit }
        var preview = Orbit()
        preview.choose(scrubPose)
        return preview
    }
    @Published var labels = true
    @Published var grid = true
    @Published var hidden = true
    // Retain an editing target for the footer, never a visual selection.
    @Published var locatedKey: String?
    @Published private var hoverKey: String?
    var hover: String? {
        get { hoverKey }
        set { if newValue != hoverKey { hoverKey = newValue } }
    }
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
    func allowDirectInput() {
        guard input.runningSession else { return }
        PermissionHelper.shared.show(.inputMonitoring)
    }
    // A row identifies an action, while multiple actions can illuminate the
    // same part of the model (e.g. wheel up and down both point to G3).
    enum RowState {
        case idle, hovered, pressed
    }
    func rowState(_ id: String) -> RowState {
        if testing { return pressed.contains(id) ? .pressed : .idle }
        return hover == id ? .hovered : .idle
    }

    var focus: Set<String> {
        if testing { return Set(pressed.map { control($0)?.target ?? $0 }) }
        guard let hover else { return [] }
        return [control(hover)?.target ?? hover]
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
                let hardware = [
                    lastBattery?.caption, lastResolution.map { "\($0) DPI" }, lastProfile.map { "板载配置 \($0)" }
                ].compactMap { $0 }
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
            lastBattery = nil
            lastResolution = nil
            lastProfile = nil
        }
        device = next
        preview = nil
        display(next.flatMap { library.match($0) })
        input.select(next, available: devices)
        if input.editingPreview && supportsReceiverStatus { sample(1600, 1) }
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
    func setView(_ pose: Pose, preservingRow: String? = nil) {
        if scrubPose != nil { scrubPose = nil }
        orbit.choose(pose)
        if hover != preservingRow { hover = nil }
    }
    func selectCamera(_ pose: Pose) {
        switch workspace {
        case .mouse: setView(pose)
        case .keyboard: keyboardView.choose(pose)
        }
    }
    func toggleLabels() {
        switch workspace {
        case .mouse: labels.toggle()
        case .keyboard:
            if keyboardView.layer == .exploded { keyboardView.notes.toggle() }
            else if keyboardView.layer == .assembled { keyboardView.labels.toggle() }
        }
    }
    func zoom(_ factor: Double) { orbit.zoom = clamp(orbit.zoom * factor, 0.45, 3.5) }
    func locate(_ key: String?, fromList: Bool = false) {
        if locatedKey != key { locatedKey = key }
        guard let key else { return }
        let button = control(key)
        let target = button?.target ?? key
        if let definition {
            let extra = definition.groups(true).contains { $0.rows.contains { $0.id == key } }
            if more != extra { more = extra }
        }
        guard fromList else { return }
        // A new pose invalidates canvas hits, but the row stays under the pointer.
        if let pose = button?.preferredView {
            setView(pose, preservingRow: key)
        } else if shell.targets[target] != nil && (orbit.pose != .iso || orbit.zoom != 1 || orbit.pan != .zero) {
            setView(.top, preservingRow: key)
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
        guard workspace == .mouse, let device, canTest else { return }
        hover = nil
        locatedKey = nil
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
