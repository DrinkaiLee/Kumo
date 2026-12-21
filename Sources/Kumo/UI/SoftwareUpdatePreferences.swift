import AtlasCore
import SwiftUI

struct SoftwareUpdatePreferences: View {
    @ObservedObject private var updates = SoftwareUpdater.shared

    var body: some View {
        PreferenceSection {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Kumo \(updates.version)").font(.system(size: 13.5, weight: .medium))
                    status.font(.system(size: 12)).foregroundColor(.low).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                switch updates.phase {
                case .checking, .installing:
                    ProgressView().controlSize(.small)
                case .checked(.newer(let release)) where release.supportsInstall && updates.canInstall:
                    Button("下载并安装…") { updates.install() }.primaryAction()
                default:
                    Button("检查更新") { updates.check() }
                }
            }
            if case .checked(.newer(let release)) = updates.phase {
                HStack {
                    Link(release.supportsInstall ? "查看版本说明" : "打开发布页手动下载", destination: release.page)
                    Spacer()
                    if release.supportsInstall && updates.canInstall {
                        Button("重新检查") { updates.check() }.buttonStyle(.link)
                    }
                }.font(.system(size: 12))
            } else if case .failed = updates.phase {
                Link("打开 GitHub 发布页", destination: SoftwareRelease.latest).font(.system(size: 12))
            }
        }
    }

    @ViewBuilder private var status: some View {
        switch updates.phase {
        case .idle: Text("手动检查 GitHub 上的最新正式版")
        case .checking: Text("正在检查更新…")
        case .installing: Text("请在更新窗口中确认安装")
        case .checked(.current): Text("已是最新正式版")
        case .checked(.ahead): Text("当前版本高于已发布的正式版")
        case .checked(.newer(let release)):
            if !updates.canInstall {
                Text("发现 \(release.version)，请在 Apple 芯片的 Kumo 正式版中安装。")
            } else if !release.supportsInstall {
                Text("发现 \(release.version)，暂时无法确认更新文件，可从发布页下载。")
            } else {
                Text("发现 \(release.version)，安装后会重新打开 Kumo。")
            }
        case .failed(let message): Text(message).foregroundColor(.warningInk)
        }
    }
}
