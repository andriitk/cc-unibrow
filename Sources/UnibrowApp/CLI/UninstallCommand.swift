import Foundation
import UnibrowCore

/// `unibrow uninstall`: the menu's **Uninstall Unibrow…** from a terminal, with nothing left to click.
///
/// It says what goes, asks once (`--yes` skips the question), and then removes everything or, when the first thing
/// that can fail does fail, nothing. A running app does the removal itself, the way its menu does: only it can
/// stop what it runs and remove what a build's extension keeps elsewhere. With no app running and nothing that
/// needs it, the command removes the same things directly. Things go to the Trash, never deleted in place.
///
/// Homebrew's cask must never call this: Homebrew runs a cask's uninstall script on every upgrade and reinstall.
extension Commands {
    static func uninstall(yes: Bool, flags: Set<String>, _ context: CommandContext) -> Int32 {
        let console = context.console
        let backup = context.settingsFile.resolvingSymlinksInPath().deletingLastPathComponent()
            .appending(path: "settings.json.before-unibrow")
        let hasBackup = FileManager.default.fileExists(atPath: backup.path(percentEncoded: false))

        var removes = [
            "its hooks in \(context.shown(context.settingsFile)) (Claude Code asks in the terminal again)",
            "its folder \(context.shown(context.supportDirectory)) (settings, activity history)",
            "its preferences and its login item",
        ]
        if let bundle = context.bundle.url { removes.append("the app \(context.shown(bundle)) (moved to the Trash)") }
        removes += context.added.uninstall?.removes ?? []
        console.say("This removes Unibrow from this macOS host:")
        for line in removes { console.mark(.fact, line) }
        if hasBackup {
            console.say(
                "It keeps \(context.shown(backup)): your copy of Claude Code's settings from before Unibrow.")
        }

        if !yes {
            switch console.ask("Uninstall Unibrow?") {
            case .yes: break
            case .no:
                console.finish("Nothing was removed.", mark: .skipped)
                return ExitCode.failure
            case .cannotAsk:
                console.problem("uninstall asks before it removes anything, and there is no terminal to ask in.")
                console.advice("Pass --yes to uninstall without the question.")
                return ExitCode.usage
            }
        }

        var app: AppControl.Status?
        do throws(AppControlError) {
            app = try context.control.statusIfRunning()
        } catch {
            console.problem(error.text)
            console.advice("Nothing was removed.")
            return ExitCode.failure
        }
        if app == nil, let older = olderCopy(context) {
            // A copy from before the command cannot be asked to remove anything; it must not keep running from
            // the Trash either. It quits first, then the command goes on as with no app running.
            if let problem = bringDownOlder(older, context) {
                console.problem(problem)
                console.advice("Nothing was removed.")
                return ExitCode.failure
            }
            console.mark(.done, "Quit the running Unibrow")
        }
        if app == nil, context.added.uninstall?.needsRunningApp() == true {
            // Only the running app can remove what it keeps elsewhere; the command must not do its work for it.
            console.say("Unibrow has to run to remove what it keeps outside this macOS host.")
            switch bringUp(context) {
            case .running(let started):
                console.mark(.done, "Started Unibrow")
                app = started
            case .failed(let problem, let advice):
                console.problem(problem)
                if let advice { console.advice(advice) }
                console.advice("Nothing was removed.")
                return ExitCode.notRunning
            }
        }

        let trashed: URL?
        if let app {
            guard removeThroughApp(app, flags: flags, context) else { return ExitCode.failure }
            trashed = app.bundlePath.map { URL(filePath: $0) } ?? context.bundle.url
        } else {
            guard removeDirectly(context) else { return ExitCode.failure }
            trashed = context.bundle.url
        }

        let homebrew = context.system.isInstalledByHomebrew()
        for link in pathLinks(into: trashed, environment: context.environment) {
            // Homebrew's own link goes with its record, below.
            if homebrew { continue }
            do {
                try FileManager.default.removeItem(at: link)
                console.mark(.done, "Removed the link \(context.shown(link))")
            } catch {
                console.hint("Remove the link yourself: sudo rm \(link.path(percentEncoded: false))")
            }
        }
        if hasBackup { console.mark(.fact, "Kept \(context.shown(backup)) (your settings from before Unibrow)") }
        if homebrew { console.hint("Homebrew still lists Unibrow: run `brew uninstall --cask unibrow`") }
        console.finish(
            trashed == nil
                ? "Unibrow is removed from this macOS host."
                : "Unibrow is removed from this macOS host. The app is in the Trash.")
        return ExitCode.success
    }

    /// The running app removes everything (``AppModel/uninstall(_:)``) and quits. `false`: it did not, and said why.
    private static func removeThroughApp(
        _ app: AppControl.Status, flags: Set<String>, _ context: CommandContext
    ) -> Bool {
        let console = context.console
        console.begin("Removing Unibrow")
        context.interrupts.onInterrupt {
            "Unibrow may still be removing itself. `unibrow status` says what is left."
        }
        defer { context.interrupts.onInterrupt(nil) }
        do throws(AppControlError) {
            _ = try context.control.send(
                AppControl.Request(.uninstall, flags: flags.sorted()), timeout: context.uninstallTimeout)
        } catch {
            if case .refused(let problems) = error {
                for problem in problems { console.problem(problem) }
            } else {
                console.problem(error.text)
            }
            console.advice("Unibrow stays installed and goes on running. Run `unibrow uninstall` again after fixing this.")
            return false
        }
        console.mark(.done, "Removed the hooks, the folder, the preferences and the login item")
        console.begin("Waiting for Unibrow to quit")
        let deadline = ContinuousClock.now + context.quitTimeout
        while let processID = app.processID, context.system.isAlive(processID), ContinuousClock.now < deadline {
            context.system.sleep(context.pollInterval)
        }
        if let processID = app.processID, context.system.isAlive(processID) {
            // Everything is removed already; only the old process has not gone yet.
            console.end(.waiting, "Unibrow is still quitting (process \(processID))")
        } else {
            console.end(.done, "Unibrow has quit")
        }
        return true
    }

    /// No app runs and nothing needs one: the command removes the app's own things itself (``AppRemoval``).
    private static func removeDirectly(_ context: CommandContext) -> Bool {
        let console = context.console
        let manager = FileManager.default
        let hadHooks = ClaudeHooks.isConnected(file: context.settingsFile)
        let hadFolder = manager.fileExists(atPath: context.supportDirectory.path(percentEncoded: false))
        console.begin("Removing Unibrow")
        let removal = AppRemoval(
            settingsFile: context.settingsFile, supportDirectory: context.supportDirectory,
            legacyLink: context.legacyLink, appBundle: context.bundle.url
        ) { try context.system.trash($0) }
        let problems = removal.run()
        guard problems.isEmpty else {
            for problem in problems { console.problem(problem) }
            console.advice("The app stays in place. Run `unibrow uninstall` again after fixing this.")
            return false
        }
        console.mark(
            hadHooks ? .done : .skipped,
            hadHooks
                ? "Removed the hooks from \(context.shown(context.settingsFile))"
                : "No hooks of Unibrow in \(context.shown(context.settingsFile))")
        console.mark(
            hadFolder ? .done : .skipped,
            hadFolder
                ? "Moved \(context.shown(context.supportDirectory)) to the Trash"
                : "No folder \(context.shown(context.supportDirectory))")
        context.system.unregisterLoginItem()
        context.system.removePreferences()
        console.mark(.done, "Removed the preferences and the login item")
        if let bundle = context.bundle.url { console.mark(.done, "Moved \(context.shown(bundle)) to the Trash") }
        return true
    }

    /// The `unibrow` links in `PATH` that point into `bundle` (the dmg's one `ln -s` line, Homebrew's `binary`).
    static func pathLinks(into bundle: URL?, environment: [String: String]) -> [URL] {
        guard let bundle else { return [] }
        var prefix = bundle.resolvingSymlinksInPath().path(percentEncoded: false)
        if !prefix.hasSuffix("/") { prefix += "/" }
        var seen: Set<String> = []
        var found: [URL] = []
        for folder in (environment["PATH"] ?? "").split(separator: ":") where folder.hasPrefix("/") {
            let link = URL(filePath: String(folder), directoryHint: .isDirectory).appending(path: "unibrow")
            let path = link.path(percentEncoded: false)
            guard seen.insert(path).inserted,
                  let target = try? FileManager.default.destinationOfSymbolicLink(atPath: path)
            else { continue }
            let absolute = target.hasPrefix("/")
                ? target : link.deletingLastPathComponent().appending(path: target).path(percentEncoded: false)
            // The app may already be in the Trash: compare the link's words, not what they resolve to now.
            if (absolute as NSString).standardizingPath.hasPrefix(prefix)
                || URL(filePath: absolute).resolvingSymlinksInPath().path(percentEncoded: false).hasPrefix(prefix) {
                found.append(link)
            }
        }
        return found
    }
}
