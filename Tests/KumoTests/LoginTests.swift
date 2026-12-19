import AtlasCore
import Testing

struct LoginTests {
    @Test func onlyChangeAnActualDifference() {
        #expect(LoginPolicy(.off).action(enable: true) == .register)
        #expect(LoginPolicy(.enabled).action(enable: false) == .unregister)
        #expect(LoginPolicy(.enabled).action(enable: true) == .none)
        #expect(LoginPolicy(.off).action(enable: false) == .none)
    }

    @Test func approvalAndOtherCopiesDoNotCreateDuplicateItems() {
        #expect(LoginPolicy(.approval).action(enable: true) == .openSettings)
        for state in [LoginPolicy.State.otherCopy, .unavailable] {
            #expect(LoginPolicy(state).action(enable: true) == .none)
            #expect(LoginPolicy(state).action(enable: false) == .none)
        }
    }

    @Test func retryAfterRemovalUsesTheSystemResult() {
        let stale = LoginPolicy(.missing, requested: true)
        #expect(!stale.enabled)
        #expect(stale.action(enable: true) == .register)
        #expect(!LoginPolicy(.approval, requested: true).enabled)
        #expect(LoginPolicy(.off, requested: true).failed)
        #expect(LoginPolicy(.enabled, requested: true).enabled)
        #expect(!LoginPolicy(.enabled, requested: true).failed)
        let failedRemoval = LoginPolicy(.enabled, requested: false)
        #expect(failedRemoval.enabled && failedRemoval.failed)
    }
}
