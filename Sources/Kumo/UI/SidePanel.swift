import AtlasCore
import AtlasHardware
import SwiftUI

struct SidePanel: View {
    @ObservedObject var s: AtlasState
    @ObservedObject var input: InputController
    var body: some View {
        VStack(spacing: 0) {
            DriverStatusBar(input: input, testing: s.testing)
            rule
            HStack(spacing: 0) {
                ForEach(WorkspaceTab.allCases, id: \.self) { page in
                    let active = s.tab == page
                    Button {
                        s.stopTesting()
                        s.hover = nil
                        s.tab = page
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: page.icon).font(.system(size: 13, weight: .medium))
                            Text(page.rawValue).font(.system(size: 13, weight: .semibold))
                        }.frame(maxWidth: .infinity).frame(height: 39)
                            .foregroundColor(active ? .mintWire : .sub)
                            .contentShape(Rectangle())
                            .overlay(alignment: .bottom) {
                                if active { Capsule().fill(Color.mintWire).frame(width: 55, height: 2) }
                            }
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal, 8).background(Color.chrome)
            Rectangle().fill(Color.rule).frame(height: 1)
            if s.tab == .layout && (s.preview != nil || s.device != nil) {
                Inspector(s: s, input: input)
            } else if s.tab != .preferences && (s.preview != nil || s.device == nil) {
                Spacer()
                VStack(spacing: 14) {
                    Image(systemName: "computermouse").font(.system(size: 32)).foregroundColor(.low)
                    Text(s.preview != nil ? "正在预览模型" : (s.scanning ? "正在识别设备" : "等待鼠标连接")).font(.headline)
                    if s.preview != nil {
                        note("机型预览仅展示外形和按键位置。")
                        Button("返回当前设备") { s.showModel(nil) }
                    } else if !s.scanning {
                        note(s.sleepingReceivers > 0 ? "请移动鼠标唤醒接收器，然后刷新。" : "连接鼠标后将自动加载它的配置。")
                        Button("重新检测") { s.refresh() }
                    }
                }.multilineTextAlignment(.center).padding()
                Spacer()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 15) {
                        if s.tab == .preferences {
                            preferences
                        } else {
                            ApplicationScope(input: input, buttons: false)
                            if input.bypass {
                                note("此应用保留系统的滚动和按键行为。选择继承或自定可取消排除。")
                            } else {
                                if inherited { note("使用这款鼠标的全局配置。选择「自定」可单独修改。") }
                                VStack(alignment: .leading, spacing: 15) {
                                    scroll
                                }.disabled(inherited).opacity(inherited ? 0.66 : 1)
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20).padding(.vertical, 17)
                }.enhancedWheelRegion().id(s.tab.rawValue + (s.device?.id ?? "") + (input.scope ?? ""))
            }
        }.background(Color.panel)
    }
    var rule: some View { Rectangle().fill(Color.rule).frame(height: 1) }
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
