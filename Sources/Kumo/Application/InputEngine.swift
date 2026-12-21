import AppKit
import AtlasHardware

/// Compiled reference objects keep allocation and serialization out of event taps.
private struct PreparedMouse {
    let preset: DevicePreset
    let apps: OPTIONS_APPLICATION_DEFAULT
    let bindings: OPTIONS_BUTTONS_DEFAULT
    init(_ preset: DevicePreset) {
        self.preset = preset
        apps = OPTIONS_APPLICATION_DEFAULT()
        apps.allowlist = preset.allowlist
        apps.applications = EnhanceArray<Application>(withArray: preset.rules, matchKey: "path")
        bindings = OPTIONS_BUTTONS_DEFAULT()
        bindings.binding = preset.bindings
    }
    func lookup(_ app: NSRunningApplication?) -> Application? {
        apps.applications.get(by: app?.bundleURL?.path) ?? apps.applications.get(by: app?.executableURL?.path)
    }
}

final class InputEngine {
    private let pointer = PointerIdentity()
    weak var hardware: LightspeedHub?
    private struct HeldOutput: Hashable {
        let owner: String
        let code: UInt16
    }
    private var withheld = Set<HeldOutput>()
    private var mapped = [String: PreparedMouse]()
    private var selected: String?
    private var acquired: String?
    private var mouseIDs = [String: String]()
    private var loaded = false
    private var installed = false
    private var front: NSRunningApplication?
    private var lastTarget: NSRunningApplication?
    private let ignored = OPTIONS_BUTTONS_DEFAULT()
    var testing = false { didSet { if installed { LogiCenter.shared.registry.deviceProfilesChanged() } } }
    var hasHIDFallback: Bool { pointer.hasHIDFallback }
    var ready: Bool { installed && AtlasEventGate.isRunning }
    func repair() -> Bool { installed && AtlasEventGate.repair() }

    func update(_ mice: [DetectedMouse], selected: DetectedMouse?, shelf: ProfileShelf) {
        pointer.update(mice)
        self.selected = selected?.profileID
        mouseIDs = Dictionary(
            mice.map { ("\($0.vendorID):\($0.productID)", $0.profileID) }, uniquingKeysWith: { a, b in a == b ? a : "" }
        )
        var next = [String: PreparedMouse]()
        for mouse in mice {
            let id = mouse.profileID
            if next[id] == nil { next[id] = mapped[id] ?? PreparedMouse(shelf.get(mouse)) }
        }
        mapped = next
        if let current = acquired, mapped[current] == nil {
            acquired = nil
            if installed {
                cancelMotion()
                InputProcessor.shared.clearActiveBindings()
            }
        }
        guard installed else { return }
        LogiCenter.shared.registry.deviceProfilesChanged()
        if let id = self.selected { use(id, reset: true) } else { Options.shared.buttons = ignored }
    }
    func changed(_ device: DetectedMouse, profile: DevicePreset) {
        mapped[device.profileID] = PreparedMouse(profile)
        if installed { LogiCenter.shared.registry.deviceProfilesChanged() }
        if installed && (acquired == device.profileID || acquired == nil) {
            cancelMotion()
            use(device.profileID, reset: true)
        }
    }
    private func use(_ id: String, reset: Bool = false) {
        guard let prepared = mapped[id] else { return }
        if reset || acquired != id {
            if acquired != id && installed { cancelMotion() }
            acquired = id
            let opts = Options.shared
            opts.scroll = prepared.preset.scroll
            opts.application = prepared.apps
            opts.scrollNormalizeTiming = prepared.preset.frameSync
            AtlasEventGate.baseButtons = prepared.bindings
            bind(prepared, to: front)
        }
    }
    /// The upstream button cache is global. Resolve its effective list when
    /// the active app or physical input device changes, including empty lists.
    private func bind(_ prepared: PreparedMouse, to app: NSRunningApplication?) {
        let rule = prepared.lookup(app)
        let group = prepared.preset.permits(rule, app) ? (rule?.buttons ?? prepared.bindings) : ignored
        if Options.shared.buttons !== group {
            Options.shared.buttons = group
            ButtonUtils.shared.invalidateCache()
        }
    }
    func focusChanged() {
        front = NSWorkspace.shared.frontmostApplication
        lastTarget = nil
        guard installed else { return }
        cancelMotion()
        LogiCenter.shared.registry.deviceProfilesChanged()
        if let id = acquired, let prepared = mapped[id] { bind(prepared, to: front) }
    }
    private func inputRoute(_ event: CGEvent) -> AtlasEventGate.Route {
        guard installed, !testing, Thread.isMainThread else { return .native }
        let isWheel = event.type == .scrollWheel
        let isPointer =
            isWheel || event.type == .otherMouseDown || event.type == .otherMouseUp || event.type == .leftMouseDown
            || event.type == .leftMouseUp || event.type == .rightMouseDown || event.type == .rightMouseUp
        if isPointer {
            guard let key = pointer.profileID(for: event) else { return .native }
            use(key)
        }
        guard let id = acquired, let current = mapped[id] else { return .native }
        var target = front
        let pid = pid_t(clamping: event.getIntegerValueField(.eventTargetUnixProcessID))
        if pid == ProcessInfo.processInfo.processIdentifier {
            guard isWheel else { return .native }
            target = .current
        } else if isWheel, pid > 0, pid != front?.processIdentifier {
            if lastTarget?.processIdentifier != pid || lastTarget?.isTerminated == true {
                lastTarget = NSRunningApplication(processIdentifier: pid)
            }
            target = lastTarget
        }
        return current.preset.inputRoute(current.lookup(target), target,
            listWheel: isWheel && pid > 0 && ScrollRegion.contains(event))
    }
    /// Direct firmware buttons have no CGEvent. Match them by the receiver
    /// which produced the notification, never by the selected model preview.
    func hardwareEvent(_ mouse: DetectedMouse, _ key: String, _ down: Bool) {
        guard installed, Thread.isMainThread, let code = Layout.lookup(key)?.inputCode else { return }
        if down {
            guard !testing, AtlasEventGate.permission.isAuthorized, AtlasEventGate.activeRecorder?.isRecording != true,
                let p = mapped[mouse.profileID], front != nil, p.preset.permits(p.lookup(front), front)
            else { return }
            use(mouse.profileID)
        }
        let source = InputDevice(
            vendorId: UInt16(clamping: mouse.vendorID), productId: UInt16(clamping: mouse.productID), name: mouse.name)
        let event = InputEvent(
            type: .mouse, code: code, modifiers: CGEventSource.flagsState(.combinedSessionState),
            phase: down ? .down : .up, source: .hidPP, device: source)
        _ = InputProcessor.shared.process(event)
    }
    /// A programmed key may also produce a keyboard shortcut. Suppress only
    /// a known duplicate from this receiver, with the same current hardware
    /// assignment, while its physical button stream and replacement are active.
    private func suppressOnboard(_ event: CGEvent) -> Bool {
        guard installed, let mouse = pointer.confirmedReceiver(event) else { return false }
        let key = HeldOutput(owner: mouse.id, code: event.keyCode)
        if event.type == .keyUp { return withheld.remove(key) != nil }
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return withheld.contains(key) }
        withheld.remove(key)
        guard !testing, AtlasEventGate.activeRecorder?.isRecording != true,
            let hardware, hardware.streaming(mouse.id), let caps = hardware.tables[mouse.id],
            let entry = caps.shortcutControl(scanCode: event.keyCode, flags: event.flags),
            let control = Layout.lookup(entry), let p = mapped[mouse.profileID], front != nil,
            p.preset.permits(p.lookup(front), front),
            p.preset.binding(control, scope: p.lookup(front)?.path, mouse: mouse)?.isEnabled == true
        else { return false }
        withheld.insert(key)
        return true
    }
    func start() -> Bool {
        guard !installed, AXIsProcessTrusted(), !PreferenceBridge.running, let selected, mapped[selected] != nil else {
            return false
        }
        if !loaded {
            LogiCenter.shared.installBridge(LogiIntegrationBridge.shared)
            ShortcutExecutor.shared.scrollActionPort = ScrollCore.shared
            ShortcutExecutor.shared.modifierFlagsProvider = InputProcessor.shared
            LogiUsageBootstrap.installOptionsObservers()
            loaded = true
        }
        pointer.setEnabled(true)
        front = NSWorkspace.shared.frontmostApplication
        use(selected, reset: true)
        AtlasEventGate.route = { [weak self] event in self?.inputRoute(event) ?? .native }
        AtlasEventGate.deviceForButton = { [weak self] event in
            guard let mouse = self?.pointer.device(for: event) else { return nil }
            return InputDevice(
                vendorId: UInt16(clamping: mouse.vendorID), productId: UInt16(clamping: mouse.productID),
                name: mouse.name)
        }
        AtlasEventGate.suppressOnboard = { [weak self] event in self?.suppressOnboard(event) ?? false }
        AtlasEventGate.acceptsHardware = { [weak self] event in
            guard let self, self.installed, !self.testing, Thread.isMainThread else { return false }
            if let origin = event.device {
                if let id = self.mouseIDs["\(origin.vendorId):\(origin.productId)"], !id.isEmpty {
                    self.use(id)
                } else {
                    return false
                }
            }
            guard let id = self.acquired, let current = self.mapped[id] else { return false }
            return current.preset.permits(current.lookup(self.front), self.front)
        }
        LogiCenter.shared.registry.deviceCodes = { [weak self] origin in
            guard let self, self.installed, !self.testing,
                let key = self.mouseIDs["\(origin.vendorId):\(origin.productId)"],
                let profile = self.mapped[key]?.preset
            else { return [] }
            return profile.hardwareCodes(for: origin, app: self.front)
        }
        LogiUsageBootstrap.refreshAll()
        installed = true
        let keyboard: Bool
        if #available(macOS 27.3, *) {
            keyboard = ButtonProbe.inputMonitoringGranted
        } else {
            keyboard = true
        }
        ScrollCore.shared.enable(keyboard: keyboard)
        ButtonCore.shared.enable(keyboard: keyboard)
        guard AtlasEventGate.isRunning else {
            stop()
            return false
        }
        LogiCenter.shared.start()
        return true
    }
    func displayChanged() {
        guard installed else { return }
        ScrollPoster.shared.invalidateDisplayLayout()
        _ = ScrollPoster.shared.recreateDisplayLink()
    }
    func cancelMotion() {
        guard installed else { return }
        ScrollCore.shared.cancelPendingMotion()
    }
    func stop() {
        pointer.setEnabled(false)
        guard installed else { return }
        installed = false
        AtlasEventGate.stopAuxiliaryCapture()
        ScrollCore.shared.disable()
        ButtonCore.shared.disable()
        InputProcessor.shared.clearActiveBindings()
        LogiCenter.shared.stop()
        LogiCenter.shared.registry.deviceCodes = nil
        AtlasEventGate.suppressOnboard = nil
        withheld.removeAll()
        AtlasEventGate.baseButtons = nil
        AtlasEventGate.deviceForButton = nil
        AtlasEventGate.route = nil
        AtlasEventGate.acceptsHardware = nil
        acquired = nil
    }
}
