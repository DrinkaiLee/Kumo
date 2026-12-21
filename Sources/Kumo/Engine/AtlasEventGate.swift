import Cocoa

/// Main-thread boundary between the native event-processing pipeline and
/// Kumo. Matching releases always flow back through the original
/// session even if the target application or active device has since changed.
enum AtlasEventGate {
    enum Route { case native, scrollOnly, enhanced }
    static var route: ((CGEvent) -> Route)?
    /// The host resolves registry identifiers, and may return nil for ambiguous devices.
    static var deviceForButton: ((CGEvent) -> InputDevice?)?
    /// The active device's unmodified group. Wheel target and front window can differ.
    static var baseButtons: OPTIONS_BUTTONS_DEFAULT?
    static var suppressOnboard: ((CGEvent) -> Bool)?
    static var acceptsHardware: ((InputEvent) -> Bool)?
    static let wpsCompatibility = true
    static weak var activeRecorder: KeyRecorder?
    static weak var activeMonitor: MonitorWindowController?
    static let permission = InputPermissionGate(leaseDuration: 5)

    // A mouse-only session still receives modifier changes and button events.
    // Do not request ordinary key presses without input monitoring access.
    static func eventMask(_ requested: CGEventMask, keyboard: Bool) -> CGEventMask {
        let keys = CGEventMask(1 << CGEventType.keyDown.rawValue) | CGEventMask(1 << CGEventType.keyUp.rawValue)
        return keyboard ? requested : requested & ~keys
    }

    private static var primaryTaps: [Interceptor?] {
        let scroll = ScrollCore.shared
        return [scroll.scrollEventInterceptor, scroll.mouseEventInterceptor,
                scroll.hotkeyEventInterceptor, ButtonCore.shared.dispatchInterceptor]
    }

    static var isRunning: Bool {
        ScrollCore.shared.isActive && ButtonCore.shared.isActive &&
            primaryTaps.allSatisfy { $0?.isRunning() == true }
    }

    static func repair() -> Bool {
        guard permission.isAuthorized && AXIsProcessTrusted() else { return false }
        for case let tap? in primaryTaps where !tap.isRunning() { tap.restart() }
        return isRunning
    }

    static func isSynthetic(_ event: CGEvent) -> Bool {
        let marker = event.getIntegerValueField(.eventSourceUserData)
        return marker == MosEventMarker.syntheticCustom || marker == MosEventMarker.syntheticSmooth
    }

    static func inputRoute(_ event: CGEvent) -> Route {
        guard activeRecorder?.isRecording != true, !isSynthetic(event) else { return .native }
        return route?(event) ?? .enhanced
    }

    static func shouldProcess(_ event: CGEvent) -> Bool {
        inputRoute(event) == .enhanced
    }

    static func stopAuxiliaryCapture() {
        activeRecorder?.stopRecording()
        activeMonitor?.close()
    }

    static func revoke() {
        stopAuxiliaryCapture()
        permission.update(.unavailable, at: ProcessInfo.processInfo.systemUptime)
        NotificationCenter.default.post(name: .mosAccessibilityPermissionLost, object: nil)
    }
}

extension Notification.Name {
    static let mosInputPermissionChanged = Notification.Name("MouseAtlas.permissionChanged")
}
