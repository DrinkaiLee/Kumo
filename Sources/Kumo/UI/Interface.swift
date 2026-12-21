import Combine
import SwiftUI

struct AtlasWindow: View {
    let s: AtlasState
    @ObservedObject private var nav: WorkspaceNavigation
    @Environment(\.staticRendering) private var snapshot

    init(s: AtlasState) {
        self.s = s
        nav = s.workspaceNavigation
    }

    var body: some View {
        VStack(spacing: 0) {
            WindowHeader(s: s, nav: nav)
            if snapshot {
                page(nav.screen)
            } else {
                WorkspaceDeck(
                    selection: nav.screen, preload: DeviceWorkspace.allCases.map(WorkspaceScreen.device),
                    direction: nav.screen == .device(.keyboard) ? -1 : 1, content: page
                )
                .onAppear {
                    WireRenderer.warm()
                    s.keyboardView.prepare()
                }
            }
        }
        .frame(minWidth: 990, minHeight: 674)
        .background(WorkspaceBackground()).foregroundColor(.ink)
        .ignoresSafeArea()
        .modifier(KeyEditorPresentation(input: s.input))
        .modifier(KeyboardBindingPresentation(bindings: s.input.keyboardBindings))
    }

    @ViewBuilder private func page(_ screen: WorkspaceScreen) -> some View {
        switch screen {
        case .device(.mouse):
            DeviceSplit(nav: nav, device: .mouse, state: s) {
                SidePanel(s: s, navigation: s.navigation)
            } canvas: {
                MouseWorkspace(s: s)
            }
        case .device(.keyboard):
            DeviceSplit(nav: nav, device: .keyboard, state: s) {
                KeyboardSidebar(bindings: s.input.keyboardBindings, scene: s.keyboardView)
            } canvas: {
                KeyboardWorkspace(scene: s.keyboardView, bindings: s.input.keyboardBindings, nav: s.workspaceNavigation, mode: s.input.keyboard)
            }
        case .settings:
            PreferencesView(s: s, nav: nav, input: s.input)
        }
    }
}

private struct KeyboardSidebar: View {
    let bindings: KeyboardBindings
    @ObservedObject var scene: KeyboardScene
    var body: some View {
        KeyboardAssignments(bindings: bindings, scene: scene, index: scene.index, model: scene.variant)
            .id(scene.variant).transition(.opacity)
            .animation(.easeOut(duration: 0.16), value: scene.variant)
    }
}

private struct WindowHeader: View {
    let s: AtlasState
    @ObservedObject var nav: WorkspaceNavigation
    private static let icon = Bundle.main.url(forResource: "Kumo", withExtension: "icns")
        .flatMap { NSImage(contentsOf: $0) }

    var body: some View {
        ZStack {
            HStack(spacing: 10) {
                if nav.section == nil {
                    TinyButton(
                        icon: "sidebar.left", help: nav.sidebarVisible ? "隐藏边栏（⌃⌘S）" : "显示边栏（⌃⌘S）",
                        action: s.toggleSidebar)
                } else {
                    TinyButton(icon: "chevron.left", help: "返回" + nav.current.rawValue, action: s.closeSettings)
                }
                HStack(spacing: 6) {
                    if let icon = Self.icon {
                        Image(nsImage: icon).resizable().interpolation(.high)
                            .frame(width: 25, height: 25).accessibilityHidden(true)
                    }
                    Text("Kumo").font(.system(size: 16, weight: .semibold))
                    if s.input.editingPreview { Text("编辑预览").font(.caption).foregroundColor(.low) }
                }
                Spacer()
                if nav.section == nil {
                    if nav.current == .mouse {
                        DriverStatusBar(input: s.input)
                    } else {
                        KeyboardStatus(bindings: s.input.keyboardBindings)
                        KeyboardOptions(mode: s.input.keyboard, preview: s.input.editingPreview)
                    }
                    Divider().frame(height: 18).padding(.horizontal, 4)
                    TinyButton(icon: "gearshape", help: "设置（⌘,）") { s.openSettings() }
                } else {
                    Button("完成", action: s.closeSettings).controlSize(.large).primaryAction()
                }
            }
            .padding(.leading, 85).padding(.trailing, 22)

            if nav.section != nil {
                Text("设置").font(.system(size: 15, weight: .semibold))
            } else {
                let choices = DeviceWorkspace.allCases
                GlassSegments(
                    title: "设备类型", labels: choices.map(\.rawValue),
                    selected: choices.firstIndex(of: nav.current), step: 84
                ) {
                    s.selectWorkspace(choices[$0])
                }
            }
        }.frame(height: 60)
    }
}

/// The canvas remains mounted when the inspector is closed. Resize it once,
/// not on each frame of a layout animation that would reproject a whole mesh.
private struct DeviceSplit<Sidebar: View, Stage: View>: View {
    @ObservedObject var nav: WorkspaceNavigation
    let device: DeviceWorkspace
    let state: AtlasState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.staticRendering) private var snapshot
    @PanelState private var arriving = false
    @ViewBuilder let sidebar: () -> Sidebar
    @ViewBuilder let canvas: () -> Stage

    var body: some View {
        GeometryReader { g in
            let width = WorkspaceMetrics.sidebarWidth(device: device, width: g.size.width)
            let collapsed = nav.collapsed.contains(device)
            ZStack(alignment: .leading) {
                canvas()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.leading, collapsed ? 12 : width)
                // Keep sidebar motion out of the canvas's layout transaction.
                ZStack {
                    if !collapsed {
                        sidebar().floatingSidebar(width: width)
                            .opacity(arriving ? 0.18 : 1)
                            .offset(x: arriving ? -14 : 0)
                            .transition(.opacity.combined(with: .offset(x: -20)))
                    }
                }
                .frame(width: width)
                .allowsHitTesting(!collapsed)
                .animation(reduceMotion || snapshot ? nil : .easeOut(duration: 0.2), value: collapsed)
            }
            .padding(.trailing, 12).padding(.bottom, 12)
        }
        .onChange(of: nav.screen) { screen in
            if screen == .device(device) { reveal(delay: 0.035) }
        }
        .onReceive(state.$definition.map { $0?.id }.removeDuplicates().dropFirst()) { _ in
            if device == .mouse && nav.screen == .device(.mouse) { reveal(delay: 0.12) }
        }
    }

    private func reveal(delay: Double) {
        guard !snapshot, !reduceMotion, !nav.collapsed.contains(device) else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { arriving = true }
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.27).delay(delay)) { arriving = false }
        }
    }
}

enum WorkspaceMetrics {
    static func sidebarWidth(device: DeviceWorkspace, width: CGFloat) -> CGFloat {
        switch device {
        case .mouse: return min(398, max(360, (width * 0.325).rounded()))
        case .keyboard: return min(342, max(280, (width * 0.26).rounded()))
        }
    }
}
