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

/// What the command line asks for before anything starts: the app, the usage text, or the version.
///
/// A word that is not a known verb used to start a second copy of the app (`Unibrow --help` did). macOS and Xcode
/// pass arguments of their own to an app (`-NSDocumentRevisionsDebugMode YES`, `-AppleLanguages (en)`, `-psn_…`), so
/// only what a person types is judged: `help`, `version` and their flags, and a first word without a dash.
enum LaunchArguments {
    enum Request: Equatable {
        /// Start the app, or run one of the verbs the launcher knows.
        case proceed
        /// Print ``usage`` and exit with `code`.
        case usage(code: Int32)
        /// Print the version and exit.
        case version
    }

    /// Verbs that do one thing and exit (the launcher runs them).
    static let verbs: Set<String> = ClaudeCommand.verbs.union(["update", "screen"])

    /// `EX_USAGE`: the command was used wrongly.
    static let usageError: Int32 = 64

    static let usage = """
        Usage: Unibrow [command]

          (no command)  start Unibrow
          connect       connect Unibrow to Claude Code
          disconnect    disconnect Unibrow from Claude Code
          status        say whether Unibrow is connected to Claude Code
          update        install the latest release
          screen        describe this Mac's screens and notch
          version       print the version
          help          print this text
        """

    /// `arguments` as the process got them, the program's path first.
    static func request(_ arguments: [String]) -> Request {
        guard let first = arguments.dropFirst().first else { return .proceed }
        switch first {
        case "help", "--help", "-h": return .usage(code: 0)
        case "version", "--version": return .version
        default: break
        }
        // An argument the system or a debugger added: not ours to judge.
        if first.hasPrefix("-") { return .proceed }
        guard verbs.contains(first), arguments.count == 2 else { return .usage(code: usageError) }
        return .proceed
    }
}
