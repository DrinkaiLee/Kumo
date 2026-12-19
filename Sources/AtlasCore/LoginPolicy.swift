/// Plan against the latest system state. Never count a submitted request as
/// a successful registration, especially during migration from another app.
package struct LoginPolicy: Equatable {
    package enum State { case off, enabled, approval, missing, otherCopy, unavailable }
    package enum Action { case none, register, unregister, openSettings }

    package let state: State
    package let failed: Bool

    package init(_ state: State = .off, requested: Bool? = nil) {
        self.state = state
        switch state {
        case .enabled: failed = requested == false
        case .off: failed = requested == true
        default: failed = false
        }
    }

    package var enabled: Bool { state == .enabled }

    package func action(enable: Bool) -> Action {
        switch state {
        case .otherCopy, .unavailable: return .none
        case .approval: return enable ? .openSettings : .none
        case .enabled: return enable ? .none : .unregister
        case .off, .missing: return enable ? .register : .none
        }
    }
}
