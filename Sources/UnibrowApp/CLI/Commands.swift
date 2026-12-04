import Foundation
import UnibrowCore

/// The `unibrow` command's own commands (docs/CLI.md). Each returns its exit code and prints through the context's
/// ``Console``; everything outside the process goes through ``CommandContext``, so every flow runs in a test.
enum Commands {
    static func run(_ command: CommandLineArguments.Command, in context: CommandContext) async -> Int32 {
        switch command {
        case .status: await status(context)
        case .connect: await connect(context)
        case .disconnect: disconnect(context)
        case .start: start(context)
        case .quit: quit(context)
        case .autostart(let wanted): autostart(wanted, context)
        case .update: await update(context)
        case .uninstall(let yes, let flags): uninstall(yes: yes, flags: flags, context)
        case .logs(let last): logs(last: last, context)
        case .screen: await screen(context)
        }
    }

    static let startHint = "Unibrow is not running: run `unibrow start`"
    static let olderHint = "The running Unibrow is older than this command: run `unibrow quit`, then `unibrow start`"

    /// The copy from before the `unibrow` command that runs, if any (it does not answer on the socket).
    static func olderCopy(_ context: CommandContext) -> Int32? { context.system.olderCopies().first }

    /// Quits a copy from before the command the way AppKit quits an app (it stops what it runs first) and waits
    /// until it is gone; bounded. Returns what went wrong.
    static func bringDownOlder(_ processID: Int32, _ context: CommandContext) -> String? {
        context.console.begin("Quitting the running Unibrow (a version from before the unibrow command)")
        context.interrupts.onInterrupt { "Unibrow was asked to quit and may still be stopping." }
        defer { context.interrupts.onInterrupt(nil) }
        guard context.system.terminate(processID) else {
            return "The running Unibrow (process \(processID)) could not be asked to quit from here. "
                + "Quit it from its menu, then run this again."
        }
        let deadline = ContinuousClock.now + context.quitTimeout
        while context.system.isAlive(processID) || context.system.olderCopies().contains(processID) {
            guard ContinuousClock.now < deadline else {
                return "The running Unibrow (process \(processID)) did not stop in "
                    + "\(context.quitTimeout.components.seconds) seconds. It was not killed."
            }
            context.system.sleep(context.pollInterval)
        }
        return nil
    }

    // MARK: - status

    static func status(_ context: CommandContext) async -> Int32 {
        let console = context.console
        var app: AppControl.Status?
        var reachProblem: String?
        do throws(AppControlError) {
            app = try context.control.statusIfRunning()
        } catch {
            reachProblem = error.text
        }
        let older = app == nil && reachProblem == nil ? context.system.olderCopies().first : nil
        let isRunning = app != nil
        let version = context.bundle.version ?? app?.appVersion
        let connected = ClaudeHooks.isConnected(file: context.settingsFile)
        var hints: [String] = []
        var failing = false

        var unibrow = [
            older != nil
                ? ConsoleRow("State", "running, a version from before the unibrow command", mark: .waiting)
                : ConsoleRow("State", isRunning ? "running" : "not running", mark: isRunning ? .done : .failed)
        ]
        if let installed = context.bundle.version, let running = app?.appVersion, installed != running {
            // Installed over a running copy that has not restarted yet.
            unibrow.append(ConsoleRow("Version", "\(installed) installed, \(running) running", mark: .waiting))
            hints.append("Unibrow \(running) still runs: run `unibrow quit`, then `unibrow start`")
        } else {
            unibrow.append(ConsoleRow("Version", version ?? "unknown (not an app bundle)"))
        }
        if let app {
            unibrow.append(ConsoleRow("Start at login", app.startsAtLogin ? "on" : "off"))
        } else if older != nil {
            unibrow.append(ConsoleRow("Start at login", "unknown: the running Unibrow cannot be asked"))
            hints.append(Self.olderHint)
            failing = true
        } else {
            unibrow.append(ConsoleRow("Start at login", "unknown while Unibrow is not running"))
            hints.append(Self.startHint)
        }
        if let reachProblem {
            unibrow.append(ConsoleRow("Control", reachProblem, mark: .failed))
            failing = true
        }

        var claude = [
            ConsoleRow(
                "Connection", connected ? "connected" : "not connected", mark: connected ? .done : .failed),
            ConsoleRow("Settings file", context.shown(context.settingsFile)),
        ]
        if !connected {
            let found = await context.system.isClaudeFound()
            claude.append(
                ConsoleRow(
                    "Claude Code", found ? "found on this macOS host" : "not found on this macOS host",
                    mark: found ? .done : .failed))
            hints.insert(
                found
                    ? "Not connected to Claude Code: run `unibrow connect`"
                    : "Claude Code was not found: install it, run `claude` once, then `unibrow connect`", at: 0)
        }

        var updates: [ConsoleRow] = []
        if let app {
            if let newer = app.availableUpdate {
                updates.append(ConsoleRow("Latest release", "\(newer) is available", mark: .waiting))
                hints.append(
                    app.installsUpdates && context.added.installsUpdates
                        ? "Unibrow \(newer) is available: run `unibrow update`"
                        : "Unibrow \(newer) is available; this build does not install updates itself")
            } else if let checked = app.lastUpdateCheck {
                updates.append(ConsoleRow("Latest release", "up to date", mark: .done))
                updates.append(ConsoleRow("Last check", Self.day(checked)))
            } else {
                updates.append(ConsoleRow("Latest release", "not checked yet"))
            }
        } else {
            updates.append(
                ConsoleRow(
                    "Latest release",
                    older != nil ? "unknown: the running Unibrow cannot be asked" : "not checked while Unibrow is not running"))
        }

        let screens = app?.screens ?? context.system.screens()
        let host = [
            ConsoleRow("Name", context.system.hostName()),
            ConsoleRow("Screens", screens.isEmpty ? "no display" : screens.joined(separator: ", ")),
        ]

        var sections = [ConsoleSection("Unibrow", rows: unibrow), ConsoleSection("Claude Code", rows: claude)]
        if let added = context.added.status?(isRunning) {
            sections += added.sections
            hints += added.hints
            failing = failing || added.isFailing
        }
        sections += [ConsoleSection("Updates", rows: updates), ConsoleSection("This macOS host", rows: host)]

        if !console.isQuiet {
            console.sections(sections)
            if !hints.isEmpty { console.say() }
        }
        for hint in hints { console.hint(hint) }
        if !connected { return ExitCode.notConnected }
        if !isRunning, reachProblem == nil, older == nil { return ExitCode.notRunning }
        return failing ? ExitCode.failure : ExitCode.success
    }

    private static func day(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }

    // MARK: - connect, disconnect

    static let claudeNotFoundMessage = "Claude Code was not found on this macOS host. Nothing was changed."

    /// On a host without Claude Code it writes nothing, like the menu's Connect (``ClaudeSetup``).
    static func connect(_ context: CommandContext) async -> Int32 {
        let console = context.console
        let file = context.shown(context.settingsFile)
        console.begin("Looking for Claude Code")
        guard ClaudeSetup.mayConnect(claudeFound: await context.system.isClaudeFound()) else {
            console.problem(claudeNotFoundMessage)
            console.advice("Install Claude Code, run `claude` once, then run `unibrow connect` again.")
            return ExitCode.claudeNotFound
        }
        if ClaudeHooks.isConnected(file: context.settingsFile) {
            console.finish("Already connected to Claude Code: Unibrow's hooks are in \(file). Nothing changed.", mark: .skipped)
            return ExitCode.success
        }
        console.begin("Adding Unibrow's hooks to \(file)")
        if let problem = ClaudeHooks.connect(file: context.settingsFile) {
            console.problem(text(of: problem, context))
            return ExitCode.failure
        }
        tellApp(context)
        let backup = context.settingsFile.resolvingSymlinksInPath().deletingLastPathComponent()
            .appending(path: "settings.json.before-unibrow")
        if FileManager.default.fileExists(atPath: backup.path(percentEncoded: false)) {
            console.mark(.fact, "Your settings from before are kept in \(context.shown(backup)).")
        }
        console.finish("Connected to Claude Code: Unibrow's hooks are in \(file).")
        return ExitCode.success
    }

    /// Never looks for Claude Code and never asks: Homebrew's uninstall runs it, whatever is installed.
    static func disconnect(_ context: CommandContext) -> Int32 {
        let console = context.console
        let file = context.shown(context.settingsFile)
        guard ClaudeHooks.isConnected(file: context.settingsFile) else {
            console.finish("Not connected to Claude Code: no hooks of Unibrow in \(file). Nothing changed.", mark: .skipped)
            return ExitCode.success
        }
        console.begin("Removing Unibrow's hooks from \(file)")
        if let problem = ClaudeHooks.disconnect(file: context.settingsFile) {
            console.problem(text(of: problem, context))
            return ExitCode.failure
        }
        tellApp(context)
        console.finish("Disconnected from Claude Code: Unibrow's hooks are out of \(file).")
        return ExitCode.success
    }

    /// The problem with the file it happened to named: the one this command acts on, not always `~/.claude`.
    static func text(of problem: ClaudeHooks.Problem, _ context: CommandContext) -> String {
        let file = context.shown(context.settingsFile)
        switch problem {
        case .claudeMissing:
            return "The folder \(context.shown(context.settingsFile.deletingLastPathComponent())) does not exist: "
                + "Claude Code has not run on this macOS host. Run `claude` once, then connect."
        case .unreadableSettings: return "\(file) could not be read as settings, so it was left untouched."
        case .cannotWrite(let reason): return "Could not write \(file): \(reason)"
        }
    }

    /// A running app reads the settings again, so its menu says what is true now. Not running is fine.
    private static func tellApp(_ context: CommandContext) {
        _ = try? context.control.send(AppControl.Request(.refresh), timeout: .seconds(3))
    }

    // MARK: - start, quit

    static func start(_ context: CommandContext) -> Int32 {
        let console = context.console
        if let app = try? context.control.statusIfRunning() {
            console.finish("Unibrow\(versionWord(app.appVersion)) is already running. Nothing changed.", mark: .skipped)
            return ExitCode.success
        }
        if olderCopy(context) != nil {
            // `open` would only bring the old copy forward.
            console.problem("A Unibrow from before the unibrow command is running, so this one cannot start.")
            console.hint("Run `unibrow quit`, then `unibrow start`")
            return ExitCode.failure
        }
        switch bringUp(context) {
        case .running(let app):
            console.finish("Unibrow\(versionWord(app.appVersion)) is running.")
            return ExitCode.success
        case .failed(let problem, let advice):
            console.problem(problem)
            if let advice { console.advice(advice) }
            return ExitCode.failure
        }
    }

    enum BringUp {
        case running(AppControl.Status)
        case failed(String, advice: String?)
    }

    /// Starts the app and waits until it answers; bounded by ``CommandContext/startTimeout``.
    static func bringUp(_ context: CommandContext) -> BringUp {
        guard let bundle = context.bundle.url else {
            return .failed(
                "This copy of Unibrow is not an app bundle, so it cannot be started from here.",
                advice: "Run the unibrow command of an installed Unibrow.app.")
        }
        context.console.begin("Starting Unibrow")
        context.interrupts.onInterrupt {
            "Unibrow may still be starting. `unibrow status` says whether it runs."
        }
        defer { context.interrupts.onInterrupt(nil) }
        if let reason = context.system.open(bundle) {
            return .failed(
                "Unibrow could not be started: \(reason)",
                advice: "Starting the app needs this user to be logged in at the macOS host (a screen, Screen "
                    + "Sharing or automatic login).")
        }
        let deadline = ContinuousClock.now + context.startTimeout
        while true {
            if let app = try? context.control.statusIfRunning() { return .running(app) }
            guard ContinuousClock.now < deadline else {
                return .failed(
                    "Unibrow did not come up in \(context.startTimeout.components.seconds) seconds.",
                    advice: "`unibrow logs --last 2m` shows what it said.")
            }
            context.system.sleep(context.pollInterval)
        }
    }

    static func quit(_ context: CommandContext) -> Int32 {
        let console = context.console
        let app: AppControl.Status?
        do throws(AppControlError) {
            app = try context.control.statusIfRunning()
        } catch {
            console.problem(error.text)
            return ExitCode.failure
        }
        guard let app else {
            if let older = olderCopy(context) {
                if let problem = bringDownOlder(older, context) {
                    console.problem(problem)
                    return ExitCode.failure
                }
                console.finish("Unibrow has quit.")
                return ExitCode.success
            }
            console.finish("Unibrow is not running. Nothing changed.", mark: .skipped)
            return ExitCode.success
        }
        if let problem = bringDown(app, context) {
            console.problem(problem)
            return ExitCode.failure
        }
        console.finish("Unibrow has quit.")
        return ExitCode.success
    }

    /// Asks the running app to quit the way its menu does (it stops what it runs first) and waits until its process
    /// is gone; bounded by ``CommandContext/quitTimeout``. Never kills. Returns what went wrong.
    static func bringDown(_ app: AppControl.Status, _ context: CommandContext) -> String? {
        context.console.begin("Quitting Unibrow")
        context.interrupts.onInterrupt { "Unibrow was asked to quit and may still be stopping." }
        defer { context.interrupts.onInterrupt(nil) }
        do throws(AppControlError) {
            _ = try context.control.send(AppControl.Request(.quit))
        } catch {
            // Gone between the two requests: that is what was asked for.
            if error != .notRunning { return error.text }
        }
        context.console.progress("waiting for it to stop")
        return waitUntilGone(app, context)
            ? nil
            : "Unibrow did not stop in \(context.quitTimeout.components.seconds) seconds. It was not killed; "
                + "`unibrow status` says whether it still runs."
    }

    private static func waitUntilGone(_ app: AppControl.Status, _ context: CommandContext) -> Bool {
        let deadline = ContinuousClock.now + context.quitTimeout
        while true {
            let socketGone: Bool
            do throws(AppControlError) {
                socketGone = try context.control.statusIfRunning() == nil
            } catch {
                socketGone = false
            }
            let processGone = app.processID.map { !context.system.isAlive($0) } ?? true
            if socketGone, processGone { return true }
            guard ContinuousClock.now < deadline else { return false }
            context.system.sleep(context.pollInterval)
        }
    }

    private static func versionWord(_ version: String?) -> String { version.map { " \($0)" } ?? "" }

    // MARK: - autostart

    static func autostart(_ wanted: Bool?, _ context: CommandContext) -> Int32 {
        let console = context.console
        let app: AppControl.Status?
        do throws(AppControlError) {
            app = try context.control.statusIfRunning()
        } catch {
            console.problem(error.text)
            return ExitCode.failure
        }
        guard let app else {
            if olderCopy(context) != nil {
                console.problem("The running Unibrow is older than this command and cannot be asked about its login item.")
                console.hint(Self.olderHint)
                return ExitCode.failure
            }
            console.problem("Unibrow is not running, and only the running app can read or change its login item.")
            console.hint(startHint)
            return ExitCode.notRunning
        }
        guard let wanted else {
            console.finish(
                app.startsAtLogin ? "Unibrow starts at login." : "Unibrow does not start at login.", mark: .fact)
            return ExitCode.success
        }
        guard app.startsAtLogin != wanted else {
            console.finish(
                wanted ? "Unibrow already starts at login. Nothing changed."
                    : "Unibrow already does not start at login. Nothing changed.", mark: .skipped)
            return ExitCode.success
        }
        console.begin(wanted ? "Adding Unibrow to the login items" : "Removing Unibrow from the login items")
        do throws(AppControlError) {
            let after = try context.control.send(AppControl.Request(.autostart, enabled: wanted))
            guard after.startsAtLogin == wanted else {
                console.problem("macOS did not change the login item.")
                console.advice("Look at System Settings → General → Login Items, then try again.")
                return ExitCode.failure
            }
        } catch {
            console.problem(error.text)
            return ExitCode.failure
        }
        console.finish(wanted ? "Unibrow starts at login now." : "Unibrow no longer starts at login.")
        return ExitCode.success
    }

    // MARK: - update

    static func update(_ context: CommandContext) async -> Int32 {
        let console = context.console
        guard let current = context.bundle.version, let bundle = context.bundle.url else {
            console.problem(AppUpdater.Failure.notUpdatable.text)
            return ExitCode.failure
        }
        let running = try? context.control.statusIfRunning()
        // The first update to a version with the command: the running copy does not answer on the socket.
        let older = running == nil ? olderCopy(context) : nil
        console.begin("Checking for updates")
        guard let release = await context.system.latestRelease() else {
            console.problem("Could not check for updates: GitHub did not answer. Check the connection and try again.")
            return ExitCode.failure
        }
        guard case .newer = UpdateCheck.outcome(current: current, latest: release) else {
            console.finish("Unibrow \(current) is up to date.")
            return ExitCode.success
        }
        guard context.added.installsUpdates, running?.installsUpdates != false else {
            console.problem(
                "Unibrow \(release.version) is available, but this build does not install updates itself. "
                    + "You still have \(current).")
            return ExitCode.failure
        }
        guard context.system.canUpdateItself() else {
            console.problem(
                "Unibrow \(release.version) is available. \(AppUpdater.Failure.notUpdatable.text) "
                    + "You still have \(current).")
            return ExitCode.failure
        }
        console.mark(.done, "Unibrow \(release.version) is available (you have \(current))")
        context.interrupts.onInterrupt {
            "The update was stopped. `unibrow version` says which version is installed."
        }
        console.begin("Downloading Unibrow \(release.version)")
        let failure = await context.system.install(version: release.version, over: bundle) { phase in
            switch phase {
            case .downloading: break
            case .checking:
                console.mark(.done, "Downloaded Unibrow \(release.version)")
                console.begin("Checking its checksum, signature and notarization")
            case .restarting: break
            }
        }
        context.interrupts.onInterrupt(nil)
        if let failure {
            console.problem("\(failure) You still have \(current), and it works as before.")
            return ExitCode.failure
        }
        console.mark(.done, "Installed Unibrow \(release.version)")
        if let older {
            if let problem = bringDownOlder(older, context) {
                console.problem("Unibrow \(release.version) is installed, but the running \(current) did not quit: \(problem)")
                return ExitCode.failure
            }
            console.mark(.done, "Quit Unibrow \(current)")
            return restarted(release.version, context)
        }
        guard let running else {
            console.finish(
                "Unibrow \(release.version) is installed. It was not running: `unibrow start` starts it.")
            return ExitCode.success
        }
        // The process that runs is still the old version until it quits.
        if let problem = bringDown(running, context) {
            console.problem(
                "Unibrow \(release.version) is installed, but the running \(current) did not quit: \(problem)")
            return ExitCode.failure
        }
        console.mark(.done, "Quit Unibrow \(current)")
        return restarted(release.version, context)
    }

    private static func restarted(_ version: String, _ context: CommandContext) -> Int32 {
        switch bringUp(context) {
        case .running:
            context.console.finish("Unibrow \(version) is installed and running.")
            return ExitCode.success
        case .failed(let problem, _):
            context.console.problem("Unibrow \(version) is installed, but it did not start again: \(problem)")
            context.console.hint("Start it with `unibrow start`")
            return ExitCode.failure
        }
    }

    // MARK: - logs, screen

    static let logSubsystem = "dev.andriitk.unibrow"

    static func logArguments(last: String?, added: CommandLineExtension) -> [String] {
        let predicate = (["subsystem == \"\(logSubsystem)\""] + added.logPredicates).joined(separator: " OR ")
        if let last { return ["show", "--last", last, "--info", "--style", "compact", "--predicate", predicate] }
        return ["stream", "--level", "info", "--style", "compact", "--predicate", predicate]
    }

    static func logs(last: String?, _ context: CommandContext) -> Int32 {
        if last == nil { context.console.say("Following Unibrow's log. Ctrl-C stops.") }
        return context.system.runLog(logArguments(last: last, added: context.added))
    }

    /// What the notch is drawn around, for checking a model it was never tried on. Not in the usage text.
    static func screen(_ context: CommandContext) async -> Int32 {
        let lines = await ScreenReport.lines()
        context.console.raw((lines.isEmpty ? "No display" : lines.joined(separator: "\n")) + "\n")
        return ExitCode.success
    }
}
