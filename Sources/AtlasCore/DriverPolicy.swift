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
