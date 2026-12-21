import AppKit
import ApplicationServices
import AtlasCore
import AtlasHardware
import OSLog
import SwiftUI

/// Follow the system's app selection flow. Only offer a file on file-based panes.
/// The user makes every permission change in System Settings.
final class PermissionHelper {
    static let shared = PermissionHelper()
    private init() {}

    enum Permission {
        case accessibility, inputMonitoring

        /// The 27.3 override page only accepts apps chosen from its own menu.
        var usesAppMenu: Bool {
            if #available(macOS 27.3, *) { return self == .accessibility }
            return false
        }

        var name: String {
            if self == .inputMonitoring { return "输入监控" }
            if usesAppMenu { return "系统与App保护覆盖" }
            if #available(macOS 27, *) { return "设备控制与数据访问" }
            return "辅助功能"
        }

        var granted: Bool {
            switch self {
            case .accessibility: return AXIsProcessTrusted()
            case .inputMonitoring: return ButtonProbe.inputMonitoringGranted
            }
        }

        @MainActor func openSettings() {
            let pane = self == .accessibility ? "Privacy_Accessibility" : "Privacy_ListenEvent"
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?" + pane) {
                NSWorkspace.shared.open(url)
            }
        }
    }

    // Menu actions can originate outside the main window's responder chain.
    func show(_ permission: Permission) {
        DispatchQueue.main.async { PanelOwner.shared.show(permission) }
    }

    func close() {
        DispatchQueue.main.async { PanelOwner.shared.close() }
    }

    @MainActor private final class PanelOwner: NSObject, NSWindowDelegate {
        static let shared = PanelOwner()
        private var panel: NSPanel?
        private var pendingGuide: Task<Void, Never>?
        private var requestedThisLaunch = false
        private var timer: Timer?
        private var lastPlacement: NSPoint?
        private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Kumo", category: "PermissionPanel")

        func close() {
            pendingGuide?.cancel()
            pendingGuide = nil
            panel?.close()
        }

        func show(_ permission: Permission) {
            close()
            guard !permission.granted else { return }
            guard permission.usesAppMenu, !requestedThisLaunch else {
                presentGuide(permission)
                return
            }

            // Only an explicit click may issue a request. The AX target option
            // describes an app being controlled, not the requesting app.
            requestedThisLaunch = true
            let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
            let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            guard !AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary) else { return }

            // A native prompt is asynchronous. Don't compete for focus with
            // a system dialog, or reopen Settings after a grant or cancellation.
            pendingGuide = Task { @MainActor [weak self] in
                do { try await Task.sleep(nanoseconds: 450_000_000) } catch { return }
                guard !Task.isCancelled, !permission.granted else { return }
                let front = NSWorkspace.shared.frontmostApplication
                if front?.processIdentifier != frontPID && front?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                    guard front?.bundleIdentifier == "com.apple.systempreferences" else { return }
                    self?.presentGuide(permission, openSettings: false)
                } else {
                    self?.presentGuide(permission)
                }
            }
        }

        private func presentGuide(_ permission: Permission, openSettings: Bool = true) {
            let app = Bundle.main.bundleURL
            let card = PermissionCard(permission: permission, app: app, icon: NSWorkspace.shared.icon(forFile: app.path))
            let content = NSHostingView(rootView: card)
            let window = NSPanel(
                contentRect: NSRect(origin: .zero, size: content.fittingSize),
                styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
            panel = window
            window.delegate = self
            window.isReleasedWhenClosed = false
            window.title = permission.usesAppMenu ? "Kumo · 授权" : "Kumo · " + permission.name
            // The card belongs beside System Settings only while granting access.
            window.level = .normal
            window.hidesOnDeactivate = false
            window.collectionBehavior = [.moveToActiveSpace, .transient]
            window.isMovable = true
            window.contentView = content
            lastPlacement = nil
            if openSettings { permission.openSettings() }
            reposition()
            window.orderFront(nil)
            NSWorkspace.shared.notificationCenter.addObserver(
                self, selector: #selector(frontApplicationChanged(_:)),
                name: NSWorkspace.didActivateApplicationNotification, object: nil)
            // Settings can open asynchronously or move to another display.
            let follow = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self, weak window] _ in
                Task { @MainActor [weak window] in
                    guard let self, let window, self.panel === window else { return }
                    if permission.granted {
                        window.close()
                    } else {
                        self.reposition()
                    }
                }
            }
            follow.tolerance = 0.08
            timer = follow
        }

        @objc private func frontApplicationChanged(_ notification: Notification) {
            guard let front = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                front.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                front.bundleIdentifier != "com.apple.systempreferences"
            else { return }
            close()
        }

        private func reposition() {
            guard let window = panel, NSEvent.pressedMouseButtons == 0 || lastPlacement == nil else { return }
            let frame = settingsFrame()
            if frame == nil && lastPlacement != nil { return }
            let anchor = frame.map { NSPoint(x: $0.midX, y: $0.midY) } ?? NSEvent.mouseLocation
            guard let screen = NSScreen.screens.first(where: { $0.frame.contains(anchor) }) ?? NSScreen.main else { return }
            let target = PermissionPlacement.origin(
                panel: window.frame.size, settings: frame, visible: screen.visibleFrame)
            guard target != lastPlacement else { return }
            lastPlacement = target
            window.setFrameOrigin(target)
            if let frame {
                let gap = max(window.frame.minX - frame.maxX, frame.minX - window.frame.maxX)
                log.debug("Panel attached to Settings. Edge gap in points: \(Int(gap), privacy: .public)")
            } else {
                log.debug("Waiting for the Settings window")
            }
        }

        /// Only use window geometry. This works before Accessibility is granted.
        private func settingsFrame() -> NSRect? {
            guard let top = NSScreen.screens.first?.frame.maxY,
                let pid = NSRunningApplication.runningApplications(
                    withBundleIdentifier: "com.apple.systempreferences").first?.processIdentifier,
                let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                    kCGNullWindowID) as? [[String: Any]] else { return nil }
            for info in windows {
                guard info[kCGWindowOwnerPID as String] as? pid_t == pid,
                    info[kCGWindowLayer as String] as? Int == 0,
                    let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                    let rect = CGRect(dictionaryRepresentation: bounds),
                    rect.width > 500, rect.height > 360 else { continue }
                return NSRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
            }
            return nil
        }

        func windowWillClose(_ notification: Notification) {
            guard notification.object as? NSWindow === panel else { return }
            NSWorkspace.shared.notificationCenter.removeObserver(
                self, name: NSWorkspace.didActivateApplicationNotification, object: nil)
            timer?.invalidate()
            timer = nil
            panel?.contentView = nil
            panel = nil
        }
    }
}

private struct PermissionCard: View {
    let permission: PermissionHelper.Permission
    let app: URL
    let icon: NSImage
    private final class AccessStatus: ObservableObject {
        @Published var granted = false
        @Published var accepted: Bool?
    }
    @StateObject private var status = AccessStatus()
    private let accent = Color.wire

    private var instruction: String {
        if status.granted { return "Kumo 已获授权。" }
        if permission.usesAppMenu { return "点「＋」→「最近请求」中的 Kumo.app，再按系统提示确认。" }
        switch status.accepted {
        case true: return "文件已送出，请在系统设置中确认是否允许。"
        case false: return "未接收文件。请点「＋」，在「应用程序」中选取 Kumo.app。"
        case nil: return "把上方图标拖到列表。若系统不接受拖入，请点「＋」添加。"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                Image(nsImage: icon).resizable().frame(width: 37, height: 37)
                VStack(alignment: .leading, spacing: 3) {
                    Text(app.lastPathComponent).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Text(status.granted ? "已授权" : permission.usesAppMenu ? "从系统菜单添加" : "按住此处拖动")
                        .font(.system(size: 12)).foregroundStyle(accent)
                }
                Spacer(minLength: 0)
                Image(systemName: status.granted ? "checkmark.circle.fill" :
                    permission.usesAppMenu ? "plus.circle" : "hand.draw")
                    .font(.system(size: 17)).foregroundStyle(accent)
            }
            .padding(9)
            .background(accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                if !permission.usesAppMenu && !status.granted {
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(accent.opacity(0.55), style: StrokeStyle(dash: [5, 4]))
                    AppFileDrag(app: app, icon: icon) { status.accepted = $0 }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .help(app.path)
            Text(instruction).font(.system(size: 13, weight: .medium)).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true).frame(height: 57, alignment: .topLeading)
            if permission.usesAppMenu {
                Text(status.granted ? "\(InputController.featureName)已获得此权限。" : "没看到？点「选取App…」查找 Kumo。")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if status.granted {
                    Button("完成") { PermissionHelper.shared.close() }
                } else {
                    if !permission.usesAppMenu {
                        Button("访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([app]) }
                    }
                    Spacer()
                    Button("打开系统设置") { permission.openSettings() }
                }
            }.controlSize(.small)
        }
        .padding(13).frame(width: 232, alignment: .leading)
        .background(.regularMaterial)
        .task {
            while !Task.isCancelled {
                let current = permission.granted
                if status.granted != current { status.granted = current }
                do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { break }
            }
        }
    }
}

private struct AppFileDrag: NSViewRepresentable {
    let app: URL
    let icon: NSImage

    let onDrop: (Bool) -> Void

    func makeNSView(context: Context) -> Source { Source(app: app, icon: icon, onDrop: onDrop) }
    func updateNSView(_ nsView: Source, context: Context) {}

    final class Source: NSView, NSDraggingSource {
        private let app: URL
        private let icon: NSImage
        private var origin: NSPoint?

        private let onDrop: (Bool) -> Void

        init(app: URL, icon: NSImage, onDrop: @escaping (Bool) -> Void) {
            self.onDrop = onDrop
            self.app = app
            self.icon = icon
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func mouseDown(with event: NSEvent) { origin = event.locationInWindow }
        override func mouseUp(with event: NSEvent) { origin = nil }

        override func mouseDragged(with event: NSEvent) {
            guard let origin, app.isFileURL, app.pathExtension.lowercased() == "app" else { return }
            let location = event.locationInWindow
            guard hypot(location.x - origin.x, location.y - origin.y) >= 3 else { return }
            self.origin = nil
            let point = convert(location, from: nil)
            // NSURL publishes public.file-url for a real file, like a Finder drag.
            let item = NSDraggingItem(pasteboardWriter: app as NSURL)
            item.setDraggingFrame(NSRect(x: point.x - 24, y: point.y - 24, width: 48, height: 48), contents: icon)
            beginDraggingSession(with: [item], event: event, source: self).animatesToStartingPositionsOnCancelOrFail = true
        }

        func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            // A successful drop is not the same thing as a TCC grant.
            onDrop(!operation.isEmpty)
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext)
            -> NSDragOperation
        {
            [.copy, .link, .generic]
        }
    }
}
