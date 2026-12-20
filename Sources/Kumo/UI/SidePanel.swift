import AtlasCore
import AtlasHardware
import SwiftUI

struct SidePanel: View {
    @ObservedObject var s: AtlasState
    @ObservedObject var input: InputController
    var body: some View {
        VStack(spacing: 0) {
            DriverStatusBar(input: input, testing: s.testing)
            Picker(
                "配置页面",
                selection: Binding(
                    get: { s.tab },
                    set: { page in
                        s.stopTesting()
                        s.hover = nil
                        s.tab = page
                    })
            ) {
                ForEach(WorkspaceTab.allCases, id: \.self) { page in
                    Label(page.rawValue, systemImage: page.icon).tag(page)
                }
            }.labelsHidden().pickerStyle(.segmented).controlSize(.large)
                .padding(.horizontal, 16).padding(.vertical, 8)
            if s.tab == .layout && (s.preview != nil || s.device != nil) {
                Inspector(s: s, input: input)
            } else if s.tab == .scroll && s.preview != nil {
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
                        if s.tab == .preferences {
                            preferences
                        } else if s.device == nil {
                            modelLibrary
                            note(s.tab == .layout ? "点按机型可离线查看线框和按键位置。" : "连接鼠标后即可调整滚动参数。")
                        } else {
                            ApplicationScope(input: input, buttons: false)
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
                }.enhancedWheelRegion().id(s.tab.rawValue + (s.device?.id ?? "") + (input.scope ?? ""))
            }
        }.padding(.vertical, 6).frame(maxHeight: .infinity)
    }
    func note(_ message: String) -> some View {
        Text(message).font(.system(size: 12)).lineSpacing(3).foregroundColor(.low).fixedSize(
            horizontal: false, vertical: true)
    }
    func title(_ name: String) -> some View {
        Text(name).font(.system(size: 15, weight: .semibold))
    }
    func option(_ title: String, _ value: Binding<Bool>) -> some View {
        HStack {
            Text(title).font(.system(size: 13.5, weight: .medium))
            Spacer()
            Toggle(title, isOn: value).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }
    private var inherited: Bool {
        guard let app = input.selectedRule else { return false }
        return app.inherit
    }
}
