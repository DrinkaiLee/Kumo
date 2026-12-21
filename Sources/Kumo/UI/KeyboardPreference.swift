import AtlasHardware
import SwiftUI

struct KeyboardPreference: View {
    @ObservedObject var mode: KeyboardMode
    let preview: Bool

    private func status(_ value: KeyboardResult.Status) -> String {
        switch value {
        case .applied: return "已交换"
        case .preview: return "预览中，未修改键位"
        case .skipped: return "保留原布局"
        case .conflict: return "检测到已有修饰键映射，已跳过"
        case .waiting: return "请松开 ⌥ 和 ⌘"
        case .failed: return "未能应用，请检查系统权限"
        case .restoreFailed: return "未能恢复，请重试或重新连接键盘"
        }
    }

    var body: some View {
        PreferenceSection {
            HStack(spacing: 7) {
                Image(systemName: "keyboard").foregroundColor(.wire).accessibilityHidden(true)
                Text("键盘 Mac 模式").font(.system(size: 13.5, weight: .medium))
                    .frame(maxWidth: .infinity, minHeight: 23, alignment: .leading).accessibilityHidden(true)
                PanelSwitch(title: "键盘 Mac 模式", isOn: Binding(get: { mode.enabled }, set: mode.setEnabled))
            }
            Text("仅自动应用于非 Apple 外接键盘。\n左右两侧的 ⌥ Option 和 ⌘ Command 互换。")
                .font(.system(size: 12)).foregroundColor(.sub).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            if mode.scanFailed {
                Text("无法读取键盘列表").font(.caption).foregroundColor(.warningInk)
            } else if mode.enabled && mode.devices.isEmpty {
                Text(preview ? "编辑预览不会修改实际键位。" : "等待连接非 Apple 外接键盘。")
                    .font(.caption).foregroundColor(.sub)
            }
            ForEach(mode.devices, id: \.modelID) { device in
                let failed = device.status == .failed || device.status == .restoreFailed
                if mode.enabled || failed || device.status == .waiting {
                    Divider()
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(device.name).font(.system(size: 12.5, weight: .medium))
                                .lineLimit(2).truncationMode(.middle)
                            Text(status(device.status)).font(.caption).foregroundColor(failed ? .warningInk : .sub)
                        }
                        Spacer(minLength: 2)
                        if failed { Button("重试") { mode.update(retry: true) }.controlSize(.small) }
                        if mode.enabled {
                            PanelSwitch(title: device.name, isOn: Binding(
                                get: { !mode.exceptions.contains(device.modelID) },
                                set: { mode.include(device.modelID, $0) }))
                                .help("对这个型号启用键盘 Mac 模式")
                        }
                    }
                }
            }
        }
    }
}
