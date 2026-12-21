import SwiftUI

/// The switch is the user's global preference. The separate status reports
/// whether the driver can currently run and which action, if any, is needed.
struct DriverStatusBar: View {
    @ObservedObject var input: InputController
    let testing: Bool

    private enum NextStep: String {
        case grant = "去授权"
        case switchTool = "退出旧工具并启用"
        case retry = "重试"
        case resumeDevice = "启用此鼠标"
    }

    private var next: NextStep? {
        guard input.runningSession, input.requested, !input.switching, input.device != nil else { return nil }
        if !input.authorized { return .grant }
        if input.otherActive { return .switchTool }
        if input.startupFailed { return .retry }
        if input.active && !input.preset.enabled && !testing { return .resumeDevice }
        return nil
    }
    private var status: String { input.statusText }
    private var tone: Color {
        if next == .resumeDevice { return .sub }
        if next != nil || input.switching { return .warningInk }
        return input.active ? .green : .sub
    }
    private var detail: String {
        if input.editingPreview { return input.hint }
        if !input.message.isEmpty { return input.message }
        if input.switching { return "正在等待旧工具退出…" }
        if !input.requested { return "所有鼠标已暂停，仍可编辑和测试。" }
        if input.device == nil { return "连接鼠标后自动启用。" }
        switch next {
        case .grant: return "授权后自动启用。"
        case .switchTool: return "其他滚动工具正在运行。"
        case .retry: return input.hint
        case .resumeDevice: return "当前鼠标的配置已暂停。"
        case nil: break
        }
        if testing { return "结束测试后恢复按键和滚动设置。" }
        if input.active { return "配置即时生效，关闭窗口后仍运行。" }
        return input.hint
    }
    private func perform(_ action: NextStep) {
        guard next == action else { return }
        switch action {
        case .grant: input.openAccessibility()
        case .switchTool, .retry: input.performAction()
        case .resumeDevice: input.change { $0.enabled = true }
        }
    }
    var body: some View {
        HStack(spacing: 9) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "computermouse.fill").font(.system(size: 15)).foregroundColor(.wire)
                    Text(InputController.featureName).font(.system(size: 15, weight: .semibold))
                    Circle().fill(tone).frame(width: 6, height: 6).padding(.leading, 2)
                    Text(status).font(.system(size: 12, weight: .medium)).foregroundColor(next != nil ? tone : .sub)
                }.lineLimit(1)
                if input.editingPreview || !input.message.isEmpty || testing || (!input.active && input.runningSession) || next != nil {
                    Text(detail).font(.system(size: 12)).foregroundColor(.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if let action = next {
                Button {
                    perform(action)
                } label: {
                    Text(action.rawValue).font(.system(size: 12, weight: .medium))
                        .foregroundColor(.wire).padding(.horizontal, 8).frame(height: 26)
                        .background(Color.wire.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).fixedSize()
                    .help(action == .grant ? "前往系统设置中的「\(PermissionHelper.Permission.accessibility.name)」" : input.hint)
            }
            PanelSwitch(title: InputController.featureName, isOn: Binding(
                get: { !input.editingPreview && input.requested }, set: { input.setRequested($0) }))
                .disabled(input.switching || input.editingPreview)
                .help(input.editingPreview ? input.hint : "控制所有鼠标的按键映射和平滑滚动")
                .accessibilityValue(status)
        }.padding(.horizontal, 20).padding(.top, 11).padding(.bottom, 4).help(input.hint)
    }
}
