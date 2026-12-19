// Mos/Logi/LogiCenter.swift
import Foundation
import Cocoa

/// The single public facade for everything Logi. External code must NOT
/// reference any other Logi type by name (CI lint enforces this from Step 5).
final class LogiCenter {
    static let shared = LogiCenter()

    // MARK: - Internal collaborators (Step 2: facade only delegates to manager;
    //                                  Step 3: registry added; Step 4: bridge filled in)
    private let manager: LogiSessionManager
    internal let registry: UsageRegistry
    internal private(set) var externalBridge: LogiExternalBridge

    // MARK: - Production init
    private init() {
        self.manager = LogiSessionManager.shared
        let mgr = self.manager  // capture for closure
        self.registry = UsageRegistry(sessionProvider: { [weak mgr] in
            return mgr?.activeSessions ?? []
        })
        self.externalBridge = LogiNoOpBridge.shared
    }

    // MARK: - Bridge installation
    func installBridge(_ bridge: LogiExternalBridge) {
        assertMainThread()
        self.externalBridge = bridge
    }

    // MARK: - Lifecycle
    func start() {
        assertMainThread()
        manager.start()
    }
    func stop() {
        assertMainThread()
        manager.stop()
    }

    // MARK: - CID directory (read-only)
    func isLogiCode(_ code: UInt16) -> Bool { LogiCIDDirectory.isLogitechCode(code) }
    func name(forMosCode code: UInt16) -> String? {
        let displayName = LogiCIDDirectory.name(forMosCode: code)
        return displayName.isEmpty ? nil : displayName
    }
    func nativeMouseButton(forMosCode code: UInt16) -> UInt16? {
        let nativeButton = LogiCIDDirectory.nativeMouseButton(forMosCode: code)
        return nativeButton
    }

    // MARK: - Conflict
    func buttonCaptureDiagnosis(forMosCode code: UInt16) -> LogiButtonCaptureDiagnosis {
        return manager.buttonCaptureDiagnosis(forMosCode: code)
    }
    func conflictStatus(forMosCode code: UInt16) -> ConflictStatus {
        return manager.conflictStatus(forMosCode: code)
    }
    func isDeliveryContended(forMosCode code: UInt16) -> Bool {
        return manager.deliveryMode(forMosCode: code) == .contended
    }
    func showBLEHIDPPUnstableToast(forMosCode code: UInt16) {
        guard let cid = LogiCIDDirectory.toCID(code) else { return }
        let controlName = LogiCIDDirectory.name(forCID: cid)
        let message = String(
            format: NSLocalizedString("logi_ble_hidpp_unstable_toast", comment: ""),
            controlName
        )
        externalBridge.showLogiToast(message, severity: .warning)
    }

    // MARK: - Recording
    static func isPrimaryMouseButton(_ code: UInt16) -> Bool {
        guard let cid = LogiCIDDirectory.toCID(code) else { return false }
        return LogiCIDDirectory.primaryMouseButtonCIDs.contains(cid)
    }

    var isRecording: Bool { manager.isRecording }
    var recordingIncludesPrimaryButtons: Bool? { manager.recordingIncludesPrimaryButtons }
    func beginKeyRecording(includingPrimaryButtons: Bool) {
        manager.temporarilyDivertAll(includingPrimaryButtons: includingPrimaryButtons)
    }
    func endKeyRecording() { manager.restoreDivertToBindings() }

    // MARK: - Feature actions
    func executeSmartShiftToggle() { manager.executeSmartShiftToggle() }
    func executeDPICycle(direction: Direction) { manager.executeDPICycle(direction: direction) }

    // MARK: - Reporting refresh
    func refreshReportingStates() { manager.refreshReportingStates() }

    // MARK: - Activity
    var isBusy: Bool { manager.isBusy }
    var currentActivitySummary: [SessionActivityStatus] { manager.currentActivitySummary }

    // MARK: - Usage registry
    func setUsage(source: UsageSource, codes: Set<UInt16>) {
        registry.setUsage(source: source, codes: codes)
    }
    func usages(of code: UInt16) -> [UsageSource] {
        return registry.usages(of: code)
    }

    // MARK: - Snapshots
    func activeSessionsSnapshot() -> [LogiDeviceSessionSnapshot] {
        return manager.activeSessions.map { LogiDeviceSessionSnapshot(session: $0) }
    }

    // MARK: - Namespaced notifications
    static let sessionChanged        = LogiSessionManager.sessionChangedNotification
    static let discoveryStateChanged = LogiSessionManager.discoveryStateDidChangeNotification
    static let reportingDidComplete  = LogiSessionManager.reportingQueryDidCompleteNotification
    static let activityChanged       = LogiSessionManager.activityStateDidChangeNotification
    static let conflictChanged       = LogiSessionManager.conflictChangedNotification
    static let buttonEventRelay      = LogiSessionManager.buttonEventNotification
    static let rawButtonEvent        = NSNotification.Name("LogiRawButtonEvent")  // Step 4 fills in posters
}
