public import Foundation

/// The command's exit codes (docs/CLI.md).
public enum ExitCode {
    public static let success: Int32 = 0
    /// The action failed or was declined.
    public static let failure: Int32 = 1
    /// `status`: not connected to Claude Code.
    public static let notConnected: Int32 = 3
    /// `connect`: Claude Code was not found.
    public static let claudeNotFound: Int32 = 4
    /// Unibrow is not running and the command needs it.
    public static let notRunning: Int32 = 5
    /// `EX_USAGE`: wrong usage, or a question without a terminal and without `--yes`.
    public static let usage: Int32 = 64
    /// Ctrl-C.
    public static let interrupted: Int32 = 130
}

/// What Ctrl-C does while a command runs: the command registers how to leave a consistent state and what to say
/// about what was not done. One handler at a time; safe from any thread.
public final class CommandInterrupts: @unchecked Sendable {
    private let lock = NSLock()
    private var handler: (@Sendable () -> String?)?

    public init() {}

    /// `handler` undoes what the command started and returns what was not done, in a sentence; `nil` clears it.
    public func onInterrupt(_ handler: (@Sendable () -> String?)?) {
        lock.lock()
        defer { lock.unlock() }
        self.handler = handler
    }

    /// Runs the handler once and returns its sentence.
    public func fire() -> String? {
        lock.lock()
        let handler = handler
        self.handler = nil
        lock.unlock()
        return handler?()
    }
}

/// A command another build adds to `unibrow` (``CommandLineExtension``).
public struct ExtraCommand: Sendable {
    /// What a command gets when it runs.
    public struct Context: Sendable {
        /// The words after the command's name, without `--quiet`.
        public var arguments: [String]
        public var console: Console
        public var interrupts: CommandInterrupts
        public var environment: [String: String]
        /// The app this command belongs to; `nil` outside a bundle.
        public var appBundle: URL?

        public init(
            arguments: [String], console: Console, interrupts: CommandInterrupts, environment: [String: String],
            appBundle: URL?
        ) {
            self.arguments = arguments
            self.console = console
            self.interrupts = interrupts
            self.environment = environment
            self.appBundle = appBundle
        }
    }

    public var name: String
    /// The words after the name in the usage text (`[--yes]`); empty for none.
    public var synopsis: String
    /// One line for the usage text.
    public var help: String
    /// `false`: the command works but the usage text does not show it.
    public var isListed: Bool
    /// Runs the command and returns its exit code. Called off the main thread; it may block.
    public var run: @Sendable (Context) -> Int32

    public init(
        name: String, synopsis: String = "", help: String, isListed: Bool = true,
        run: @escaping @Sendable (Context) -> Int32
    ) {
        self.name = name
        self.synopsis = synopsis
        self.help = help
        self.isListed = isListed
        self.run = run
    }
}

/// What another build adds to `unibrow status`.
public struct ExtraStatus: Sendable, Equatable {
    public var sections: [ConsoleSection]
    /// What to run next, one line each.
    public var hints: [String]
    /// `true`: its part is not in order (`status` then exits with 1 unless an earlier code applies).
    public var isFailing: Bool

    public init(sections: [ConsoleSection], hints: [String] = [], isFailing: Bool = false) {
        self.sections = sections
        self.hints = hints
        self.isFailing = isFailing
    }
}

/// What another build of the app adds to the `unibrow` command. The build in this repository adds nothing
/// (``none``). Plain values and closures, so the command never builds the app's ``AppExtension`` to print a line.
public struct CommandLineExtension: Sendable {
    /// The extension's part of `unibrow uninstall`.
    public struct Uninstall: Sendable {
        /// What else is removed, one line each, for the question before anything happens.
        public var removes: [String]
        /// Flags of its own (`name` with the dashes) and what each means; passed on to
        /// ``AppExtension/uninstall(_:)`` when given.
        public var flags: [(name: String, help: String)]
        /// Whether it keeps something only the running app can remove. Then `uninstall` starts the app first.
        public var needsRunningApp: @Sendable () -> Bool

        public init(
            removes: [String], flags: [(name: String, help: String)] = [],
            needsRunningApp: @escaping @Sendable () -> Bool
        ) {
            self.removes = removes
            self.flags = flags
            self.needsRunningApp = needsRunningApp
        }
    }

    /// The heading of its commands in the usage text.
    public var title: String
    public var commands: [ExtraCommand]
    /// Lines for the usage text's examples (after the open core's own).
    public var examples: [String]
    /// Its part of `unibrow status`; `isAppRunning` says whether the app answered.
    public var status: (@Sendable (_ isAppRunning: Bool) -> ExtraStatus)?
    public var uninstall: Uninstall?
    /// `log` predicates of its own subsystems, joined with the app's by `OR` in `unibrow logs`.
    public var logPredicates: [String]
    /// `false`: `unibrow update` leaves installing to whoever built this copy (``AppExtension/installsUpdates``).
    public var installsUpdates: Bool

    public init(
        title: String = "", commands: [ExtraCommand] = [], examples: [String] = [],
        status: (@Sendable (_ isAppRunning: Bool) -> ExtraStatus)? = nil, uninstall: Uninstall? = nil,
        logPredicates: [String] = [], installsUpdates: Bool = true
    ) {
        self.title = title
        self.commands = commands
        self.examples = examples
        self.status = status
        self.uninstall = uninstall
        self.logPredicates = logPredicates
        self.installsUpdates = installsUpdates
    }

    public static let none = CommandLineExtension()
}
