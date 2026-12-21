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
            KeyboardOptions(mode: mode, preview: preview, inSettings: true)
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
