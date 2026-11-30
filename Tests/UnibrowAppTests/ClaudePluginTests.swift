import Testing
@testable import UnibrowApp

/// What the app believes about the Claude Code plugin: from the CLI's list, and from hook events when the CLI could
/// not tell.
@Suite struct ClaudePluginTests {
    @Test func theListSaysWhetherThePluginIsOn() {
        #expect(ClaudePlugin.isEnabled(inListJSON: #"banner\n[{"id":"cc-unibrow@cc-unibrow"}]"#))
        #expect(ClaudePlugin.isEnabled(inListJSON: #"[{"id":"cc-unibrow@cc-unibrow","enabled":true}]"#))
        #expect(!ClaudePlugin.isEnabled(inListJSON: #"[{"id":"cc-unibrow@cc-unibrow","enabled":false}]"#))
        #expect(!ClaudePlugin.isEnabled(inListJSON: #"[{"id":"other@cc-unibrow","enabled":true}]"#))
        #expect(!ClaudePlugin.isEnabled(inListJSON: "no list"))
    }

    /// The plugin was removed while sessions that loaded it still run: their hooks keep arriving, and Connect must
    /// stay on offer.
    @Test func hooksFromOldSessionsDoNotBringARemovedPluginBack() {
        #expect(ClaudePlugin.afterHookEvent(.notInstalled, hooksConnected: false) == .notInstalled)
    }

    @Test func aHookEventSettlesWhatTheCLICouldNotTell() {
        #expect(ClaudePlugin.afterHookEvent(.unknown, hooksConnected: false) == .installed)
        #expect(ClaudePlugin.afterHookEvent(.claudeMissing, hooksConnected: false) == .installed)
        #expect(ClaudePlugin.afterHookEvent(.installed, hooksConnected: false) == .installed)
    }

    /// With the app's own hooks connected, events are the app's and say nothing about the plugin.
    @Test func eventsThroughTheAppsOwnHooksSayNothing() {
        #expect(ClaudePlugin.afterHookEvent(.unknown, hooksConnected: true) == .unknown)
        #expect(ClaudePlugin.afterHookEvent(.notInstalled, hooksConnected: true) == .notInstalled)
    }
}
