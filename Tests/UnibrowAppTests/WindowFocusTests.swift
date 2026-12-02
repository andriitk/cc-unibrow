import ApplicationServices
import Testing
@testable import UnibrowApp

/// Whether Exact Window Focus counts as allowed.
@Suite struct WindowFocusTests {
    /// macOS 27 keeps the flag at `false` in a running process after access is granted: a real call that succeeds
    /// says it is allowed.
    @Test func aStaleFlagIsOverruledByARealCallThatSucceeds() {
        #expect(WindowFocus.isTrusted(flag: false) { .success })
    }

    @Test(arguments: [AXError.apiDisabled, .cannotComplete, .noValue, .failure])
    func withoutAccessARealCallFailsAndItStaysOff(error: AXError) {
        #expect(!WindowFocus.isTrusted(flag: false) { error })
    }

    @Test func aFlagThatSaysYesNeedsNoCall() {
        var calls = 0
        let trusted = WindowFocus.isTrusted(flag: true) {
            calls += 1
            return .apiDisabled
        }
        #expect(trusted)
        #expect(calls == 0)
    }
}
