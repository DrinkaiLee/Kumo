import AppKit
import AtlasCore
import AtlasHardware
import ServiceManagement
import SwiftUI

/// Each visible mouse has its own profile. Only the event engine can select
/// another profile for routing; that never changes what the user is editing.
final class InputController: NSObject, ObservableObject {
    static let featureName = "鼠标优化"
    let keyboard = KeyboardMode()
    let keyboardBindings = KeyboardBindings()
    private let engine = InputEngine()
    private let hub = LightspeedHub()
    private var connected = [DetectedMouse]()
    var hardware: HardwareCapabilities? { device.flatMap { hub.tables[$0.id] } }
    var hasPhysicalStream: Bool { device.map { hub.streaming($0.id) } ?? false }
    var driverNotice: String? { device.flatMap { hub.notice($0) } }
    func seedHardware(_ table: HardwareCapabilities) { hub.seed(table) }
    func reloadHardware() { if runningSession { hub.discover(connected, force: true) } }
    func testHardware(_ target: DetectedMouse?, receive: ((String, Bool) -> Void)? = nil) {
        guard runningSession else { return }
        hub.test(target, receive: receive)
    }
    private func syncSubscriptions() {
        guard runningSession, active else {
            hub.configure([:])
            return
        }
        var desired = [String: Set<String>]()
        for mouse in connected where mouse.isG502X || mouse.isG304 {
            let p = shelf.get(mouse)
            guard p.enabled else { continue }
            let controls = Layout.controls(for: mouse)
            let mappings = ([p.bindings] + p.rules.compactMap { $0.buttons?.binding }).flatMap { $0 }
            let wanted = controls.filter { key in
                guard let code = key.inputCode, (102...109).contains(code) else { return false }
                return mappings.contains { $0.isEnabled && DevicePreset.matches($0, code, mouse: mouse) }
            }
            if !wanted.isEmpty { desired[mouse.id] = Set(wanted.map(\.id)) }
        }
        hub.configure(desired)
    }
    private lazy var shelf = ProfileShelf()
    // Editable previews use an independent defaults domain, never the
    // driver's profile store, imported preferences or receiver subscriptions.
    private var previewProfiles: ProfileShelf?
    var editingPreview: Bool { previewProfiles != nil }
    func preparePreview(defaults: UserDefaults) {
        precondition(!runningSession && device == nil)
        previewProfiles = ProfileShelf(defaults: defaults, inherited: nil)
        keyboardBindings.load(defaults, preview: true)
    }
    private let prefs = UserDefaults.standard
    private let wanted = "MouseAtlas.enhanced.v2"
    private let hideKey = "MouseAtlas.hideItem"
    private let observer = SessionObserver()
    private let statusMenu = StatusMenu()
    private var mainWindowClosed = false
    @Published private(set) var requested = true
    @Published private(set) var startupFailed = false
    private var recovery = DriverRecovery()
    private var deadline: Date?
    private var oldApp: URL?
    @Published var editor: KeySelection?
    private(set) var runningSession = false
    private var sleeping = false
    var showSettings: (() -> Void)?
    var showWindow: (() -> Void)?
    @Published private(set) var device: DetectedMouse?
    @Published private(set) var preset = DevicePreset()
    @Published private(set) var inputMonitoring = ButtonProbe.inputMonitoringGranted
    @Published private(set) var authorized = AXIsProcessTrusted()
    @Published private(set) var otherActive = PreferenceBridge.running
    @Published private(set) var active = false
    @Published private(set) var switching = false
    @Published private(set) var message = ""
    @Published private(set) var login = LoginPolicy()
    @Published private(set) var hiddenIcon = false
    @Published private(set) var scope: String?
    var selectedRule: Application? { preset.rule(scope) }
    var bypass: Bool { scope.map { preset.bypass.contains($0) } ?? false }
    var scroll: OPTIONS_SCROLL_DEFAULT { preset.effective(scope) }
    var bindings: [ButtonBinding] { preset.actions(scope) }
    var scopeTitle: String { selectedRule.map { Self.title($0) } ?? "所有应用" }
    var monitoringFallback: Bool { engine.hasHIDFallback }
    var testing: Bool {
        get { engine.testing }
        set {
            guard engine.testing != newValue else { return }
            objectWillChange.send()
            engine.testing = newValue
            if newValue { engine.cancelMotion() }
            menuBar()
        }
    }
    func select(_ mouse: DetectedMouse?, available: [DetectedMouse]) {
        if device?.id != mouse?.id || device?.profileID != mouse?.profileID {
            closeEditor()
            scope = nil
            device = mouse
            // Screenshot fixtures use real model IDs. Never render the owner's
            // stored bindings or app rules into a non-interactive preview.
            preset = mouse.map {
                if runningSession { return shelf.get($0) }
                return previewProfiles?.get($0) ?? DevicePreset.fresh(for: $0)
            } ?? DevicePreset()
        }
        guard runningSession else { return }
        connected = available
        hub.discover(available)
        engine.update(available, selected: mouse, shelf: shelf)
        syncSubscriptions()
        if shelf.failure { message = "有一份配置未能读取，已保留原始备份。" }
        refresh()
    }
    func chooseScope(_ path: String?) {
        closeEditor()
        scope = preset.rule(path)?.path
    }
    func change(_ body: (DevicePreset) -> Void) {
        guard let device else { return }
        objectWillChange.send()
        body(preset)
        guard runningSession else {
            previewProfiles?.save(preset, device: device)
            return
        }
        shelf.save(preset, device: device)
        engine.changed(device, profile: preset)
        syncSubscriptions()
        menuBar()
    }
    func removeApp() {
        guard let key = scope else { return }
        chooseScope(nil)
        change {
            $0.rules.removeAll { $0.path == key }
            $0.bypass.remove(key)
        }
    }
    func reset(fromExisting: Bool) {
        guard let device, !fromExisting || runningSession else { return }
        let external = fromExisting ? PreferenceBridge.values() : nil
        if fromExisting && external == nil {
            message = "未找到兼容的配置。"
            return
        }
        let alert = NSAlert()
        alert.messageText = fromExisting ? "重新导入 \(device.name) 的配置？" : "重置 \(device.name) 的配置？"
        alert.informativeText = editingPreview
            ? "只会重置这款鼠标在编辑预览中的滚动、按键和应用规则。正式版配置保持不变。"
            : "会替换这款鼠标的滚动、按键和应用规则。其他设备的配置保持不变。"
        alert.addButton(withTitle: fromExisting ? "导入" : "重置")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn, self.device?.id == device.id else { return }
        chooseScope(nil)
        preset = DevicePreset.imported(device, external: external, legacy: nil)
        change { _ in }
    }
    func closeEditor() {
        if editor != nil {
            AtlasEventGate.activeRecorder?.stopRecording()
            editor = nil
        }
    }
    func begin() {
        guard !runningSession, !editingPreview else { return }
        runningSession = true
        keyboard.start(preview: false, defaults: prefs)
        keyboardBindings.load(prefs, preview: false)
        engine.hardware = hub
        hub.onChange = { [weak self] in self?.objectWillChange.send() }
        hub.onButton = { [weak self] mouse, key, down in self?.engine.hardwareEvent(mouse, key, down) }
        refreshLogin()
        hiddenIcon = prefs.bool(forKey: hideKey)
        requested = DriverPolicy(preference: prefs.object(forKey: wanted) as? Bool).requested
        statusMenu.onShow = { [weak self] in self?.showWindow?() }
        statusMenu.onSettings = { [weak self] in self?.showSettings?() }
        statusMenu.onToggle = { [weak self] in self?.performAction() }
        statusMenu.onMonitor = { [weak self] in
            NSApp.activateForWindowRequest()
            self?.showMonitor()
        }
        observer.start { [weak self] signal in self?.handle(signal) }
        refresh()
    }

    private func handle(_ signal: SessionObserver.Signal) {
        guard runningSession else { return }
        switch signal {
        case .tick: keyboard.update()
        case .focus:
            engine.focusChanged()
            if NSApp.isActive { refreshLogin() }
        case .display:
            engine.displayChanged()
            return
        case .sleep:
            sleeping = true
            keyboard.suspend()
            hub.test(nil)
        case .wake:
            refreshLogin()
            keyboard.resume()
            sleeping = false
            startupFailed = false
            reloadHardware()
        }
        refresh()
    }
    func end() {
        keyboardBindings.reconcile(available: false)
        keyboard.stop()
        guard runningSession else { return }
        runningSession = false
        observer.stop()
        closeEditor()
        hub.finish()
        deactivate()
        statusMenu.remove()
    }

    private var policy: DriverPolicy {
        var value = DriverPolicy(preference: requested)
        value.awake = !sleeping
        value.connected = device != nil
        value.trusted = authorized
        value.conflict = otherActive
        value.failed = startupFailed
        return value
    }

    /// One decision path for launch, permission changes, hotplug and resume.
    private func refresh() {
        guard runningSession else { return }
        defer { menuBar() }
        let trust = AXIsProcessTrusted()
        let conflict = PreferenceBridge.running
        let direct = ButtonProbe.inputMonitoringGranted
        if direct != inputMonitoring {
            inputMonitoring = direct
            keyboard.update(retry: true)
            // Rebuild both the device stream and the event masks on an
            // actual permission transition, never on a normal status poll.
            if active { deactivate() }
        }
        if trust || authorized {
            AtlasEventGate.permission.update(
                trust ? .available : .unavailable, at: ProcessInfo.processInfo.systemUptime)
        }
        if authorized != trust {
            keyboard.update(retry: true)
            if !trust { AtlasEventGate.revoke() }
            authorized = trust
            startupFailed = false
            message = ""
        }
        keyboardBindings.reconcile(available: trust && direct && !sleeping)
        if otherActive != conflict {
            otherActive = conflict
            startupFailed = false
            message = ""
        }

        if let until = deadline {
            if !policy.connected || !trust || sleeping {
                cancelSwitch("请检查鼠标和授权后重试。")
            } else if Date() > until && conflict {
                cancelSwitch("旧工具未退出，请先退出再启用。")
            }
        }
        let now = ProcessInfo.processInfo.systemUptime
        switch recovery.next(policy, active: active, healthy: engine.ready, at: now) {
        case .none: break
        case .stop:
            if active { deactivate() }
            startupFailed = false
        case .start:
            if startupFailed { startupFailed = false }
            activate()
        case .repair:
            // A disabled but valid port can resume without dropping the other
            // taps, device bindings or receiver subscriptions.
            if engine.repair() { return }
            NSLog("Kumo: mouse event listener unavailable, scheduling rebuild")
            fallthrough
        case .coolDown:
            deactivate()
            deferRestart()
        }
    }

    private func deferRestart() {
        recovery.failed(at: ProcessInfo.processInfo.systemUptime)
        startupFailed = true
    }
    var statusText: String {
        if !runningSession { return "预览" }
        if switching { return "正在切换" }
        if active { return testing ? "测试中" : (preset.enabled ? "运行中" : "此鼠标已暂停") }
        switch policy.state {
        case .paused: return "已暂停"
        case .sleeping: return "待唤醒"
        case .waitingForDevice: return "等待连接"
        case .permissionRequired: return "待授权"
        case .conflict: return "存在冲突"
        case .failed: return "等待重试"
        case .ready: return "正在启动"
        }
    }
    var hint: String {
        if editingPreview { return "更改仅保存在预览中，不会控制实际鼠标。" }
        if !message.isEmpty { return message }
        if switching { return "等待旧工具退出…" }
        if active { return preset.enabled ? "更改会即时生效。关闭窗口后仍在后台运行。" : "已为此鼠标保留系统原有行为。" }
        switch policy.state {
        case .failed: return "鼠标事件监听暂不可用，将自动重试。"
        case .permissionRequired: return "在「\(PermissionHelper.Permission.accessibility.name)」中授权后将自动启用\(Self.featureName)。"
        case .conflict: return "另一款滚动工具正在运行，切换时将退出它。"
        case .waitingForDevice: return "连接鼠标后自动启用。"
        case .paused: return "已暂停\(Self.featureName)，仍可测试和编辑按键。"
        default: return "关闭窗口后仍可通过菜单栏打开。"
        }
    }
    var actionName: String {
        if switching { return "正在切换…" }
        if active { return "暂停\(Self.featureName)" }
        if !requested { return "启用\(Self.featureName)" }
        if device == nil { return "等待连接鼠标" }
        if !authorized { return "打开授权引导…" }
        if startupFailed { return "重试" }
        return otherActive ? "退出旧工具并启用" : "启用\(Self.featureName)"
    }
    func setRequested(_ next: Bool) {
        guard runningSession, !switching else { return }
        requested = next
        prefs.set(next, forKey: wanted)
        recovery = DriverRecovery()
        startupFailed = false
        message = ""
        refresh()
    }
    func openAccessibility() {
        guard runningSession, !authorized else { return }
        PermissionHelper.shared.show(.accessibility)
    }
    func performAction() {
        guard runningSession, !switching else { return }
        if active || !requested {
            setRequested(!active)
            return
        }
        let before = policy
        refresh()
        guard before == policy, !active else { return }
        defer { menuBar() }
        message = ""
        guard device != nil else { return }
        guard authorized else {
            openAccessibility()
            return
        }
        guard otherActive else {
            recovery = DriverRecovery()
            startupFailed = false
            refresh()
            return
        }
        guard let tool = PreferenceBridge.runningTool, let url = tool.bundleURL,
            url.deletingLastPathComponent().standardizedFileURL.path == "/Applications",
            let id = tool.bundleIdentifier, Bundle(url: url)?.bundleIdentifier == id
        else {
            message = "请先手动退出其他滚动工具。"
            return
        }
        oldApp = url
        switching = true
        deadline = Date().addingTimeInterval(6)
        if !tool.terminate() {
            oldApp = nil
            cancelSwitch("请先手动退出其他滚动工具。")
        }
    }
    private func cancelSwitch(_ reason: String) {
        switching = false
        deadline = nil
        oldApp = nil
        message = reason
    }
    private func activate() {
        guard !active, policy.canStart else { return }
        let prior = oldApp
        deadline = nil
        switching = false
        oldApp = nil
        guard engine.start() else {
            deferRestart()
            if let prior, !PreferenceBridge.running {
                let c = NSWorkspace.OpenConfiguration()
                c.activates = false
                NSWorkspace.shared.openApplication(at: prior, configuration: c)
            }
            return
        }
        active = true
        syncSubscriptions()
        if let prior, LoginServiceKit.isExistLoginItems(at: prior.path) {
            let confirm = NSAlert()
            confirm.messageText = "让 Kumo 在登录时接替旧工具？"
            confirm.informativeText = "旧工具设为登录时打开。替换登录项能避免下次登录时两个程序同时处理鼠标。"
            confirm.addButton(withTitle: "替换登录项")
            confirm.addButton(withTitle: "保持现状")
            if confirm.runModal() == .alertFirstButtonReturn {
                setLogin(true)
                if login.enabled && !LoginServiceKit.removeLoginItems(at: prior.path) { message = "请在系统登录项里关闭旧工具。" }
            }
        }
    }
    // Never replace the installed login item with a temporary test build.
    private var loginState: LoginPolicy.State {
        let installed = URL(fileURLWithPath: "/Applications/Kumo.app", isDirectory: true)
        if Bundle.main.bundleURL.resolvingSymlinksInPath().path != installed.resolvingSymlinksInPath().path,
            let id = Bundle.main.bundleIdentifier, Bundle(url: installed)?.bundleIdentifier == id
        {
            return .otherCopy
        }
        switch SMAppService.mainApp.status {
        case .enabled: return .enabled
        case .notRegistered: return .off
        case .requiresApproval: return .approval
        case .notFound: return .missing
        @unknown default: return .unavailable
        }
    }

    func refreshLogin() {
        guard runningSession else { return }
        let state = loginState
        if state != login.state { login = LoginPolicy(state) }
    }

    func openLoginSettings() {
        guard runningSession else { return }
        SMAppService.openSystemSettingsLoginItems()
    }

    func setLogin(_ enable: Bool) {
        guard runningSession else { return }
        refreshLogin()
        do {
            switch login.action(enable: enable) {
            case .none: return
            case .openSettings: openLoginSettings(); return
            case .register: try SMAppService.mainApp.register()
            case .unregister: try SMAppService.mainApp.unregister()
            }
        } catch {
            // A duplicate registration may already be enabled. Only the
            // system readback below can confirm that it is safe to migrate.
            NSLog("Kumo login item: %@", error.localizedDescription)
        }
        login = LoginPolicy(loginState, requested: enable)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.refreshLogin() }
    }

    func hideItem(_ hidden: Bool) {
        guard runningSession else { return }
        hiddenIcon = hidden
        prefs.set(hidden, forKey: hideKey)
        menuBar()
    }
    func setMainWindowClosed(_ closed: Bool) {
        guard mainWindowClosed != closed else { return }
        mainWindowClosed = closed
        menuBar()
    }
    func showMonitor() {
        guard runningSession, active else { return }
        let controller = MonitorWindowController.shared
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }
    private var battery: BatteryReading?
    func updateBattery(_ reading: BatteryReading?) {
        battery = reading
        menuBar()
    }
    private func menuBar() {
        guard runningSession else { return }
        let detail = (device?.name ?? "未连接鼠标") + (battery.map { " · 上次电量 " + $0.descriptionText } ?? "")
        statusMenu.requiresAuthorization = requested && !authorized && device != nil
        statusMenu.update(
            visible: mainWindowClosed || !hiddenIcon, enabled: active, title: Self.featureName + " · " + statusText,
            detail: detail, actionTitle: actionName,
            actionEnabled: !switching && (device != nil || !requested))
    }
    private func deactivate() {
        hub.configure([:])
        if active {
            engine.stop()
            active = false
        }
        deadline = nil
        switching = false
        oldApp = nil
    }
}
