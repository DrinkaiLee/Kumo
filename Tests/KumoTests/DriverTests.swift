import AtlasCore
import Testing

struct DriverTests {
    private var eligible: DriverPolicy {
        var p = DriverPolicy(preference: true)
        p.connected = true
        p.trusted = true
        return p
    }

    @Test func temporaryLossRepairsOnlyOnceWhenTheTapResumes() {
        var recovery = DriverRecovery()
        let p = eligible
        #expect(recovery.next(p, active: false, healthy: false, at: 0) == .start)
        #expect(recovery.next(p, active: true, healthy: false, at: 6) == .repair)
        #expect(recovery.next(p, active: true, healthy: true, at: 6.1) == .none)
        #expect(recovery.next(p, active: true, healthy: true, at: 120) == .none)
    }

    @Test func failedRepairRebuildsAfterBackoffWithoutAnotherClick() {
        var recovery = DriverRecovery()
        var p = eligible
        #expect(recovery.next(p, active: true, healthy: false, at: 10) == .repair)
        recovery.failed(at: 10)
        p.failed = true
        #expect(recovery.next(p, active: false, healthy: false, at: 11.9) == .none)
        #expect(recovery.next(p, active: false, healthy: false, at: 12) == .start)
        recovery.failed(at: 12)
        #expect(recovery.next(p, active: false, healthy: false, at: 14) == .none)
        #expect(recovery.next(p, active: false, healthy: false, at: 16) == .start)
        recovery.failed(at: 16)
        #expect(recovery.next(p, active: false, healthy: false, at: 69) == .none)
        #expect(recovery.next(p, active: false, healthy: false, at: 70) == .start)
    }

    @Test func frequentInterruptionsCannotBypassCooldown() {
        var recovery = DriverRecovery()
        let p = eligible
        for t in [0.0, 3.0, 7.0] {
            #expect(recovery.next(p, active: true, healthy: false, at: t) == .repair)
            #expect(recovery.next(p, active: true, healthy: true, at: t + 1) == .none)
        }
        #expect(recovery.next(p, active: true, healthy: false, at: 13) == .coolDown)
    }

    @Test func retryRespectsPermissionPauseSleepDisconnectAndConflict() {
        for key in [\DriverPolicy.trusted, \.requested, \.awake, \.connected, \.conflict] {
            var recovery = DriverRecovery()
            var p = eligible
            recovery.failed(at: 0)
            p.failed = true
            p[keyPath: key].toggle()
            #expect(recovery.next(p, active: false, healthy: false, at: 2) == .stop)
            p.failed = false
            #expect(recovery.next(p, active: false, healthy: false, at: 72) == .none)
            p[keyPath: key].toggle()
            #expect(recovery.next(p, active: false, healthy: false, at: 73) == .start)
        }
    }

    @Test func automaticStartNeedsPermissionAndDevice() {
        var policy = DriverPolicy(preference: nil)
        #expect(policy.requested)
        #expect(!policy.canStart)
        policy.connected = true
        #expect(policy.state == .permissionRequired)
        policy.trusted = true
        #expect(policy.canStart)
        policy.awake = false
        #expect(!policy.canStart)
        policy.awake = true
        policy.conflict = true
        #expect(!policy.canStart)
        policy.conflict = false
        #expect(policy.canStart)
    }

    @Test func manualPauseSurvivesTemporaryConditions() {
        var policy = DriverPolicy(preference: false)
        policy.connected = true
        policy.trusted = true
        policy.awake = false
        policy.awake = true
        #expect(policy.state == .paused)
    }

    @Test(arguments: ["G4", "G5", "G6", "G7", "G8", "G9", "tiltL", "tiltR"])
    func quickPhysicalPressKeepsOneVisibleContact(id: String) {
        var feedback = ButtonFeedback()
        let first = feedback.button(id, down: true, at: 1, source: .receiver)
        let echo = feedback.button(id, down: true, at: 1.002, source: .window)
        let up = feedback.button(id, down: false, at: 1.01, source: .receiver)
        let late = feedback.button(id, down: true, at: 1.02, source: .hid)
        #expect(first.count == 1 && first[0].0 == id && first[0].1)
        #expect(echo.isEmpty && up.isEmpty && late.isEmpty)
        #expect(feedback.visible == [id])
        let expired = feedback.expire(at: 1.2)
        #expect(expired == [id])
        #expect(!feedback.needsTimer)
    }

    @Test func freshWindowEventDoesNotNeedHardwareConfirmation() {
        var feedback = ButtonFeedback()
        let down = feedback.button("G5", down: true, at: 0, source: .window)
        let up = feedback.button("G5", down: false, at: 0.5, source: .window)
        #expect(down.map { $0.1 } == [true])
        #expect(up.map { $0.1 } == [false])
    }
}
