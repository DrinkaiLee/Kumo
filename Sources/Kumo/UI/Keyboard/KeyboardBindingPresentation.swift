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
