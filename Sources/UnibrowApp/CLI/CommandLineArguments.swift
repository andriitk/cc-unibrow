import Foundation
import UnibrowCore

/// What the command line asks for, decided before anything starts: the app, the usage text, the version, or one
/// command (docs/CLI.md).
///
/// macOS and Xcode pass arguments of their own to an app (`-NSDocumentRevisionsDebugMode YES`, `-AppleLanguages
/// (en)`, `-psn_…`), so only what a person types is judged: a first word without a dash, `--help` and `--version`.
enum CommandLineArguments {
    /// One of the app's own commands, with what was typed after it.
    enum Command: Equatable {
        case status
        case connect
        case disconnect
        case start
        case quit
        /// `nil`: say whether the app starts at login.
        case autostart(Bool?)
        case update
        /// `flags`: the extension's own (``CommandLineExtension/Uninstall/flags``).
        case uninstall(yes: Bool, flags: Set<String>)
        /// `last`: `log show --last <last>`; `nil` follows the log.
        case logs(last: String?)
        case screen

        var name: String {
            switch self {
            case .status: "status"
            case .connect: "connect"
            case .disconnect: "disconnect"
            case .start: "start"
            case .quit: "quit"
            case .autostart: "autostart"
            case .update: "update"
            case .uninstall: "uninstall"
            case .logs: "logs"
            case .screen: "screen"
            }
        }
    }

    enum Request: Equatable {
        /// No command: start the app.
        case startApp
        case help
        case version
        /// A mistake: the sentence about it. The command prints it with a pointer to `unibrow help` and exits 64.
        case mistake(String)
        case run(Command, quiet: Bool)
        /// A command of the build's extension, with the words after its name.
        case extra(name: String, arguments: [String], quiet: Bool)
    }

    /// The app's own command names.
    static let names = [
        "status", "connect", "disconnect", "start", "quit", "autostart", "update", "uninstall", "logs", "screen",
    ]

    /// `arguments` as the process got them, the program's path first.
    static func request(_ arguments: [String], extension added: CommandLineExtension = .none) -> Request {
        guard let first = arguments.dropFirst().first else { return .startApp }
        switch first {
        case "help", "--help", "-h": return .help
        case "version", "--version": return .version
        default: break
        }
        // One of the command's own options typed first would otherwise start a second copy of the app.
        if ["--quiet", "-q", "--yes", "-y"].contains(first) {
            return .mistake("Put the command first: unibrow <command> \(first)")
        }
        // An argument the system or a debugger added: not ours to judge.
        if first.hasPrefix("-") { return .startApp }

        var rest = Array(arguments.dropFirst(2))
        let quiet = rest.contains("--quiet") || rest.contains("-q")
        rest.removeAll { $0 == "--quiet" || $0 == "-q" }

        if added.commands.contains(where: { $0.name == first }) {
            return .extra(name: first, arguments: rest, quiet: quiet)
        }
        guard names.contains(first) else { return .mistake("Unknown command: \(printable(first))") }

        func plain(_ command: Command) -> Request {
            rest.isEmpty ? .run(command, quiet: quiet) : .mistake(unexpected(rest[0], after: first))
        }
        switch first {
        case "status": return plain(.status)
        case "connect": return plain(.connect)
        case "disconnect": return plain(.disconnect)
        case "start": return plain(.start)
        case "quit": return plain(.quit)
        case "update": return plain(.update)
        case "screen": return plain(.screen)
        case "autostart":
            switch rest {
            case []: return .run(.autostart(nil), quiet: quiet)
            case ["on"]: return .run(.autostart(true), quiet: quiet)
            case ["off"]: return .run(.autostart(false), quiet: quiet)
            default: return .mistake("autostart takes on or off, or nothing to say whether it is on.")
            }
        case "uninstall":
            let known = Set((added.uninstall?.flags ?? []).map(\.name))
            var yes = false
            var flags: Set<String> = []
            for word in rest {
                if word == "--yes" || word == "-y" {
                    yes = true
                } else if known.contains(word) {
                    flags.insert(word)
                } else {
                    return .mistake(unexpected(word, after: first))
                }
            }
            return .run(.uninstall(yes: yes, flags: flags), quiet: quiet)
        case "logs":
            if rest.isEmpty { return .run(.logs(last: nil), quiet: quiet) }
            guard rest.count == 2, rest[0] == "--last", isLogSpan(rest[1]) else {
                return .mistake("logs takes --last and a time span such as 10m, 2h or 1d, or nothing to follow the log.")
            }
            return .run(.logs(last: rest[1]), quiet: quiet)
        default:
            return .mistake("Unknown command: \(printable(first))")
        }
    }

    /// `30s`, `10m`, `2h`, `1d`: what `log show --last` takes. Nothing else reaches the `log` tool.
    static func isLogSpan(_ word: String) -> Bool {
        guard let unit = word.last, "smhd".contains(unit), word.count >= 2, word.count <= 6 else { return false }
        return word.dropLast().allSatisfy { $0.isASCII && $0.isNumber }
    }

    private static func unexpected(_ word: String, after command: String) -> String {
        "\(command) does not take \(printable(word))."
    }

    /// What was typed, safe to print back: one line, no control characters, capped.
    static func printable(_ word: String) -> String {
        String(word.unicodeScalars.filter { !$0.properties.isDefaultIgnorableCodePoint && $0.value >= 0x20 && $0.value != 0x7F }
            .prefix(40).map(Character.init))
    }

    // MARK: - Usage

    private static let own: [(group: String, lines: [(String, String)])] = [
        (
            "App",
            [
                ("status", "Show what runs, what is connected and what needs action"),
                ("start", "Start Unibrow"),
                ("quit", "Quit Unibrow and wait until it has stopped"),
                ("autostart [on|off]", "Start Unibrow at login; without a word, say whether it does"),
                ("update", "Install the latest release; restarts Unibrow if it was running"),
                ("uninstall [--yes]", "Remove Unibrow and everything it keeps (asks first)"),
                ("logs [--last 10m]", "Follow Unibrow's log, or show the last minutes of it"),
                ("version", "Print the version"),
                ("help", "Print this text"),
            ]
        ),
        (
            "Claude Code",
            [
                ("connect", "Connect Unibrow to Claude Code (adds its hooks to Claude Code's settings)"),
                ("disconnect", "Disconnect Unibrow from Claude Code (removes its hooks)"),
            ]
        ),
    ]

    /// The usage text: grouped commands with one line each, options, the path from nothing to a working setup, and
    /// the exit codes. One text for every build; an extension's commands are a group of their own.
    static func usage(extension added: CommandLineExtension = .none) -> String {
        var groups = own
        let listed = added.commands.filter(\.isListed)
        if !listed.isEmpty {
            groups.append(
                (added.title, listed.map { ($0.synopsis.isEmpty ? $0.name : "\($0.name) \($0.synopsis)", $0.help) }))
        }
        var options = [
            ("--quiet, -q", "Only the final line and problems"),
            ("--yes, -y", "Answer yes to the command's question"),
        ]
        options += (added.uninstall?.flags ?? []).map { ($0.name, $0.help) }
        let examples =
            [
                ("brew install --cask andriitk/unibrow/unibrow", "install; puts unibrow in PATH"),
                ("unibrow start", "start the app"),
                ("unibrow connect", "connect it to Claude Code"),
                ("unibrow autostart on", "start it at login from now on"),
            ] + added.examples.map { line in
                let parts = line.split(separator: "#", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                return (parts[0], parts.count > 1 ? parts[1] : "")
            } + [("unibrow status", "see that everything is in order")]

        let width = (groups.flatMap(\.lines) + options).map(\.0.count).max() ?? 0
        let exampleWidth = examples.map(\.0.count).max() ?? 0
        func row(_ pair: (String, String), _ width: Int, comment: Bool = false) -> String {
            guard !pair.1.isEmpty else { return "  \(pair.0)" }
            return "  \(pair.0.padding(toLength: width, withPad: " ", startingAt: 0))  \(comment ? "# " : "")\(pair.1)"
        }
        var text = """
            Usage: unibrow <command> [--quiet]

            Unibrow from a terminal: for scripts, and for a macOS host without a display.

            """
        for group in groups {
            text += "\n\(group.group)\n" + group.lines.map { row($0, width) }.joined(separator: "\n") + "\n"
        }
        text += "\nOptions\n" + options.map { row($0, width) }.joined(separator: "\n") + "\n"
        text += "\nFrom nothing to a working setup\n"
        text += examples.map { row($0, exampleWidth, comment: true) }.joined(separator: "\n") + "\n"
        text += """

            Exit codes
              0 done · 1 failed or declined · 3 not connected to Claude Code (status)
              4 Claude Code was not found (connect) · 5 Unibrow is not running
              64 wrong usage, or a question without a terminal · 130 Ctrl-C
            """
        return text
    }
}
