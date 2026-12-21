import AtlasCore
import AtlasHardware
import Combine
import Foundation
import simd

func runChecks() {
    checkDriverPolicy()
    checkCatalog()
    checkReceiverStatus()
    checkDeviceWorkspaces()
    checkAppleKeyboards()
    checkWorkspaceRouting()
    checkAppTheme()
    WheelMotion.selfCheck()
    PreferenceBridge.selfCheck()
    PointerIdentity.selfCheck()
    checkInputSettings()
    checkLocalScrolling()
    checkLayoutActions()
    checkLayoutFeedbackAndEditor()
    LightspeedHub.selfCheck()
    LightspeedSession.selfCheck()
    AtlasPointerChecks.run()
    checkAtlasBindings()
    ButtonProbe.selfCheck()
    let library = MouseLibrary()
    let shell = try! library.file("g502").shell
    let size = CGSize(width: 860, height: 547)
    let initial = Projection(shell, size, Orbit(), labels: true)
    for dy in [-14.0, 14.0] {
        var view = Orbit()
        view.drag(dx: 0, dy: dy, panning: false, in: size)
        // A point on the near side actually follows the drag after projection.
        let result = Projection(shell, size, view, labels: true)
        let travel = result.targets["G5"]!.y - initial.targets["G5"]!.y
        precondition(dy * travel > 0 && view.yaw == Orbit().yaw, "Vertical grab direction")
        view.choose(.iso)
        view.drag(dx: 10, dy: dy, panning: true, in: size)
        precondition(view.pan == CGPoint(x: 10, y: dy) && view.elevation == Orbit().elevation)
        view.choose(.iso)
        view.drag(dx: 10, dy: 0, panning: false, in: size)
        precondition(view.yaw > Orbit().yaw && view.elevation == Orbit().elevation)
    }
    print("PASS drag direction, projected G5 motion and Shift panning")
    let ids = Set(Layout.all.map { $0.target })
    precondition(Set(shell.targets.keys) == ids)
    precondition(Layout.all.count == 15 && Layout.all.filter { !["mode", "power"].contains($0.id) }.count == 13)
    precondition(shell.points.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
    let ordinary = MouseLibrary.fallback
    precondition(Set(ordinary.targets.keys) == ["G1", "G2", "G3"])
    var poses = 0
    let small = try! library.file("g304").shell
    checkWireCache(small)
    precondition(Set(small.targets.keys) == ["G1", "G2", "G3", "G4", "G5", "G6", "power"])
    for (shell, count, expected) in [(shell, 9, Point3(79.2, 131.4, 41.1)), (small, 6, Point3(62.15, 116.6, 38.2))] {
        var lo = Point3(repeating: Double.infinity)
        var hi = -lo
        for p in shell.points {
            lo = simd_min(lo, p)
            hi = simd_max(hi, p)
        }
        precondition(simd_length(hi - lo - expected) < 0.08)
        for size in [CGSize(width: 650, height: 402), CGSize(width: 860, height: 547)] {
            for pose in Pose.allCases {
                var view = Orbit()
                view.choose(pose)
                let frame = Frame(shell, size: size, view: view, labels: true, mesh: true, showHidden: true)
                let tags = WireDrawing(frame: frame, keys: [], labels: true).tags()
                precondition(frame.visible.count > 100 && !frame.hidden.isEmpty)
                for (i, t) in tags.enumerated() {
                    precondition(!tags.dropFirst(i + 1).contains { $0.rect.intersects(t.rect) })
                    precondition(CGRect(origin: .zero, size: size).contains(t.rect))
                }
                if pose == .iso { precondition(tags.count == count) }
                for t in tags {
                    precondition(frame.key(at: t.point) == t.key, "Pick mismatch: " + t.key)
                }
                poses += 1
            }
        }
    }
    for name in ["G304", "G305"] {
        let model = DeviceDiscovery.identify(
            id: "test", vendorID: 0x046d, productID: 0xC53F, product: "USB Receiver",
            transport: "USB", buttons: 16, pairedName: name + " LIGHTSPEED Wireless Gaming Mouse")
        precondition(model.isG304 && model.profile == .g304 && !model.isG502X && model.nameSource == "HID++")
    }
    let shared = DeviceDiscovery.identify(
        id: "test", vendorID: 0x046d, productID: 0xC53F, product: "USB Receiver",
        transport: "USB", buttons: 16, pairedName: nil)
    precondition(shared.profile == .generic)
    let generic = DeviceDiscovery.identify(
        id: "receiver", vendorID: 0x46d, productID: 0xc547, product: "USB Receiver", transport: "USB", buttons: 16,
        pairedName: nil)
    precondition(!generic.isG502X)
    let wired = DeviceDiscovery.identify(
        id: "wired", vendorID: 0x46d, productID: 0xc098, product: "USB", transport: "USB", buttons: 16, pairedName: nil)
    precondition(wired.isG502X)
    print("PASS", poses, "views, hidden edges, annotation separation, button picking, layout and device matching")
}

private func checkReceiverStatus() {
    func mouse(_ id: String, _ pid: Int, _ name: String) -> DetectedMouse {
        DeviceDiscovery.identify(id: id, vendorID: 0x046D, productID: pid, product: "USB Receiver",
                                  transport: "USB", buttons: 16, pairedName: name)
    }
    let state = AtlasState()
    let large = mouse("fixture-A", 0xC547, "G502 X LIGHTSPEED")
    let small = mouse("fixture-B", 0xC53F, "G304 Lightspeed Wireless Gaming Mouse")
    state.apply([large, small])
    let updates = PanelUpdates(state, tab: .scroll)
    var changes = 0
    let subscriber = updates.objectWillChange.sink { changes += 1 }
    let before = state.modelRevision
    state.hover = "G1"
    state.hover = "G1"
    state.input.objectWillChange.send()
    precondition(changes == 0)
    state.tab = .scroll
    precondition(state.hover == nil && changes == 1 && state.modelRevision == before)
    state.tab = .scroll
    precondition(changes == 1)
    state.input.objectWillChange.send()
    precondition(changes == 2)
    state.tab = .layout
    subscriber.cancel()
    print("PASS inactive panel update coalescing, tab selection and unchanged viewport")
    state.orbit.rotate(27, -12)
    state.zoom(1.5)
    state.orbit.pan = CGPoint(x: 8, y: -16)
    let original = state.orbit
    for pose in Pose.allCases {
        state.scrubPose = pose
        precondition(state.displayOrbit.pose == pose && state.orbit == original)
    }
    state.scrubPose = nil
    precondition(state.displayOrbit == original)
    state.scrubPose = .top
    state.setView(.left)
    precondition(state.scrubPose == nil && state.displayOrbit.pose == .left && state.orbit.zoom == 1)
    state.scrubPose = .right
    state.switchDevice(small)
    precondition(state.scrubPose == nil && state.displayOrbit == Orbit())
    state.switchDevice(large)
    print("PASS pose scrubbing, restored orbit on cancel, commit and device change")
    precondition(!state.testing && state.supportsReceiverStatus)
    precondition(state.input.preset.rules.isEmpty && !state.hasAliases)
    state.input.preset.rules.append(Application(path: "/Applications/PreviewFixture.app"))
    state.switchDevice(small)
    precondition(state.input.preset.rules.isEmpty)
    state.switchDevice(large)
    precondition(state.input.preset.rules.isEmpty && state.input.scope == nil)
    print("PASS preview isolation from saved device rules and test labels")
    state.sample(1600, nil)
    state.sample(nil, 2)
    precondition(state.lastResolution == 1600 && state.lastProfile == 2 && state.feedback == nil)
    state.testing = true
    state.sample(1200, 2)
    precondition(state.feedback != nil)
    state.stopTesting()
    precondition(state.lastResolution == 1200 && state.feedback == nil && !state.testing)
    state.showModel("g304")
    precondition(!state.supportsReceiverStatus && !state.details.contains("DPI"))
    state.showModel(nil)
    precondition(state.lastResolution == 1200 && state.supportsReceiverStatus)
    state.switchDevice(small)
    precondition(state.lastResolution == nil && state.lastProfile == nil)
    state.sample(800, 1)
    state.setForeground(true)
    state.setForeground(false)
    state.setWindowVisible(false)
    precondition(state.lastResolution == 800 && state.lastProfile == 1)
    state.apply([])
    precondition(!state.supportsReceiverStatus && state.lastResolution == nil && state.lastProfile == nil)
    print("PASS live DPI, partial samples, testing, preview, background and device isolation")
}

private func checkAppTheme() {
    let suite = "Kumo.theme-check." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    precondition(AppTheme.saved(in: defaults) == .system && AppTheme.system.appearance == nil)
    precondition(AppTheme.light.appearance?.name == .aqua && AppTheme.dark.appearance?.name == .darkAqua)
    for theme in AppTheme.allCases {
        defaults.set(theme.rawValue, forKey: AppTheme.key)
        precondition(AppTheme.saved(in: defaults) == theme)
    }
    defaults.set("unknown", forKey: AppTheme.key)
    precondition(AppTheme.saved(in: defaults) == .system)
    print("PASS application theme default, appearance overrides, persistence and fallback")
}

private func checkWireCache(_ shell: Shell) {
    let size = CGSize(width: 480, height: 320)
    let style = WireStyle(size: size, scale: 2, dark: true, contrast: false, labels: true, grid: true, hidden: true)
    let frame = style.project(shell, view: Orbit())
    let cache = WireCache()
    let plate = WirePlate(style: style, frame: frame)!
    precondition(plate.image.width == 960 && plate.image.height == 640)
    cache.insert(plate, id: "g304")
    precondition(cache.plate("g304", style: style) === plate && cache.plate("g502", style: style) == nil)
    for variant in [
        WireStyle(size: size, scale: 1, dark: true, contrast: false, labels: true, grid: true, hidden: true),
        WireStyle(size: size, scale: 2, dark: false, contrast: false, labels: true, grid: true, hidden: true),
        WireStyle(size: size, scale: 2, dark: true, contrast: false, labels: true, grid: false, hidden: true),
        WireStyle(size: size, scale: 2, dark: true, contrast: false, labels: false, grid: true, hidden: true)
    ] {
        precondition(cache.plate("g304", style: variant) == nil)
    }
    print("PASS wire plate scale, model, appearance, grid and label isolation")
    let light = WireStyle(size: size, scale: 2, dark: false, contrast: false, labels: true, grid: true, hidden: true)
    precondition(style.sharesGeometry(with: light))
    cache.prepareAlternate("g304", style: style)
    let deadline = Date().addingTimeInterval(2)
    while cache.plate("g304", style: light) == nil && Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.005))
    }
    precondition(cache.plate("g304", style: light)?.image.width == plate.image.width)
    precondition(cache.plate("g304", style: style) === plate && cache.plate("g502", style: light) == nil)
    cache.insert(plate, id: "g304")
    precondition(cache.plate("g304", style: light) == nil)
    print("PASS alternate mouse palette shares geometry and retains the active model")
    let base = WindowGlass(WindowGlass.standard)
    precondition(WindowGlass.standard == 0.10)
    let clear = WindowGlass(1)
    precondition(clear.backdropOpacity >= 0.65 && clear.backdropOpacity < 0.75 && clear.panelStrength < 0.65)
    precondition(clear.canvasOpacity > 0.44 && clear.canvasOpacity < 0.48)
    precondition(WindowGlass(.nan).canvasOpacity == base.canvasOpacity)
    precondition(WindowGlass(-1).canvasOpacity == WindowGlass(0).canvasOpacity)
    precondition(WindowGlass(2).backdropOpacity == clear.backdropOpacity)
    var last = WindowGlass(0)
    precondition(last.backdropOpacity == 1)
    for i in 1...20 {
        let next = WindowGlass(Double(i) / 20)
        let previousClear = (1 - last.canvasOpacity) * (1 - last.backdropOpacity)
        let nextClear = (1 - next.canvasOpacity) * (1 - next.backdropOpacity)
        precondition(abs(nextClear - previousClear - 0.17 / 20) < 0.0001)
        precondition(next.canvasOpacity < last.canvasOpacity && next.backdropOpacity < last.backdropOpacity)
        precondition(next.panelStrength < last.panelStrength)
        last = next
    }
    print("PASS glass slider bounds, default setting and even transmission across all 20 steps")
}
