import Foundation
import Testing
@testable import UnibrowApp
@testable import UnibrowCore

/// Each command's flow through the public seam (`Commands.run`), with a fake app on the other end of the socket and
/// a fake system: no test starts an app, downloads a release, touches a login item or reaches a real file.
@Suite("unibrow: commands")
struct CommandsTests {
    // MARK: - status

    @Test func statusWithNothingSetUpSaysWhatToRunAndExitsWithNotConnected() async throws {
        let world = try CommandWorld()
        defer { world.remove() }
        let code = await Commands.run(.status, in: world.context())
        #expect(code == ExitCode.notConnected)
        let out = world.output.out
        #expect(out.contains("Unibrow\n"))
        #expect(out.contains("✗ State           not running"))
        #expect(out.contains("✗ Connection      not connected"))
        #expect(out.contains("~/.claude/settings.json"))
        #expect(out.contains("This macOS host\n"))
        #expect(out.contains("→ Not connected to Claude Code: run `unibrow connect`"))
        #expect(out.contains("→ Unibrow is not running: run `unibrow start`"))
        #expect(world.output.err.isEmpty)
    }

    @Test func statusConnectedButNotRunningExitsWithNotRunning() async throws {
        let world = try CommandWorld()
        defer { world.remove() }
        #expect(ClaudeHooks.connect(file: world.settingsFile) == nil)
        #expect(await Commands.run(.status, in: world.context()) == ExitCode.notRunning)
        #expect(!world.output.out.contains("unibrow connect"))
    }

    @Test func statusAllInOrderExitsZeroWithoutHints() async throws {
        let world = try CommandWorld(running: .running(atLogin: true))
        defer { world.remove() }
        #expect(ClaudeHooks.connect(file: world.settingsFile) == nil)
        #expect(await Commands.run(.status, in: world.context()) == ExitCode.success)
        let out = world.output.out
        #expect(out.contains("✓ State           running"))
        #expect(out.contains("• Start at login  on"))
        #expect(!out.contains("→"))
    }

    @Test func statusSaysWhenAnUpdateWaitsForARestart() async throws {
        let world = try CommandWorld(running: .running("0.4.12"))
        defer { world.remove() }
        #expect(ClaudeHooks.connect(file: world.settingsFile) == nil)
        _ = await Commands.run(.status, in: world.context(version: "0.4.13"))
        #expect(world.output.out.contains("0.4.13 installed, 0.4.12 running"))
        #expect(world.output.out.contains("→ Unibrow 0.4.12 still runs"))
    }

    @Test func statusTakesTheExtensionsSectionsAndItsFailure() async throws {
        let world = try CommandWorld(running: .running())
        defer { world.remove() }
        #expect(ClaudeHooks.connect(file: world.settingsFile) == nil)
        let added = CommandLineExtension(status: { running in
            ExtraStatus(
                sections: [ConsoleSection("Extra", rows: [ConsoleRow("Seen running", running ? "yes" : "no")])],
                hints: ["Do the extra thing"], isFailing: true)
        })
        #expect(await Commands.run(.status, in: world.context(added: added)) == ExitCode.failure)
        #expect(world.output.out.contains("Extra\n  • Seen running"))
        #expect(world.output.out.contains("→ Do the extra thing"))
    }

    // MARK: - connect, disconnect

    @Test func connectWithoutClaudeCodeWritesNothingAndExitsFour() async throws {
        let world = try CommandWorld()
        defer { world.remove() }
        world.system.claudeFound = false
        let before = try Data(contentsOf: world.settingsFile)
        #expect(await Commands.run(.connect, in: world.context()) == ExitCode.claudeNotFound)
        #expect(try Data(contentsOf: world.settingsFile) == before)
        #expect(world.output.err.contains("✗ Claude Code was not found on this macOS host. Nothing was changed."))
    }

    @Test func connectAndDisconnectAreIdempotentKeepOtherSettingsAndTellTheApp() async throws {
        let world = try CommandWorld(running: .running())
        defer { world.remove() }
        #expect(await Commands.run(.connect, in: world.context()) == ExitCode.success)
        #expect(ClaudeHooks.isConnected(file: world.settingsFile))
        #expect(String(decoding: try Data(contentsOf: world.settingsFile), as: UTF8.self).contains("\"model\""))
        #expect(world.output.out.contains("✓ Connected to Claude Code: Unibrow's hooks are in ~/.claude/settings.json."))
        #expect(world.output.out.contains("settings.json.before-unibrow"))
        #expect(world.control.commands.contains(.refresh))

        #expect(await Commands.run(.connect, in: world.context()) == ExitCode.success)
        #expect(world.output.out.contains("– Already connected to Claude Code"))

        #expect(await Commands.run(.disconnect, in: world.context()) == ExitCode.success)
        #expect(!ClaudeHooks.isConnected(file: world.settingsFile))
        #expect(await Commands.run(.disconnect, in: world.context()) == ExitCode.success)
        #expect(world.output.out.contains("– Not connected to Claude Code"))
        // The backup of the settings from before is never removed.
        #expect(FileManager.default.fileExists(atPath: world.home.appending(path: ".claude/settings.json.before-unibrow").path))
    }

    @Test func connectNamesTheFileClaudeConfigDirPointsAt() async throws {
        let world = try CommandWorld()
        defer { world.remove() }
        let other = world.home.appending(path: ".claude-work")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        var context = world.context()
        context.settingsFile = ClaudeHooks.settingsFile(home: world.home, environment: ["CLAUDE_CONFIG_DIR": other.path])
        #expect(await Commands.run(.connect, in: context) == ExitCode.success)
        #expect(world.output.out.contains("~/.claude-work/settings.json"))
        #expect(!ClaudeHooks.isConnected(file: world.settingsFile))
    }

    @Test func aMissingClaudeFolderIsNamedAsTheOneThisCommandUses() async throws {
        let world = try CommandWorld()
        defer { world.remove() }
        var context = world.context()
        context.settingsFile = world.home.appending(path: ".claude-none/settings.json")
        #expect(await Commands.run(.connect, in: context) == ExitCode.failure)
        #expect(world.output.err.contains("The folder ~/.claude-none does not exist"))
    }

    // MARK: - start, quit

    @Test func startOpensTheAppAndWaitsUntilItAnswers() async throws {
        let world = try CommandWorld()
        defer { world.remove() }
        world.system.onOpen = { [control = world.control] in control.running = .running() }
        #expect(await Commands.run(.start, in: world.context()) == ExitCode.success)
        #expect(world.system.calls == ["open Unibrow.app"])
        #expect(world.output.out.contains("Starting Unibrow…"))
        #expect(world.output.out.contains("✓ Unibrow 0.4.12 is running."))
        // Again: nothing to do.
        #expect(await Commands.run(.start, in: world.context()) == ExitCode.success)
        #expect(world.system.calls == ["open Unibrow.app"])
        #expect(world.output.out.contains("– Unibrow 0.4.12 is already running. Nothing changed."))
    }

    @Test func startThatNeverAnswersGivesUpInBoundedTimeAndSaysWhy() async throws {
        let world = try CommandWorld()
        defer { world.remove() }
        let began = ContinuousClock.now
        #expect(await Commands.run(.start, in: world.context()) == ExitCode.failure)
        #expect(ContinuousClock.now - began < .seconds(5))
        #expect(world.output.err.contains("✗ Unibrow did not come up"))

        world.system.openFailure = "LSOpenURLsWithRole() failed"
        #expect(await Commands.run(.start, in: world.context()) == ExitCode.failure)
        #expect(world.output.err.contains("Unibrow could not be started: LSOpenURLsWithRole() failed"))
        #expect(world.output.err.contains("logged in"))
    }

    @Test func quitAsksTheAppAndWaitsUntilItsProcessIsGone() async throws {
        let world = try CommandWorld(running: .running(pid: 77))
        defer { world.remove() }
        #expect(await Commands.run(.quit, in: world.context()) == ExitCode.success)
        #expect(world.control.commands == [.status, .quit, .status])
        #expect(world.output.out.contains("✓ Unibrow has quit."))
        #expect(await Commands.run(.quit, in: world.context()) == ExitCode.success)
        #expect(world.output.out.contains("– Unibrow is not running. Nothing changed."))
    }

    @Test func quitThatHangsIsNotKilledAndFailsInBoundedTime() async throws {
        let world = try CommandWorld(running: .running(pid: 77))
        defer { world.remove() }
        world.control.ignoresQuit = true
        world.system.alive = [77]
        #expect(await Commands.run(.quit, in: world.context()) == ExitCode.failure)
        #expect(world.output.err.contains("It was not killed"))
        #expect(world.control.running != nil)
    }

    // MARK: - autostart

    @Test func autostartNeedsTheRunningAppAndIsIdempotent() async throws {
        let off = try CommandWorld()
        defer { off.remove() }
        #expect(await Commands.run(.autostart(true), in: off.context()) == ExitCode.notRunning)
        #expect(off.output.out.contains("→ Unibrow is not running: run `unibrow start`"))

        let world = try CommandWorld(running: .running(atLogin: false))
        defer { world.remove() }
        #expect(await Commands.run(.autostart(nil), in: world.context()) == ExitCode.success)
        #expect(world.output.out.contains("Unibrow does not start at login."))
        #expect(await Commands.run(.autostart(true), in: world.context()) == ExitCode.success)
        #expect(world.control.running?.startsAtLogin == true)
        #expect(world.output.out.contains("✓ Unibrow starts at login now."))
        #expect(await Commands.run(.autostart(true), in: world.context()) == ExitCode.success)
        #expect(world.output.out.contains("– Unibrow already starts at login. Nothing changed."))
        #expect(world.control.requests.filter { $0.command == .autostart }.count == 1)
    }

    // MARK: - update

    private static let newer = UpdateCheck.Release(version: "0.4.13", page: URL(string: "https://example.com")!)

    @Test func updateUpToDateChangesNothing() async throws {
        let world = try CommandWorld()
        defer { world.remove() }
        world.system.release = UpdateCheck.Release(version: "0.4.12", page: URL(string: "https://example.com")!)
        #expect(await Commands.run(.update, in: world.context()) == ExitCode.success)
        #expect(world.output.out.contains("✓ Unibrow 0.4.12 is up to date."))
        #expect(!world.system.calls.contains { $0.hasPrefix("install") })
    }

    @Test func updateInstallsAndRestartsTheAppThatWasRunning() async throws {
        let world = try CommandWorld(running: .running("0.4.12"))
        defer { world.remove() }
        world.system.release = Self.newer
        world.system.onOpen = { [control = world.control] in control.running = .running("0.4.13") }
        #expect(await Commands.run(.update, in: world.context()) == ExitCode.success)
        #expect(world.system.calls == ["install 0.4.13", "open Unibrow.app"])
        let out = world.output.out
        for line in [
            "Checking for updates…", "✓ Unibrow 0.4.13 is available (you have 0.4.12)", "Downloading Unibrow 0.4.13…",
            "✓ Downloaded Unibrow 0.4.13", "✓ Installed Unibrow 0.4.13", "Quitting Unibrow…", "✓ Quit Unibrow 0.4.12",
            "Starting Unibrow…", "✓ Unibrow 0.4.13 is installed and running.",
        ] {
            #expect(out.contains(line), "missing: \(line)")
        }
    }

    @Test func updateOfAStoppedAppDoesNotStartIt() async throws {
        let world = try CommandWorld()
        defer { world.remove() }
        world.system.release = Self.newer
        #expect(await Commands.run(.update, in: world.context()) == ExitCode.success)
        #expect(world.system.calls == ["install 0.4.13"])
        #expect(world.output.out.contains("It was not running: `unibrow start` starts it."))
    }

    @Test func updateRefusedOrFailedKeepsTheInstalledCopy() async throws {
        let source = try CommandWorld()
        defer { source.remove() }
        source.system.release = Self.newer
        source.system.updatable = false
        #expect(await Commands.run(.update, in: source.context()) == ExitCode.failure)
        #expect(source.output.err.contains("built from source"))

        let developer = try CommandWorld()
        defer { developer.remove() }
        developer.system.release = Self.newer
        #expect(
            await Commands.run(.update, in: developer.context(added: CommandLineExtension(installsUpdates: false)))
                == ExitCode.failure)
        #expect(developer.output.err.contains("does not install updates itself"))
        #expect(developer.system.calls.isEmpty)

        let broken = try CommandWorld(running: .running())
        defer { broken.remove() }
        broken.system.release = Self.newer
        broken.system.installFailure = "The download did not match its checksum, so it was not installed."
        #expect(await Commands.run(.update, in: broken.context()) == ExitCode.failure)
        #expect(broken.output.err.contains("You still have 0.4.12, and it works as before."))
        #expect(!broken.control.commands.contains(.quit))

        let offline = try CommandWorld()
        defer { offline.remove() }
        #expect(await Commands.run(.update, in: offline.context()) == ExitCode.failure)
        #expect(offline.output.err.contains("GitHub did not answer"))
    }

    // MARK: - uninstall

    @Test func uninstallWithoutATerminalAndWithoutYesRemovesNothingAndExits64() async throws {
        let world = try CommandWorld()
        defer { world.remove() }
        #expect(ClaudeHooks.connect(file: world.settingsFile) == nil)
        #expect(await Commands.run(.uninstall(yes: false, flags: []), in: world.context()) == ExitCode.usage)
        #expect(world.output.err.contains("Pass --yes"))
        #expect(ClaudeHooks.isConnected(file: world.settingsFile))
        #expect(world.system.calls.isEmpty)
    }

    @Test func uninstallDeclinedRemovesNothing() async throws {
        let world = try CommandWorld(answers: ["no"], isTerminal: true)
        defer { world.remove() }
        #expect(await Commands.run(.uninstall(yes: false, flags: []), in: world.context()) == ExitCode.failure)
        #expect(world.output.out.contains("Uninstall Unibrow? Type yes to go on: "))
        #expect(world.output.out.contains("– Nothing was removed."))
        #expect(world.system.calls.isEmpty)
    }

    @Test func uninstallWithNoAppRunningRemovesEverythingItselfAndKeepsTheBackup() async throws {
        let world = try CommandWorld(answers: ["yes"], isTerminal: true)
        defer { world.remove() }
        #expect(ClaudeHooks.connect(file: world.settingsFile) == nil)
        #expect(await Commands.run(.uninstall(yes: false, flags: []), in: world.context()) == ExitCode.success)
        #expect(!ClaudeHooks.isConnected(file: world.settingsFile))
        #expect(!FileManager.default.fileExists(atPath: world.supportDirectory.path))
        #expect(!FileManager.default.fileExists(atPath: world.bundle.path))
        #expect(
            world.system.calls == [
                "trash Unibrow", "trash Unibrow.app", "unregisterLoginItem", "removePreferences",
            ])
        let out = world.output.out
        #expect(out.contains("It keeps ~/.claude/settings.json.before-unibrow"))
        #expect(out.contains("✓ Unibrow is removed from this macOS host. The app is in the Trash."))
        // Again: nothing left, nothing fails.
        #expect(await Commands.run(.uninstall(yes: true, flags: []), in: world.context()) == ExitCode.success)
    }

    @Test func uninstallThroughTheRunningAppPassesTheFlagsAndWaitsForItToQuit() async throws {
        let world = try CommandWorld(running: .running())
        defer { world.remove() }
        let added = CommandLineExtension(
            uninstall: .init(removes: ["the extra data"], flags: [("--leave-it", "")], needsRunningApp: { true }))
        let code = await Commands.run(.uninstall(yes: true, flags: ["--leave-it"]), in: world.context(added: added))
        #expect(code == ExitCode.success)
        #expect(world.control.requests.last == AppControl.Request(.uninstall, flags: ["--leave-it"]))
        #expect(world.output.out.contains("• the extra data"))
        #expect(world.output.out.contains("✓ Unibrow has quit"))
        // The command itself removed nothing: the app did.
        #expect(world.system.calls.isEmpty)
    }

    @Test func uninstallTheAppRefusesLeavesEverythingAndSaysWhy() async throws {
        let world = try CommandWorld(running: .running())
        defer { world.remove() }
        world.control.refuse[.uninstall] = .refused(["iCloud did not confirm the deletion. Nothing was removed."])
        #expect(await Commands.run(.uninstall(yes: true, flags: []), in: world.context()) == ExitCode.failure)
        #expect(world.output.err.contains("✗ iCloud did not confirm the deletion. Nothing was removed."))
        #expect(world.output.err.contains("Unibrow stays installed"))
        #expect(FileManager.default.fileExists(atPath: world.bundle.path))
    }

    @Test func uninstallThatNeedsTheAppButCannotStartItRemovesNothingAndExitsFive() async throws {
        let world = try CommandWorld()
        defer { world.remove() }
        world.system.openFailure = "no GUI session"
        let added = CommandLineExtension(uninstall: .init(removes: [], needsRunningApp: { true }))
        #expect(await Commands.run(.uninstall(yes: true, flags: []), in: world.context(added: added)) == ExitCode.notRunning)
        #expect(world.output.err.contains("Nothing was removed."))
        #expect(FileManager.default.fileExists(atPath: world.bundle.path))
        #expect(FileManager.default.fileExists(atPath: world.supportDirectory.path))
    }

    @Test func uninstallFindsOnlyTheLinksInPathThatPointIntoThisApp() throws {
        let world = try CommandWorld()
        defer { world.remove() }
        let mine = world.home.appending(path: "bin-a")
        let theirs = world.home.appending(path: "bin-b")
        for folder in [mine, theirs] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        try FileManager.default.createSymbolicLink(
            atPath: mine.appending(path: "unibrow").path,
            withDestinationPath: world.bundle.appending(path: "Contents/Resources/bin/unibrow").path)
        try FileManager.default.createSymbolicLink(
            atPath: theirs.appending(path: "unibrow").path, withDestinationPath: "/somewhere/else/unibrow")
        let links = Commands.pathLinks(into: world.bundle, environment: ["PATH": "\(mine.path):\(theirs.path):relative"])
        #expect(links.map(\.lastPathComponent) == ["unibrow"])
        #expect(links.first?.deletingLastPathComponent().lastPathComponent == "bin-a")
    }

    // MARK: - a running copy from before the command

    @Test func aCopyFromBeforeTheCommandIsNamedNotMistakenForNoApp() async throws {
        let world = try CommandWorld()
        defer { world.remove() }
        #expect(ClaudeHooks.connect(file: world.settingsFile) == nil)
        world.system.older = 500
        #expect(await Commands.run(.status, in: world.context()) == ExitCode.failure)
        #expect(world.output.out.contains("running, a version from before the unibrow command"))
        #expect(world.output.out.contains("→ The running Unibrow is older than this command"))
        // `open` would only bring the old copy forward.
        #expect(await Commands.run(.start, in: world.context()) == ExitCode.failure)
        #expect(!world.system.calls.contains { $0.hasPrefix("open") })
        #expect(await Commands.run(.autostart(true), in: world.context()) == ExitCode.failure)
    }

    @Test func quitAsksACopyFromBeforeTheCommandTheAppKitWay() async throws {
        let world = try CommandWorld()
        defer { world.remove() }
        world.system.older = 500
        world.system.alive = [500]
        #expect(await Commands.run(.quit, in: world.context()) == ExitCode.success)
        #expect(world.system.calls == ["terminate 500"])

        let stubborn = try CommandWorld()
        defer { stubborn.remove() }
        stubborn.system.older = 501
        stubborn.system.alive = [501]
        stubborn.system.olderQuits = false
        #expect(await Commands.run(.quit, in: stubborn.context()) == ExitCode.failure)
        #expect(stubborn.output.err.contains("It was not killed."))
    }

    @Test func theFirstUpdateToTheCommandRestartsTheOlderCopy() async throws {
        let world = try CommandWorld()
        defer { world.remove() }
        world.system.older = 500
        world.system.alive = [500]
        world.system.release = Self.newer
        world.system.onOpen = { [control = world.control] in control.running = .running("0.4.13") }
        #expect(await Commands.run(.update, in: world.context()) == ExitCode.success)
        #expect(world.system.calls == ["install 0.4.13", "terminate 500", "open Unibrow.app"])
        #expect(world.output.out.contains("✓ Unibrow 0.4.13 is installed and running."))
    }

    @Test func uninstallQuitsACopyFromBeforeTheCommandFirstOrRemovesNothing() async throws {
        let world = try CommandWorld()
        defer { world.remove() }
        world.system.older = 500
        world.system.alive = [500]
        world.system.olderQuits = false
        #expect(await Commands.run(.uninstall(yes: true, flags: []), in: world.context()) == ExitCode.failure)
        #expect(FileManager.default.fileExists(atPath: world.bundle.path))
        #expect(world.output.err.contains("Nothing was removed."))

        world.system.olderQuits = true
        #expect(await Commands.run(.uninstall(yes: true, flags: []), in: world.context()) == ExitCode.success)
        #expect(!FileManager.default.fileExists(atPath: world.bundle.path))
        #expect(world.system.calls.prefix(3) == ["terminate 500", "terminate 500", "trash Unibrow"])
    }

    // MARK: - quiet, logs

    @Test func quietPrintsOnlyTheFinalLineAndProblems() async throws {
        let world = try CommandWorld()
        defer { world.remove() }
        world.system.onOpen = { [control = world.control] in control.running = .running() }
        #expect(await Commands.run(.start, in: world.context(quiet: true)) == ExitCode.success)
        #expect(world.output.out == "✓ Unibrow 0.4.12 is running.\n")
    }

    @Test func logsRunsTheLogToolWithTheFilter() async throws {
        let world = try CommandWorld()
        defer { world.remove() }
        #expect(await Commands.run(.logs(last: "5m"), in: world.context()) == ExitCode.success)
        #expect(world.system.calls.first?.hasPrefix("log show --last 5m") == true)
    }
}
