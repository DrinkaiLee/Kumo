import SwiftUI

/// Only the switch changes the preference. The question button is a separate hit target.
struct KeyboardOptions: View {
    @ObservedObject var mode: KeyboardMode
    let preview: Bool
    var inSettings = false
    @PanelState private var showing = false

    var body: some View {
        HStack(spacing: 8) {
            Text("Mac 模式").font(.system(size: 13, weight: .medium)).accessibilityHidden(true)
            if inSettings { Spacer() }
            PanelSwitch(title: "键盘 Mac 模式", isOn: Binding(get: { mode.enabled }, set: mode.setEnabled))
                .help("交换非 Apple 外接键盘的 Option 和 Command")
            Button { showing.toggle() } label: {
                Image(systemName: "questionmark.circle").font(.system(size: 15))
                    .foregroundColor(.sub).frame(width: 22, height: 26).contentShape(Rectangle())
            }
            .buttonStyle(PanelButtonStyle())
            .accessibilityLabel("Mac 模式说明")
            .help("Mac 模式说明")
            .popover(isPresented: $showing, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Mac 模式").font(.headline)
                    Text("连接非 Apple 外接键盘时，自动互换左右两侧的 ⌥ Option 和 ⌘ Command。MacBook 内置键盘和 Apple 妙控键盘保持原布局。")
                    Text(preview ? "编辑预览不会改变实际键位。" : "键盘本身已有 Mac 模式时，可在「设置 → 键盘」单独排除该型号。")
                        .foregroundColor(.sub)
                }
                .font(.system(size: 13)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                .frame(width: 255, alignment: .leading).padding(16)
            }
        }
        .onAppear { if preview { mode.update() } }
    }
}
