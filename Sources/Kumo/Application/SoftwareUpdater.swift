import AppKit
import AtlasCore
import Sparkle

/// Keep the native installation session alive when the settings pane closes.
/// No updater or network session starts until the user asks for an update.
@MainActor
final class SoftwareUpdater: NSObject, ObservableObject, SPUUpdaterDelegate {
    static let shared = SoftwareUpdater()
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
    @Published private(set) var phase: Phase = .idle
    private var controller: SPUStandardUpdaterController?
    private var pending: SoftwareRelease?

    enum Phase {
        case idle, checking, checked(SoftwareRelease.Result), installing, failed(String)
    }

    var canInstall: Bool {
        #if arch(arm64)
        return Bundle.main.bundleIdentifier == "local.mouseatlas.MouseAtlas" && !LaunchOptions.editablePreview
        #else
        return false
        #endif
    }

    func check() {
        switch phase {
        case .checking, .installing: return
        default: break
        }
        phase = .checking
        Task {
            do {
                phase = .checked(try await SoftwareRelease.check(installed: version))
            } catch SoftwareRelease.Failure.rateLimited(let reset) {
                if let reset, reset > Date() {
                    let time = reset.formatted(date: .abbreviated, time: .standard)
                    phase = .failed("GitHub 暂时限流，请在 \(time) 后再试，或直接打开发布页。")
                } else {
                    phase = .failed("GitHub 暂时限流，请稍后重试或直接打开发布页。")
                }
            } catch is URLError {
                phase = .failed("无法连接 GitHub，请检查网络后重试。")
            } catch {
                phase = .failed("暂时无法读取正式版信息，请稍后重试。")
            }
        }
    }

    func install() {
        guard case .checked(.newer(let release)) = phase, canInstall, release.supportsInstall else { return }
        pending = release
        phase = .installing
        do {
            if controller == nil {
                let newController = SPUStandardUpdaterController(
                    startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
                try newController.updater.start()
                controller = newController
            }
            controller?.checkForUpdates(nil)
        } catch {
            pending = nil
            phase = .failed("无法启动更新。请将 Kumo 移到「应用程序」后重试。")
        }
    }

    func feedURLString(for updater: SPUUpdater) -> String? {
        pending?.feed.absoluteString
    }

    func updater(_ updater: SPUUpdater, shouldProceedWithUpdate item: SUAppcastItem, updateCheck: SPUUpdateCheck) throws {
        guard let release = pending, canInstall, item.displayVersionString == release.version,
            item.fileURL == release.archive
        else {
            throw NSError(domain: "Kumo.Update", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "更新清单与所选的 Kumo 正式版不一致，请重新检查更新。"
            ])
        }
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        guard let release = pending else { return }
        pending = nil
        // Sparkle presents errors and cancellation in its own window. Keep
        // the release available here for retry, with no automatic restart.
        phase = .checked(.newer(release))
    }
}
