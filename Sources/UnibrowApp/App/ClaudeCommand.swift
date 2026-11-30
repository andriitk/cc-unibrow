import Foundation
import UnibrowCore

/// The command-line verbs `connect`, `disconnect` and `status` (``ClaudeHooks/command(_:file:)``) with the app's own
/// rule in front of `connect`: on a Mac without Claude Code it writes nothing, like the menu's Connect
/// (``ClaudeSetup/mayConnect(claudeFound:)``). `disconnect` and `status` never look for Claude Code: Homebrew's
/// uninstall runs `disconnect`, and that must work whatever is installed.
enum ClaudeCommand {
    /// `connect` on a Mac without Claude Code. Its own code, so a script can tell it from a failed write (1) and from
    /// `status` answering "not connected" (3).
    static let claudeNotFoundCode: Int32 = 4
    static let claudeNotFoundMessage = "Claude Code was not found on this Mac. Nothing was changed."

    static let verbs: Set<String> = ["connect", "disconnect", "status"]

    /// Whether the arguments are one of the verbs (then the app does not start).
    static func isVerb(_ arguments: [String]) -> Bool {
        arguments.count == 2 && verbs.contains(arguments[1])
    }

    /// Runs the verb; `nil` when the arguments are not one. `isClaudeFound` is asked only for `connect`.
    static func run(
        _ arguments: [String], file: URL, isClaudeFound: @Sendable () async -> Bool
    ) async -> (code: Int32, message: String)? {
        guard isVerb(arguments) else { return nil }
        if arguments[1] == "connect" {
            let found = await isClaudeFound()
            guard ClaudeSetup.mayConnect(claudeFound: found) else {
                return (claudeNotFoundCode, claudeNotFoundMessage)
            }
        }
        return ClaudeHooks.command(arguments, file: file)
    }
}
