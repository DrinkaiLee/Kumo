import AtlasCore
import AtlasHardware
import SwiftUI

struct SidePanel: View {
    @ObservedObject var s: AtlasState
    @Environment(\.staticRendering) private var snapshot
    @ObservedObject var navigation: PanelNavigation
    var body: some View {
        VStack(spacing: 0) {
            DriverStatusBar(input: s.input, testing: s.testing)
            let tabs = WorkspaceTab.allCases
            GlassSegments(
                title: "配置页面", labels: tabs.map(\.rawValue),
                selected: tabs.firstIndex(of: navigation.current), step: 74
            ) { index in s.tab = tabs[index] }.padding(.vertical, 3)
            if snapshot {
                PanelPage(
                    s: s, input: s.input, tab: navigation.current, updates: PanelUpdates(s, tab: navigation.current))
            } else {
                PanelPages(state: s, tab: navigation.current).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onChange(of: navigation.current) { tab in
                        if tab == .preferences && s.input.editingPreview { s.input.keyboard.update() }
                    }
            }
        }.padding(.vertical, 6).frame(maxHeight: .infinity)
    }
}

struct PanelPage: View {
    let s: AtlasState
    let input: InputController
    let tab: WorkspaceTab
    @ObservedObject var updates: PanelUpdates

    var body: some View {
        VStack(spacing: 0) {
            if tab == .layout && (s.preview != nil || s.device != nil) {
                Inspector(s: s, input: input, updates: updates)
            } else if tab == .scroll && s.preview != nil {
                Spacer()
                VStack(spacing: 14) {
                    Image(systemName: "computermouse").font(.system(size: 32)).foregroundColor(.low)
                    Text("正在预览模型").font(.headline)
                    note("滚动设置仅适用于已连接的鼠标。")
                    Button(s.device == nil ? "结束预览" : "返回当前设备") { s.showModel(nil) }
                }.multilineTextAlignment(.center).padding()
                Spacer()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if tab == .preferences {
                            AppearancePreferences()
                            preferences
                        } else if s.device == nil {
                            modelLibrary
                            note(tab == .layout ? "点按机型可离线查看线框和按键位置。" : "连接鼠标后即可调整滚动参数。")
                        } else {
                            ApplicationScope(input: input, buttons: false, updates: updates)
                            if input.bypass {
                                note("此应用保留系统的滚动和按键行为。选择继承或自定可取消排除。")
                            } else {
                                if inherited { note("使用这款鼠标的全局配置。选择「自定」可单独修改。") }
                                VStack(alignment: .leading, spacing: 10) {
                                    scroll
                                }.disabled(inherited).opacity(inherited ? 0.66 : 1)
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 15).padding(.top, 8).padding(.bottom, 16)
                }.enhancedWheelRegion().id(input.scope)
            }
        }.frame(maxHeight: .infinity)
    }
    func note(_ message: String) -> some View {
        Text(message).font(.system(size: 12)).lineSpacing(3).foregroundColor(.low).fixedSize(
            horizontal: false, vertical: true)
    }
    func title(_ name: String) -> some View {
        Text(name).font(.system(size: 15, weight: .semibold))
    }
    func toggleTitle(_ title: String) -> some View {
        Text(title).font(.system(size: 13.5, weight: .medium))
            .frame(maxWidth: .infinity, minHeight: 23, alignment: .leading)
            .accessibilityHidden(true)
    }
    func option(_ title: String, _ value: Binding<Bool>) -> some View {
        HStack {
            toggleTitle(title)
            PanelSwitch(title: title, isOn: value)
        }
    }
    private var inherited: Bool {
        guard let app = input.selectedRule else { return false }
        return app.inherit
    }
}
