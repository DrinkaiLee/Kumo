import SwiftUI

extension SidePanel {
    private func axes(_ title: String, _ main: Binding<Bool>, _ v: Binding<Bool>, _ h: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            Text(title).font(.system(size: 13.5, weight: .medium))
            Spacer(minLength: 1)
            HStack(spacing: 9) {
                Toggle("纵向", isOn: v)
                Toggle("横向", isOn: h)
            }.toggleStyle(.checkbox).font(.system(size: 12)).foregroundColor(.sub).disabled(!main.wrappedValue)
            Toggle(title, isOn: main).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }
    private func slider(
        _ title: String, _ value: Binding<Double>, _ bounds: ClosedRange<Double>, _ step: Double, _ pattern: String
    ) -> some View {
        HStack(spacing: 13) {
            Text(title).font(.system(size: 13)).frame(width: 56, alignment: .leading)
            Slider(
                value: Binding(
                    get: { value.wrappedValue },
                    set: { next in
                        value.wrappedValue = clamp((next / step).rounded() * step, bounds.lowerBound, bounds.upperBound)
                    }), in: bounds
            ) { Text(title) }.labelsHidden().controlSize(.small)
            TextField(
                title,
                value: Binding(
                    get: { value.wrappedValue },
                    set: { next in
                        guard next.isFinite else { return }
                        let scale = pattern == "%.1f" ? 10.0 : 100.0
                        value.wrappedValue =
                            (clamp(next, bounds.lowerBound, bounds.upperBound) * scale).rounded() / scale
                    }), format: .number.precision(.fractionLength(pattern == "%.1f" ? 1 : 2))
            )
            .textFieldStyle(.plain).multilineTextAlignment(.center).help("输入数值，按回车确认")
            .font(.system(size: 12, weight: .medium, design: .monospaced)).foregroundColor(.wire)
            .frame(width: 53, height: 23).background(Color.inset, in: RoundedRectangle(cornerRadius: 5))
        }
    }
    @ViewBuilder var scroll: some View {
        PreferenceSection {
            axes("平滑滚动", input.wheel(\.smooth), input.wheel(\.smoothVertical), input.wheel(\.smoothHorizontal))
            Divider()
            axes("反向滚动", input.wheel(\.reverse), input.wheel(\.reverseVertical), input.wheel(\.reverseHorizontal))
        }
        HStack {
            title("滚动参数")
            Spacer()
            Button("还原参数") {
                let def = OPTIONS_SCROLL_DEFAULT()
                input.change { profile in
                    let value = profile.effective(input.scope)
                    value.step = def.step
                    value.speed = def.speed
                    value.duration = def.duration
                    value.deadZone = def.deadZone
                }
            }.buttonStyle(.plain).font(.system(size: 12)).foregroundColor(.wire)
        }
        PreferenceSection {
            VStack(spacing: 8) {
                slider("步长", input.wheel(\.step), 1...200, 0.1, "%.1f")
                slider("速度", input.wheel(\.speed), 0.1...10, 0.05, "%.2f")
                slider("持续时间", input.wheel(\.duration), 0...5, 0.05, "%.2f")
                slider("停止阈值", input.wheel(\.deadZone), 0.01...20, 0.01, "%.2f")
            }.disabled(!input.scroll.smooth)
            WheelPreview(settings: PreviewValues(input.scroll))
            option("模拟触控板滚动", input.wheel(\.smoothSimTrackpad)).disabled(!input.scroll.smooth)
            if input.scope == nil {
                option("按屏幕帧率校正滚动", input.value(\.frameSync))
            }
        }
        title("滚轮快捷键")
        PreferenceSection {
            shortcut("切换为横滚", \.toggle)
            shortcut("加速滚动", \.dash)
            shortcut("暂停平滑", \.block)
        }
    }
    private func shortcut(_ title: String, _ path: ReferenceWritableKeyPath<OPTIONS_SCROLL_DEFAULT, ScrollHotkey?>)
        -> some View
    {
        let paths: [ReferenceWritableKeyPath<OPTIONS_SCROLL_DEFAULT, ScrollHotkey?>] = [\.toggle, \.dash, \.block]
        return HStack {
            Text(title).font(.system(size: 13)).fixedSize()
            Spacer(minLength: 6)
            AtlasHotkeyButton(
                hotkey: input.wheel(path),
                conflicts: paths.filter { $0 != path }.compactMap { input.scroll[keyPath: $0] },
                standardButtonCount: s.device?.standardButtonCount ?? 0)
        }
    }
}
