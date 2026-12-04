import AppKit
import Foundation
import ServiceManagement
import UnibrowCore

/// Everything outside the process that a command changes or asks. A protocol, so each command's flow is tested
/// with a fake and no test starts an app, downloads a release, touches a login item or moves anything to the Trash.
protocol CommandSystem: Sendable {
    /// Whether Claude Code is on this macOS host.
    func isClaudeFound() async -> Bool
    /// Starts the app at `bundle`; returns why it could not, `nil` when the system took the request.
    func open(_ bundle: URL) -> String?
    func isAlive(_ processID: Int32) -> Bool
    /// Copies of this very bundle that run without answering on the control socket: a version from before the
    /// `unibrow` command (the first update to it, above all). Their process ids. Never another copy of the app
    /// elsewhere, and none while the socket path is overridden (a development copy next to the installed one).
    func olderCopies() -> [Int32]
    /// Asks such a copy to quit the way AppKit quits an app (it stops what it runs first); `false` if it was refused.
    func terminate(_ processID: Int32) -> Bool
    func sleep(_ duration: Duration)

    func latestRelease() async -> UpdateCheck.Release?
    /// This copy is a signed release that can check a download against its own signature.
    func canUpdateItself() -> Bool
    /// Installs `version` over `bundle`; returns what went wrong, `nil` when the new version is in place.
    func install(version: String, over bundle: URL, progress: @escaping @Sendable (UpdateFlow.Phase) -> Void) async
        -> String?

    func trash(_ url: URL) throws
    func unregisterLoginItem()
    func removePreferences()
    /// Homebrew installed this app and still lists it.
    func isInstalledByHomebrew() -> Bool

    /// The screens this process sees, by name.
    func screens() -> [String]
    func hostName() -> String
    /// Runs `/usr/bin/log` with `arguments` on this terminal until it ends; its exit code.
    func runLog(_ arguments: [String]) -> Int32
}

/// The app the command belongs to.
struct AppBundle: Sendable, Equatable {
    /// `nil` outside an app bundle (`swift run`).
    var url: URL?
    var version: String?
    var identifier: String?

    static var main: AppBundle {
        let bundle = Bundle.main
        return AppBundle(
            url: bundle.bundleURL.pathExtension == "app" ? bundle.bundleURL : nil,
            version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            identifier: bundle.bundleIdentifier)
    }
}

/// What a command runs in: its output, the files it acts on, the way to the running app, and the system. Nothing
/// has a default that names a real file, so a test cannot reach the user's setup by leaving an argument out.
struct CommandContext: Sendable {
    var console: Console
    var interrupts = CommandInterrupts()
    var environment: [String: String]
    var home: URL
    /// Claude Code's settings file this command acts on (``ClaudeHooks/settingsFile(home:environment:)``).
    var settingsFile: URL
    var supportDirectory: URL
    var legacyLink: URL
    var bundle: AppBundle
    var control: any AppControlSending
    var system: any CommandSystem
    var added: CommandLineExtension = .none
    /// How long `start` waits for the app to answer, and `quit` for it to be gone.
    var startTimeout: Duration = .seconds(20)
    var quitTimeout: Duration = .seconds(30)
    /// How long the running app may take to remove everything (it waits for a server's confirmation).
    var uninstallTimeout: Duration = .seconds(120)
    var pollInterval: Duration = .milliseconds(250)

    /// The real one, for the process `unibrow` runs in.
    static func standard(quiet: Bool, added: CommandLineExtension) -> CommandContext {
        let environment = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser
        let support = Paths.supportDirectory(home: home)
        return CommandContext(
            console: Console(
                style: .detect(isTerminal: isatty(STDOUT_FILENO) == 1, environment: environment), isQuiet: quiet),
            environment: environment,
            home: home,
            settingsFile: ClaudeHooks.settingsFile(home: home, environment: environment),
            supportDirectory: support,
            legacyLink: Paths.legacySupportDirectory(home: home),
            bundle: .main,
            control: AppControlClient(
                path: AppControl.socketPath(environment: environment, supportDirectory: support)),
            system: MacSystem(
                home: home, bundle: .main, isControlOverridden: environment[AppControl.environmentKey] != nil),
            added: added)
    }

    /// `path` with the home folder as `~`, as a person writes it.
    func shown(_ url: URL) -> String {
        let path = url.path(percentEncoded: false)
        let home = self.home.path(percentEncoded: false)
        let base = home.hasSuffix("/") ? String(home.dropLast()) : home
        var short = path.hasPrefix(base + "/") ? "~" + path.dropFirst(base.count) : path
        while short.count > 1, short.hasSuffix("/") { short.removeLast() }
        return short
    }
}

/// The real system.
struct MacSystem: CommandSystem {
    let home: URL
    let bundle: AppBundle
    let isControlOverridden: Bool

    /// Claude Code's config folder, the two socket overrides and macOS's own home override (what a development copy
    /// next to an installed one sets).
    static let passedOn = [
        "CLAUDE_CONFIG_DIR", Paths.socketPathEnvironmentKey, AppControl.environmentKey, "CFFIXED_USER_HOME",
    ]

    func isClaudeFound() async -> Bool { await ClaudePlugin.isClaudeFound(home: home) }

    func open(_ bundle: URL) -> String? {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/open")
        // The app gets launchd's environment, not this shell's. What decides which files the app and this command
        // act on is passed on, so `start` brings up the app that `status`, `quit` and `connect` then talk about.
        let environment = ProcessInfo.processInfo.environment
        process.arguments = Self.passedOn.compactMap { key in environment[key].map { "--env=\(key)=\($0)" } }
            + [bundle.path(percentEncoded: false)]
        let pipe = Pipe()
        process.standardError = pipe
        process.standardOutput = FileHandle.nullDevice
        // An app started from a Claude Code session would inherit the session's markers.
        var own = environment
        for key in ["CLAUDE_CODE_CHILD_SESSION", "CLAUDE_CODE_SESSION_ID", "CLAUDECODE"] { own[key] = nil }
        process.environment = own
        do { try process.run() } catch { return error.localizedDescription }
        let said = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus != 0 else { return nil }
        let reason = said.split(separator: "\n").first.map(String.init) ?? "open exited with \(process.terminationStatus)"
        return reason
    }

    func isAlive(_ processID: Int32) -> Bool {
        kill(processID, 0) == 0 || errno == EPERM
    }

    func olderCopies() -> [Int32] {
        guard !isControlOverridden, let identifier = bundle.identifier, let url = bundle.url else { return [] }
        let own = ProcessInfo.processInfo.processIdentifier
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path(percentEncoded: false)
        return NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
            .filter { $0.bundleURL?.resolvingSymlinksInPath().standardizedFileURL.path(percentEncoded: false) == path }
            .map(\.processIdentifier).filter { $0 != own && $0 > 0 }
    }

    func terminate(_ processID: Int32) -> Bool {
        NSRunningApplication(processIdentifier: processID)?.terminate() ?? false
    }

    func sleep(_ duration: Duration) {
        let (seconds, attoseconds) = duration.components
        Thread.sleep(forTimeInterval: Double(seconds) + Double(attoseconds) / 1e18)
    }

    func latestRelease() async -> UpdateCheck.Release? {
        await AppUpdater.fetch(UpdateCheck.latestReleaseURL, limit: 1_000_000, accept: "application/vnd.github+json")
            .flatMap(UpdateCheck.release(fromLatestJSON:))
    }

    func canUpdateItself() -> Bool { AppUpdater.ownTeam() != nil }

    func install(
        version: String, over bundle: URL, progress: @escaping @Sendable (UpdateFlow.Phase) -> Void
    ) async -> String? {
        await AppUpdater.install(version: version, over: bundle, progress: progress)?.text
    }

    func trash(_ url: URL) throws {
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }

    func unregisterLoginItem() {
        guard SMAppService.mainApp.status == .enabled else { return }
        LoginItem.setEnabled(false)
    }

    func removePreferences() {
        guard let domain = Bundle.main.bundleIdentifier else { return }
        UserDefaults.standard.removePersistentDomain(forName: domain)
    }

    func isInstalledByHomebrew() -> Bool { HomebrewRecord.exists }

    func screens() -> [String] { NSScreen.screens.map(\.localizedName) }

    func hostName() -> String { Host.current().localizedName ?? ProcessInfo.processInfo.hostName }

    func runLog(_ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/log")
        process.arguments = arguments
        do { try process.run() } catch { return ExitCode.failure }
        process.waitUntilExit()
        return process.terminationStatus
    }
}

/// Homebrew keeps a cask's record in its Caskroom (Apple silicon and Intel prefixes).
enum HomebrewRecord {
    static var exists: Bool {
        ["/opt/homebrew/Caskroom/unibrow", "/usr/local/Caskroom/unibrow"]
            .contains { FileManager.default.fileExists(atPath: $0) }
    }
}
