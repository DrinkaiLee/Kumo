/// The preference describes intent, never the state of a tap. A temporary
/// permission change, sleep or unplug must not overwrite a manual pause.
package struct DriverPolicy: Equatable {
    package enum State: Equatable {
        case paused, sleeping, waitingForDevice, permissionRequired, conflict, ready, failed
    }
    package var requested: Bool
    package var awake = true
    package var connected = false
    package var trusted = false
    package var conflict = false
    package var failed = false

    package init(preference: Bool?) {
        requested = preference ?? true
    }
    package var state: State {
        guard requested else { return .paused }
        guard awake else { return .sleeping }
        guard connected else { return .waitingForDevice }
        guard trusted else { return .permissionRequired }
        guard !conflict else { return .conflict }
        return failed ? .failed : .ready
    }
    package var canStart: Bool { state == .ready }
}

/// One recovery budget for the four main event taps. It survives replacing a
/// broken port and is driven by the session heartbeat, never by input events.
package struct DriverRecovery {
    package enum Action { case none, stop, start, repair, coolDown }
    private var attempts = [Double]()
    private var retryAfter = 0.0
    package init() {}

    package mutating func next(_ policy: DriverPolicy, active: Bool, healthy: Bool, at now: Double) -> Action {
        guard policy.state == .ready || policy.state == .failed else {
            self = DriverRecovery()
            return active || policy.failed ? .stop : .none
        }
        if active && healthy { return .none }
        if !active && !policy.failed { return .start }
        guard now >= retryAfter else { return active ? .coolDown : .none }
        // Keep the input path free if a system prompt repeatedly blocks the
        // main thread. Never reset the budget just because one repair worked.
        attempts.removeAll { now - $0 >= 60 }
        guard attempts.count < 3 else { return active ? .coolDown : .none }
        attempts.append(now)
        return active ? .repair : .start
    }

    package mutating func failed(at now: Double) {
        retryAfter = now + Double(1 << min(attempts.count, 3))
    }
}
