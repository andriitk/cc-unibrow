import Testing
@testable import UnibrowApp

/// The plugin counts as installed under its name and under its name before 0.4.7, and only while it is enabled.
@Suite struct ClaudePluginTests {
    @Test func eitherNameCounts() {
        #expect(ClaudePlugin.isEnabled(inListJSON: #"[{"id":"unibrow@unibrow","enabled":true}]"#))
        #expect(ClaudePlugin.isEnabled(inListJSON: #"banner\n[{"id":"cc-unibrow@cc-unibrow"}]"#))
    }

    @Test func aDisabledOrOtherPluginDoesNot() {
        #expect(!ClaudePlugin.isEnabled(inListJSON: #"[{"id":"unibrow@unibrow","enabled":false}]"#))
        #expect(!ClaudePlugin.isEnabled(inListJSON: #"[{"id":"unibrow@elsewhere","enabled":true}]"#))
        #expect(!ClaudePlugin.isEnabled(inListJSON: "no list"))
    }
}
