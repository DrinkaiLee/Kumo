import SwiftUI

struct SidePanel: View {
    let s: AtlasState
    @ObservedObject var navigation: PanelNavigation
    @Environment(\.staticRendering) private var snapshot

    var body: some View {
        VStack(spacing: 0) {
            let tabs = WorkspaceTab.allCases
            GlassSegments(
                title: "鼠标配置", labels: tabs.map(\.rawValue),
                selected: tabs.firstIndex(of: navigation.current), step: 147
            ) {
                s.tab = tabs[$0]
            }.padding(.vertical, 12)
            if snapshot {
                page(navigation.current)
            } else {
                WorkspaceDeck(
                    selection: navigation.current, preload: tabs,
                    direction: navigation.current == .layout ? -1 : 1, content: page)
            }
        }
    }

    private func page(_ tab: WorkspaceTab) -> some View {
        PanelPage(s: s, input: s.input, tab: tab, updates: PanelUpdates(s, tab: tab))
    }
}

struct PanelPage: View {
    let s: AtlasState
    let input: InputController
    let tab: WorkspaceTab
    @ObservedObject var updates: PanelUpdates

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !input.message.isEmpty {
                Label(input.message, systemImage: "exclamationmark.circle")
                    .font(.caption).foregroundColor(.warningInk)
                    .padding(.horizontal, 18).padding(.bottom, 8)
            }
            if tab == .layout && (s.preview != nil || s.device != nil) {
                Inspector(s: s, input: input, updates: updates)
            } else if tab == .scroll && s.preview != nil && !s.canEdit {
                VStack(spacing: 12) {
                    Image(systemName: "eye").font(.title).foregroundColor(.low)
                    Text("机型预览").font(.headline)
                    note("滚动设置仅适用于已连接的鼠标。")
                    Button(s.device == nil ? "结束预览" : "返回当前设备") { s.showModel(nil) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if s.device == nil && !s.canEdit {
                ScrollView {
                    ModelLibrary(s: s).padding(.horizontal, 16)
                }.enhancedWheelRegion()
            } else {
                ApplicationScope(input: input, buttons: false, updates: updates)
                    .padding(.horizontal, 18).padding(.bottom, 10)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if input.bypass {
                            note("已排除此应用。选择「继承」或「自定」可恢复按键和滚动设置。")
                        } else {
                            let inherited = input.selectedRule?.inherit == true
                            if inherited { note("使用全局滚动参数。选择「自定」可单独修改。") }
                            VStack(alignment: .leading, spacing: 12) { scroll }
                                .disabled(inherited).opacity(inherited ? 0.66 : 1)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16).padding(.bottom, 16)
                }.enhancedWheelRegion().id(input.scope)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

protocol PreferenceRows {}
extension PanelPage: PreferenceRows {}
extension PreferenceRows {
    func note(_ message: String) -> some View {
        Text(message).font(.system(size: 12)).lineSpacing(3).foregroundColor(.low)
            .fixedSize(horizontal: false, vertical: true)
    }
    func title(_ name: String) -> some View {
        Text(name).font(.system(size: 14, weight: .semibold))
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
}
