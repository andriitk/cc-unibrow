import Foundation
import Testing
@testable import UnibrowApp

/// What the app offers about Claude Code in every state it can find a Mac in.
@Suite("Claude Code setup")
struct ClaudeSetupTests {
    private let fresh = ClaudeSetup.Shown()

    @Test func aMacWithClaudeCodeGetsTheConnectOfferOnce() {
        #expect(ClaudeSetup.offer(status: .notInstalled, hooksConnected: false, shown: fresh) == .connect)
        let shown = ClaudeSetup.Shown(connectOffer: true)
        #expect(ClaudeSetup.offer(status: .notInstalled, hooksConnected: false, shown: shown) == .none)
        // Dismissed: the menu keeps Connect.
        #expect(ClaudeSetup.menu(status: .notInstalled, hooksConnected: false) == .notConnected)
        #expect(ClaudeSetup.mayConnect(status: .notInstalled))
    }

    @Test func aMacWithoutClaudeCodeGetsANoteOnceAndNothingIsWritten() {
        #expect(ClaudeSetup.offer(status: .claudeMissing, hooksConnected: false, shown: fresh) == .claudeNotFound)
        let shown = ClaudeSetup.Shown(claudeNotFound: true)
        #expect(ClaudeSetup.offer(status: .claudeMissing, hooksConnected: false, shown: shown) == .none)
        #expect(ClaudeSetup.menu(status: .claudeMissing, hooksConnected: false) == .claudeNotFound)
        #expect(!ClaudeSetup.mayConnect(status: .claudeMissing))
    }

    /// Missing, then installed: the note was shown, the connect offer was not, so it follows.
    @Test func whenClaudeCodeAppearsTheConnectOfferFollows() {
        let shown = ClaudeSetup.Shown(claudeNotFound: true)
        #expect(ClaudeSetup.shouldCheckAgain(status: .claudeMissing, hooksConnected: false))
        #expect(ClaudeSetup.offer(status: .notInstalled, hooksConnected: false, shown: shown) == .connect)
        #expect(ClaudeSetup.menu(status: .notInstalled, hooksConnected: false) == .notConnected)
        #expect(!ClaudeSetup.shouldCheckAgain(status: .notInstalled, hooksConnected: false))
    }

    /// The hooks are in the settings but `claude` is not on the PATH the app sees: a working setup is left alone,
    /// with nothing alarming said.
    @Test(arguments: [ClaudePlugin.Status.claudeMissing, .unknown, .notInstalled])
    func connectedHooksAreLeftAloneWhateverTheCheckSays(status: ClaudePlugin.Status) {
        #expect(ClaudeSetup.offer(status: status, hooksConnected: true, shown: fresh) == .none)
        #expect(ClaudeSetup.menu(status: status, hooksConnected: true) == .connectedByApp)
        #expect(!ClaudeSetup.shouldCheckAgain(status: status, hooksConnected: true))
    }

    /// The CLI did not answer in time: no offer and no note, and the next opening of the menu asks again.
    @Test func whenTheCheckCouldNotTellNothingIsClaimed() {
        #expect(ClaudeSetup.offer(status: .unknown, hooksConnected: false, shown: fresh) == .none)
        #expect(ClaudeSetup.menu(status: .unknown, hooksConnected: false) == .nothingToOffer)
        #expect(ClaudeSetup.shouldCheckAgain(status: .unknown, hooksConnected: false))
    }

    /// Hooks already arrive (a copy of the retired plugin): nothing to offer, nothing to check again.
    @Test func hooksThatAlreadyArriveNeedNoOffer() {
        #expect(ClaudeSetup.offer(status: .installed, hooksConnected: false, shown: fresh) == .none)
        #expect(ClaudeSetup.menu(status: .installed, hooksConnected: false) == .nothingToOffer)
        #expect(!ClaudeSetup.shouldCheckAgain(status: .installed, hooksConnected: false))
    }

    @MainActor @Test func theMenuSaysPlainlyThatClaudeCodeWasNotFoundAndOffersNoConnect() {
        var state = MenuStates.plain
        state.claude = .claudeNotFound
        let items = StatusMenu.items(for: state)
        #expect(items.contains(.text("⚠︎ Claude Code was not found on this Mac")))
        #expect(items.contains(.text("Unibrow needs Claude Code to work")))
        #expect(!items.contains(.button(.connectClaude, title: "Connect Claude Code")))
        state.claude = .notConnected
        #expect(StatusMenu.items(for: state).contains(.button(.connectClaude, title: "Connect Claude Code")))
    }

    /// The note is shown once, but the notice cannot be missed: the menu's lines come from what the check finds at
    /// every launch, not from whether the note was shown, and go when Claude Code is found.
    @MainActor @Test func theMenuLinesStayForAsLongAsClaudeCodeIsMissing() {
        let alreadyTold = ClaudeSetup.Shown(connectOffer: false, claudeNotFound: true)
        // A later launch, still without Claude Code: no dialog again, the lines are there.
        #expect(ClaudeSetup.offer(status: .claudeMissing, hooksConnected: false, shown: alreadyTold) == .none)
        var state = MenuStates.plain
        state.claude = ClaudeSetup.menu(status: .claudeMissing, hooksConnected: false)
        let missing = StatusMenu.items(for: state)
        #expect(missing.contains(.text("⚠︎ Claude Code was not found on this Mac")))
        #expect(missing.contains(.text("Unibrow needs Claude Code to work")))
        // Found: the lines are gone and Connect is offered.
        state.claude = ClaudeSetup.menu(status: .notInstalled, hooksConnected: false)
        let found = StatusMenu.items(for: state)
        #expect(!found.contains(.text("⚠︎ Claude Code was not found on this Mac")))
        #expect(!found.contains(.text("Unibrow needs Claude Code to work")))
        #expect(found.contains(.button(.connectClaude, title: "Connect Claude Code")))
    }

    // MARK: The CLI's answer

    @Test func theExitCodeSaysWhetherClaudeCodeIsThere() {
        #expect(ClaudePlugin.status(exitCode: 127, output: "") == .claudeMissing)
        #expect(ClaudePlugin.status(exitCode: 0, output: "[]") == .notInstalled)
        #expect(ClaudePlugin.status(exitCode: 0, output: #"[{"id":"cc-unibrow@cc-unibrow"}]"#) == .installed)
        #expect(ClaudePlugin.status(exitCode: 1, output: "") == .unknown)
        #expect(ClaudePlugin.status(exitCode: nil, output: "") == .unknown) // timed out, or the shell did not start
    }

    /// `claude` reached only through an alias of interactive shells is still Claude Code on this Mac.
    @Test func aCopyOutsideThePathCounts() {
        let home = URL(filePath: "/Users/sam")
        #expect(ClaudePlugin.knownExecutables(home: home) == [
            "/Users/sam/.local/bin/claude", "/Users/sam/.claude/local/claude",
        ])
        #expect(ClaudePlugin.installedExecutable(home: home) { $0.hasSuffix("/.claude/local/claude") }
            == "/Users/sam/.claude/local/claude")
        #expect(ClaudePlugin.installedExecutable(home: home) { _ in false } == nil)
        #expect(ClaudePlugin.quoted("/Users/o'neil/.local/bin/claude") == #"'/Users/o'\''neil/.local/bin/claude'"#)
    }
}
