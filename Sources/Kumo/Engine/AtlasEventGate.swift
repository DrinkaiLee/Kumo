import Cocoa

/// Main-thread boundary between the native event-processing pipeline and
/// Kumo. Matching releases always flow back through the original
/// session even if the target application or active device has since changed.
enum AtlasEventGate {
    static var accepts: ((CGEvent) -> Bool)?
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

    static var isRunning: Bool {
        let buttons = ButtonCore.shared
        let scroll = ScrollCore.shared
        return scroll.isActive && buttons.isActive &&
            scroll.scrollEventInterceptor?.isRunning() == true &&
            scroll.mouseEventInterceptor?.isRunning() == true &&
            scroll.hotkeyEventInterceptor?.isRunning() == true &&
            buttons.dispatchInterceptor?.isRunning() == true
    }

    static func isSynthetic(_ event: CGEvent) -> Bool {
        let marker = event.getIntegerValueField(.eventSourceUserData)
        return marker == MosEventMarker.syntheticCustom || marker == MosEventMarker.syntheticSmooth
    }

    static func shouldProcess(_ event: CGEvent) -> Bool {
        guard activeRecorder?.isRecording != true else { return false }
        return accepts?(event) ?? true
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
