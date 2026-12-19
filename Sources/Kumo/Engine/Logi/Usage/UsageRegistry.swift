import Foundation

/// Registry of MosCode usages declared by preference panels and the bootstrap.
/// Push API: setUsage(source:codes:). Coalesces multiple updates in the same
/// main-queue task into one recompute.
final class UsageRegistry {

    private let sessionProvider: () -> [LogiDeviceSession]

    init(sessionProvider: @escaping () -> [LogiDeviceSession]) {
        self.sessionProvider = sessionProvider
    }

    private var sources: [UsageSource: Set<UInt16>] = [:]
    private var aggregatedCache: Set<UInt16> = []
    private var aggregatedDirty: Bool = true
    private var recomputeScheduled: Bool = false

    func setUsage(source: UsageSource, codes: Set<UInt16>) {
        assertMainThread()
        let existing = sources[source]
        if existing == codes {
            return
        }
        if existing == nil && codes.isEmpty {
            return
        }
        if codes.isEmpty {
            sources.removeValue(forKey: source)
        } else {
            sources[source] = codes
        }
        aggregatedDirty = true
        scheduleRecompute()
    }

    func usages(of code: UInt16) -> [UsageSource] {
        return sources.compactMap { $0.value.contains(code) ? $0.key : nil }
    }

    // Prefer the selected receiver's profile. The aggregate is used only
    // before a host router is attached.
    var deviceCodes: ((InputDevice) -> Set<UInt16>)?

    private func codes(for device: InputDevice) -> Set<UInt16> {
        if let deviceCodes { return deviceCodes(device) }
        if aggregatedDirty {
            aggregatedCache = sources.values.reduce(into: Set<UInt16>()) { $0.formUnion($1) }
            aggregatedDirty = false
        }
        return aggregatedCache
    }

    func hasUsage(for device: InputDevice) -> Bool { !codes(for: device).isEmpty }
    func deviceProfilesChanged() { scheduleRecompute() }

    private func scheduleRecompute() {
        if recomputeScheduled { return }
        recomputeScheduled = true
        DispatchQueue.main.async { [weak self] in self?.runRecompute() }
    }

    private func runRecompute() {
        recomputeScheduled = false
        for session in sessionProvider() where session.isHIDPPCandidate {
            primeSession(session)
        }
    }

    func primeSession(_ session: LogiDeviceSession) {
        session.applyUsage(codes(for: session.deviceInfo))
    }
}
