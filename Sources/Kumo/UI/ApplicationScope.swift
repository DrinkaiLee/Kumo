import SwiftUI

struct ApplicationScope: View {
    let input: InputController
    let buttons: Bool
    @ObservedObject var updates: PanelUpdates
    private var inherited: Bool {
        guard let app = input.selectedRule else { return false }
        return buttons ? app.buttons == nil : app.inherit
    }
    private var runningApps: [URL] {
        let urls = NSWorkspace.shared.runningApplications.compactMap {
            $0.activationPolicy == .regular && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
                ? $0.bundleURL : nil
        }
        return Set(urls).sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
    }
    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 14, weight: .medium))
            .frame(width: 32, height: 32).preferenceGroup(radius: 9)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Menu {
                    Button((input.scope == nil ? "✓  " : "") + "所有应用") { input.chooseScope(nil) }
                    Divider()
                    if input.preset.rules.isEmpty {
                        Button("添加应用规则…") { input.chooseApp() }
                    }
                    ForEach(input.preset.rules, id: \.path) { app in
                        Button(
                            (app.path == input.scope ? "✓  " : "") + InputController.title(app)
                                + (input.preset.bypass.contains(app.path) ? " · 已排除" : "")
                        ) { input.chooseScope(app.path) }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: input.scope == nil ? "square.grid.2x2" : "app")
                        Text(input.scopeTitle).lineLimit(1).truncationMode(.middle)
                    }.font(.system(size: 13, weight: .medium))
                }
                .menuStyle(.borderlessButton).tint(.ink).padding(.horizontal, 11)
                .frame(maxWidth: .infinity).frame(height: 32).preferenceGroup(radius: 10)
                .accessibilityLabel("应用范围").accessibilityValue(input.scopeTitle)
                Menu {
                    Button("选择应用或可执行文件…") { input.chooseApp() }
                    Divider()
                    ForEach(runningApps, id: \.self) { url in
                        Button(url.deletingPathExtension().lastPathComponent) { input.addApps([url]) }
                    }
                } label: {
                    icon("plus")
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).tint(.ink)
                .frame(width: 32, height: 32).preferenceGroup(radius: 10).help("添加应用规则").accessibilityLabel("添加应用规则")
                if input.scope != nil {
                    Button {
                        input.removeApp()
                    } label: {
                        icon("minus")
                    }
                    .buttonStyle(PanelButtonStyle())
                    .help("移除这条应用规则").accessibilityLabel("移除这条应用规则")
                }
            }
            if input.scope != nil {
                Picker(
                    "应用规则",
                    selection: Binding(
                        get: { input.bypass ? 2 : (inherited ? 0 : 1) },
                        set: { input.setRuleMode($0, buttons: buttons) })
                ) {
                    Text("继承").tag(0)
                    Text("自定").tag(1)
                    Text("排除整项").tag(2)
                }.labelsHidden().pickerStyle(.segmented)
            } else if !buttons && input.preset.allowlist {
                Text(input.preset.rules.isEmpty ? "请先添加应用规则。" : "仅对列表中的应用生效。").font(.caption).foregroundColor(.low)
            }
        }
    }
}
