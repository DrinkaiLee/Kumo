import Combine

enum DeviceWorkspace: String, CaseIterable {
    case keyboard = "键盘"
    case mouse = "鼠标"
}

enum WorkspaceTab: String, CaseIterable {
    case layout = "按键布局"
    case scroll = "滚动调节"
}

enum SettingsSection: String, CaseIterable {
    case general, mouse, keyboard, library, permissions
}

enum WorkspaceScreen: Hashable {
    case device(DeviceWorkspace)
    case settings
}

/// Separate navigation from live HID data and camera frames. Settings preserve
/// the underlying device, its active tab and each workspace's sidebar choice.
final class WorkspaceNavigation: ObservableObject {
    @Published fileprivate(set) var current = DeviceWorkspace.mouse
    @Published fileprivate(set) var section: SettingsSection?
    @Published fileprivate(set) var collapsed = Set<DeviceWorkspace>()

    var screen: WorkspaceScreen { section == nil ? .device(current) : .settings }
    var sidebarVisible: Bool { !collapsed.contains(current) }
}

final class PanelNavigation: ObservableObject {
    @Published fileprivate(set) var current = WorkspaceTab.layout
}

extension AtlasState {
    var workspace: DeviceWorkspace { workspaceNavigation.current }
    var tab: WorkspaceTab {
        get { navigation.current }
        set {
            guard newValue != navigation.current else { return }
            endPanelInteraction()
            navigation.current = newValue
        }
    }

    private func endPanelInteraction() {
        stopTesting()
        AtlasBindingsRecorder.Coordinator.cancelActive()
        if hover != nil { hover = nil }
        if locatedKey != nil { locatedKey = nil }
    }

    private func leaveCanvas() {
        endPanelInteraction()
        input.closeEditor()
        if scrubPose != nil { scrubPose = nil }
        if keyboardView.scrubPose != nil { keyboardView.scrubPose = nil }
        if info { info = false }
    }

    func selectWorkspace(_ next: DeviceWorkspace) {
        guard workspace != next || workspaceNavigation.section != nil else { return }
        leaveCanvas()
        if workspace != next { workspaceNavigation.current = next }
        closeSettings()
    }

    func openSettings(_ section: SettingsSection = .general) {
        if workspaceNavigation.section == nil {
            leaveCanvas()
            if input.editingPreview { input.keyboard.update() }
        }
        if workspaceNavigation.section != section { workspaceNavigation.section = section }
    }

    func closeSettings() {
        if workspaceNavigation.section != nil { workspaceNavigation.section = nil }
    }

    func toggleSidebar() {
        guard workspaceNavigation.section == nil else { return }
        if workspaceNavigation.sidebarVisible {
            endPanelInteraction()
            workspaceNavigation.collapsed.insert(workspace)
        } else {
            workspaceNavigation.collapsed.remove(workspace)
        }
    }

    func openMouseLayout() {
        selectWorkspace(.mouse)
        if !workspaceNavigation.sidebarVisible { toggleSidebar() }
        tab = .layout
    }

    func locateFromCanvas(_ key: String?) {
        guard workspaceNavigation.screen == .device(.mouse), !testing else { return }
        if key != nil { openMouseLayout() }
        locate(key)
    }
}
