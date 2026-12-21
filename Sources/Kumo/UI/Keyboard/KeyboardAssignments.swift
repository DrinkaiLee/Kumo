import SwiftUI

struct KeyboardBindingPresentation: ViewModifier {
    @ObservedObject var bindings: KeyboardBindings

    func body(content: Content) -> some View {
        content.sheet(item: $bindings.selection) { key in
            let saved = bindings.actions[key.id]
            AtlasKeyEditor(
                title: "自定义按键  " + key.title, scope: "全部键盘 · 内置与外接", trigger: key.trigger, existing: saved,
                onSave: { bindings.save($0, for: key) },
                onCancel: { bindings.selection = nil },
                onReset: saved == nil ? nil : { bindings.save(nil, for: key) }
            )
            .alert("未能保存按键设置", isPresented: $bindings.saveFailed) {
                Button("确定", role: .cancel) {}
            } message: {
                Text("编辑内容已保留，请重试。")
            }
        }
    }
}

struct KeyboardAssignments: View {
    @ObservedObject var bindings: KeyboardBindings
    @Environment(\.colorScheme) private var scheme
    private var list: [KeyboardBindingKey] {
        KeyboardLayout.standard.keys.compactMap { bindings.actions[$0.id] == nil ? nil : KeyboardBindingKey($0.id) }
    }

    var body: some View {
        if let permission = bindings.missingPermission {
            Button {
                PermissionHelper.shared.show(permission)
            } label: {
                Label("待授权", systemImage: "lock").font(.system(size: 12, weight: .medium))
                    .foregroundColor(.warningInk).padding(.horizontal, 10).frame(height: 36)
            }.buttonStyle(PanelButtonStyle()).floatingControls().help("键盘映射需开启「\(permission.name)」")
        }
        if !bindings.actions.isEmpty {
            Menu {
                if !bindings.status.isEmpty {
                    Text(bindings.status)
                    Divider()
                }
                ForEach(list) { key in
                    if let action = bindings.actions[key.id] {
                        Button(key.title + "  →  " + AtlasBindingLabel.action(action)) { bindings.selection = key }
                    }
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "keyboard.badge.ellipsis")
                        .foregroundColor(Color(cgColor: KeyboardArtwork.bindingColor(dark: scheme == .dark)))
                    Text(label).monospacedDigit()
                }.font(.system(size: 13, weight: .medium))
            }.menuStyle(.borderlessButton).fixedSize()
                .padding(.horizontal, 12).frame(height: 38).floatingControls()
                .help(bindings.status.isEmpty ? "查看或更改全部键盘上的按键动作" : bindings.status)
        }
    }

    private var label: String {
        if bindings.missingPermission != nil { return "已保存 \(bindings.actions.count)" }
        if bindings.status.isEmpty { return "已生效 \(bindings.actions.count)" }
        if LaunchOptions.editablePreview { return "仅预览 \(bindings.actions.count)" }
        return "未生效 \(bindings.actions.count)"
    }
}
