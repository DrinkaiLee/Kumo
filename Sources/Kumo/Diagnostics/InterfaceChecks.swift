import AppKit
import SwiftUI

func checkWorkspaceRouting() {
    let state = AtlasState()
    let nav = state.workspaceNavigation
    state.apply(LaunchOptions.sampleDevices())
    let updates = PanelUpdates(state, tab: .layout)
    var refreshes = 0
    let observation = updates.objectWillChange.sink { refreshes += 1 }
    for _ in 0..<120 { state.orbit.rotate(1, 0) }
    precondition(refreshes == 0)
    state.hover = "G4"
    precondition(refreshes == 1)
    observation.cancel()
    print("PASS 120 mouse orbit changes without rebuilding the sidebar, hover still updates")
    state.tab = .scroll
    state.setView(.right)
    let camera = state.orbit
    state.toggleSidebar()
    precondition(!nav.sidebarVisible && state.tab == .scroll)
    state.locateFromCanvas("G4")
    precondition(nav.sidebarVisible && state.tab == .layout && state.locatedKey == "G4" && state.orbit == camera)
    state.testing = true
    state.toggleSidebar()
    precondition(!state.testing && state.locatedKey == nil)
    state.selectWorkspace(.keyboard)
    precondition(nav.sidebarVisible)
    state.keyboardView.show(.pcb)
    state.keyboardView.choose(.bottom)
    let board = state.keyboardView.camera
    for section in SettingsSection.allCases {
        state.openSettings(section)
        state.locateFromCanvas("G1")
        precondition(nav.section == section && nav.screen == .settings && state.locatedKey == nil)
    }
    state.closeSettings()
    precondition(state.workspace == .keyboard && state.keyboardView.camera == board)
    state.selectWorkspace(.mouse)
    precondition(!nav.sidebarVisible && state.orbit == camera)
    state.openSettings(.library)
    state.showModel("g502")
    precondition(nav.screen == .device(.mouse) && nav.sidebarVisible && state.preview == "g502")
    print("PASS independent sidebars, canvas navigation, settings return and library routing")

    precondition(Set(KeyboardIndex.standard.keys.map(\.id)) == Set(KeyboardLayout.standard.keys.map(\.id)))
    precondition(KeyboardIndex.standard.keys.count == 104)
    precondition(KeyboardIndex.standard.matches("  a ").map(\.id) == ["A"])
    precondition(KeyboardIndex.standard.matches("空格").map(\.id) == ["Space"])
    precondition(Set(KeyboardIndex.standard.matches("enter").map(\.id)) == ["Enter", "PadEnter"])
    precondition(KeyboardIndex.standard.matches("option").count == 2 && KeyboardIndex.standard.matches("command").count == 2)
    precondition(KeyboardIndex.standard.matches("no-such-key").isEmpty)
    print("PASS keyboard sidebar coverage and key search across main and numeric blocks")
}

/// Exercise the native cached panes as well as SwiftUI. No global event taps,
/// hardware discovery, frontmost window or personal profile store are needed.
func checkHostedInterface() {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let s = AtlasState()
    s.apply(LaunchOptions.sampleDevices())
    s.keyboardView.prepare(synchronously: true)
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 990, height: 674),
        styleMask: [.borderless], backing: .buffered, defer: false)
    let host = NSHostingView(rootView: AtlasWindow(s: s))
    host.sizingOptions = []
    window.contentView = host

    func tree(_ view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap(tree)
    }
    func layout() -> [NSView] {
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.07))
        host.layoutSubtreeIfNeeded()
        return tree(host).filter { $0.inActiveWorkspace }
    }
    func viewport<T: NSView>(_ type: T.Type) -> T {
        let views = layout().compactMap { $0 as? T }
        precondition(views.count == 1, "Expected one active \(type), got \(views.count)")
        let view = views[0]
        precondition(view.bounds.width > 585 && view.bounds.height > 325)
        return view
    }

    let mouse = viewport(ModelViewport.self)
    let initial = mouse.bounds.width
    s.tab = .scroll
    precondition(viewport(ModelViewport.self) === mouse)
    s.toggleSidebar()
    precondition(viewport(ModelViewport.self).bounds.width > initial + 300)
    s.selectWorkspace(.keyboard)
    let keyboard = viewport(KeyboardViewport.self)
    let height = keyboard.bounds.height
    // Measure the settled gutter, after the sidebar's entry offset reaches zero.
    RunLoop.main.run(until: Date().addingTimeInterval(0.35))
    let list = layout().compactMap { $0 as? ScrollRegion.Marker }.first!
    let sidebar = WorkspaceMetrics.sidebarWidth(device: .keyboard, width: host.bounds.width)
    precondition(abs(list.convert(list.bounds, to: host).maxX - (sidebar - 12)) < 1)
    for layer in KeyboardLayer.allCases {
        s.keyboardView.show(layer)
        precondition(viewport(KeyboardViewport.self) === keyboard && keyboard.bounds.height == height)
    }
    s.openSettings()
    precondition(!layout().contains { $0 is KeyboardViewport || $0 is ModelViewport })
    window.appearance = AppTheme.light.appearance
    _ = layout()
    window.appearance = AppTheme.dark.appearance
    s.closeSettings()
    precondition(viewport(KeyboardViewport.self) === keyboard)
    precondition(keyboard.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
    precondition(list.inActiveWorkspace)
    window.appearance = AppTheme.light.appearance
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    precondition(mouse.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua)
    precondition(keyboard.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua)
    print("PASS keyboard scroll margin and latest appearance on immediate and delayed workspace return")
    window.setContentSize(NSSize(width: 1224, height: 786))
    s.selectWorkspace(.mouse)
    s.toggleSidebar()
    precondition(viewport(ModelViewport.self) === mouse && s.tab == .scroll)
    s.tab = .layout
    precondition(viewport(ModelViewport.self) === mouse)
    print("PASS hosted window, existing viewports, tab reuse, layer alignment, sidebar resize and settings return")

    // Exercise the real Core Animation transaction outside the visible desktop.
    window.setFrameOrigin(NSPoint(x: -30000, y: -30000))
    window.orderBack(nil)
    defer { window.orderOut(nil) }
    let stage = tree(host).compactMap { $0 as? ModelStage }.first!
    let models = LaunchOptions.sampleDevices()
    s.switchDevice(models[1])
    _ = layout()
    if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        precondition(stage.switching)
    }
    s.switchDevice(models[0])
    _ = layout()
    RunLoop.main.run(until: Date().addingTimeInterval(0.85))
    precondition(!stage.switching && s.device == models[0] && viewport(ModelViewport.self) === mouse)
    s.showModel("g502")
    _ = layout()
    window.setContentSize(NSSize(width: 1120, height: 720))
    _ = layout()
    precondition(!stage.switching && s.preview == "g502")
    s.apply([])
    _ = layout()
    precondition(s.device == nil && s.devices.isEmpty && !s.canTest)
    print("PASS rapid model changes, interrupted reveal, resize and disconnect")
    s.selectWorkspace(.keyboard)
    for model in [KeyboardVariant.air13,.numericTouch,.magic,.pro16,.mechanical] {
        s.keyboardView.select(model)
        precondition(viewport(KeyboardViewport.self) === keyboard)
        precondition(s.keyboardView.layer == .assembled)
    }
    print("PASS MacBook, Magic Keyboard and mechanical model changes in the shared viewport")
}
