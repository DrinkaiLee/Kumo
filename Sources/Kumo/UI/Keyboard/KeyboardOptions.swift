import SwiftUI

struct KeyboardOptions: View {
    @ObservedObject var mode: KeyboardMode
    let preview: Bool
    @PanelState private var showing = false

    var body: some View {
        Button {
            showing.toggle()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "command").foregroundColor(mode.enabled ? .wire : .low)
                Text("Mac 模式")
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.low)
            }.font(.system(size: 13, weight: .medium)).padding(.horizontal, 14).frame(height: 38)
        }
        .buttonStyle(PanelButtonStyle()).floatingControls()
        .accessibilityValue(mode.enabled ? "已开启" : "已关闭")
        .help("查看外接键盘与修饰键设置")
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            ViewThatFits(in: .vertical) {
                KeyboardPreference(mode: mode, preview: preview).fixedSize(horizontal: false, vertical: true)
                ScrollView { KeyboardPreference(mode: mode, preview: preview) }.enhancedWheelRegion()
            }.frame(width: 340).frame(maxHeight: 450).padding(12)
        }
        .onAppear { if preview { mode.update() } }
    }
}
