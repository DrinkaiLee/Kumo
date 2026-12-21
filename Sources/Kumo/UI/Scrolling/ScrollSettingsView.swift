import SwiftUI

extension PanelPage {
    private func direction(_ title: String, _ value: Binding<Bool>) -> some View {
        HStack(spacing: 4) {
            Toggle(title, isOn: value).labelsHidden().fixedSize()
            Text(title).accessibilityHidden(true)
        }
    }
    private func axes(_ title: String, _ main: Binding<Bool>, _ v: Binding<Bool>, _ h: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            toggleTitle(title)
            HStack(spacing: 9) {
                direction("纵向", v)
                direction("横向", h)
            }.toggleStyle(.checkbox).font(.system(size: 12)).foregroundColor(.sub).disabled(!main.wrappedValue)
            PanelSwitch(title: title, isOn: main)
        }
    }
    private func slider(
        _ title: String, _ value: Binding<Double>, _ bounds: ClosedRange<Double>, _ step: Double, _ pattern: String
    ) -> some View {
        ScrollParameter(title: title, value: value, bounds: bounds, step: step, pattern: pattern)
            .id(s.device?.id)
    }
    @ViewBuilder var scroll: some View {
        HStack {
            title("方向与手感")
            Spacer()
            Button("滚动监视器") { input.showMonitor() }
                .buttonStyle(PanelButtonStyle()).font(.system(size: 12, weight: .medium))
                .foregroundColor(.wire).disabled(!input.active)
                .help(input.active ? "查看实时滚动曲线" : "在正式版开启鼠标优化后可用")
        }.frame(height: 28)
        PreferenceSection {
            axes("平滑滚动", input.wheel(\.smooth), input.wheel(\.smoothVertical), input.wheel(\.smoothHorizontal))
            Divider()
            axes("反向滚动", input.wheel(\.reverse), input.wheel(\.reverseVertical), input.wheel(\.reverseHorizontal))
        }
        HStack {
            title("滚动参数")
            Spacer()
            RestoreScrollParameters(input: input).id(s.device?.id)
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
        return AtlasHotkeyButton(
            title: title, hotkey: input.wheel(path),
            conflicts: paths.filter { $0 != path }.compactMap { input.scroll[keyPath: $0] },
            standardButtonCount: s.device?.standardButtonCount ?? 0
        ).id(s.device?.id)
    }
}

private struct ScrollParameter: View {
    let title: String
    let value: Binding<Double>
    let bounds: ClosedRange<Double>
    let step: Double
    let pattern: String
    @FocusState private var editing: Bool
    @PanelState private var dragging = false

    var body: some View {
        HStack(spacing: 13) {
            Text(title).font(.system(size: 13)).frame(width: 56, alignment: .leading)
            Slider(
                value: Binding(
                    get: { value.wrappedValue },
                    set: { next in
                        value.wrappedValue = clamp((next / step).rounded() * step, bounds.lowerBound, bounds.upperBound)
                    }), in: bounds, label: { Text(title) }, onEditingChanged: { dragging = $0 }
            ).labelsHidden().controlSize(.small)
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
            .focused($editing)
            .textFieldStyle(.plain).multilineTextAlignment(.center).help("输入数值，按回车确认")
            .font(.system(size: 12, weight: .medium, design: .monospaced)).foregroundColor(.wire)
            .frame(width: 53, height: 23)
            .background(
                dragging || editing ? Color.wire.opacity(0.11) : Color.inset, in: RoundedRectangle(cornerRadius: 5)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 5).strokeBorder(Color.wire.opacity(editing || dragging ? 0.7 : 0))
                    .allowsHitTesting(false)
            }
        }
    }
}

private struct RestoreScrollParameters: View {
    let input: InputController
    @PanelState private var revision = 0
    @PanelState private var restored = false

    var body: some View {
        Button {
            input.restoreScrollParameters()
            revision &+= 1
        } label: {
            Label(restored ? "已还原" : "还原参数", systemImage: restored ? "checkmark" : "arrow.counterclockwise")
                .font(.system(size: 12, weight: .medium)).foregroundColor(.wire)
                .frame(width: 82, height: 24)
        }
        .buttonStyle(PanelButtonStyle())
        .task(id: revision) {
            guard revision != 0 else { return }
            restored = true
            try? await Task.sleep(nanoseconds: 850_000_000)
            if !Task.isCancelled { restored = false }
        }
    }
}
