/// What the app offers about Claude Code, decided from what it knows: whether the `claude` command exists
/// (``ClaudePlugin/Status``) and whether the app's hooks are in Claude Code's settings. Pure, so every case is
/// tested.
///
/// The rule: a Mac without Claude Code gets nothing written and no offer to connect, only a plain note. A setup that
/// already works is never disturbed: connected hooks stay, whatever the check says.
enum ClaudeSetup {
    /// What the app shows by itself, without a click.
    enum Offer: Equatable {
        case none
        /// The first-run offer to connect.
        case connect
        /// The note that Claude Code was not found.
        case claudeNotFound
    }

    /// What was already shown; each offer is made once.
    struct Shown: Equatable {
        var connectOffer = false
        var claudeNotFound = false
    }

    static func offer(status: ClaudePlugin.Status, hooksConnected: Bool, shown: Shown) -> Offer {
        // Connected: the hooks are there and may well work (the check sees only the login shell's PATH).
        guard !hooksConnected else { return .none }
        switch status {
        case .unknown, .installed: return .none
        case .notInstalled: return shown.connectOffer ? .none : .connect
        case .claudeMissing: return shown.claudeNotFound ? .none : .claudeNotFound
        }
    }

    /// The menu's lines about Claude Code.
    static func menu(status: ClaudePlugin.Status, hooksConnected: Bool) -> StatusMenu.MenuState.Claude {
        if hooksConnected { return .connectedByApp }
        switch status {
        case .unknown, .installed: return .nothingToOffer
        case .notInstalled: return .notConnected
        case .claudeMissing: return .claudeNotFound
        }
    }

    /// Whether Connect may write Claude Code's settings. Not without Claude Code: the file and its folder would be
    /// created for nothing. The one rule for the menu's Connect, the first-run offer and `Unibrow connect`.
    static func mayConnect(claudeFound: Bool) -> Bool {
        claudeFound
    }

    /// The same rule from what the app's check found. "Could not tell" counts as found: it is not known to be
    /// missing.
    static func mayConnect(status: ClaudePlugin.Status) -> Bool {
        mayConnect(claudeFound: status != .claudeMissing)
    }

    /// Whether to look for Claude Code again (at launch, and when the menu opens): only while the app could not
    /// find it or could not tell, and nothing is connected. A settled answer is not asked again.
    static func shouldCheckAgain(status: ClaudePlugin.Status, hooksConnected: Bool) -> Bool {
        guard !hooksConnected else { return false }
        return status == .claudeMissing || status == .unknown
    }
}
