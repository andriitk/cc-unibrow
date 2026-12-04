import Foundation
@testable import UnibrowApp
import UnibrowCore

/// What a command printed, by stream.
final class CapturedConsole: @unchecked Sendable {
    private let lock = NSLock()
    private var outText = ""
    private var errText = ""
    private var answers: [String]
    let isTerminal: Bool

    init(answers: [String] = [], isTerminal: Bool = false) {
        self.answers = answers
        self.isTerminal = isTerminal
    }

    var out: String { lock.withLock { outText } }
    var err: String { lock.withLock { errText } }

    func console(quiet: Bool = false) -> Console {
        let streams = ConsoleStreams(
            out: { [self] text in lock.withLock { outText += text } },
            err: { [self] text in lock.withLock { errText += text } },
            readLine: { [self] in lock.withLock { answers.isEmpty ? nil : answers.removeFirst() } },
            inputIsTerminal: isTerminal)
        return Console(streams: streams, style: .plain, isQuiet: quiet)
    }
}

/// The running app as the command sees it through its socket: running or not, and what it does when asked.
final class FakeControl: AppControlSending, @unchecked Sendable {
    private let lock = NSLock()
    private var state: AppControl.Status?
    private var sent: [AppControl.Request] = []
    /// Answers a request other than `status` instead of the default behaviour.
    var refuse: [AppControl.Command: AppControlError] = [:]
    /// `quit` leaves the app running (it hangs).
    var ignoresQuit = false

    init(running: AppControl.Status? = nil) {
        state = running
    }

    var requests: [AppControl.Request] { lock.withLock { sent } }
    var commands: [AppControl.Command] { requests.map(\.command) }
    var running: AppControl.Status? {
        get { lock.withLock { state } }
        set { lock.withLock { state = newValue } }
    }

    func send(_ request: AppControl.Request, timeout: Duration) throws(AppControlError) -> AppControl.Status {
        lock.lock()
        defer { lock.unlock() }
        sent.append(request)
        guard var status = state else { throw .notRunning }
        if let error = refuse[request.command] { throw error }
        switch request.command {
        case .status, .refresh:
            break
        case .autostart:
            if let enabled = request.enabled { status.startsAtLogin = enabled }
            state = status
        case .quit:
            if !ignoresQuit { state = nil }
        case .uninstall:
            state = nil
        }
        return status
    }
}

/// The system around the command, recorded.
final class FakeSystem: CommandSystem, @unchecked Sendable {
    private let lock = NSLock()
    private var log: [String] = []
    var claudeFound = true
    /// What `open` says went wrong; `nil` starts the app.
    var openFailure: String?
    /// Called by a successful `open` (the fake app comes up).
    var onOpen: (@Sendable () -> Void)?
    var alive: Set<Int32> = []
    var release: UpdateCheck.Release?
    var updatable = true
    var installFailure: String?
    var homebrew = false
    var trashFolder: URL?

    var calls: [String] { lock.withLock { log } }
    private func record(_ call: String) { lock.withLock { log.append(call) } }

    func isClaudeFound() async -> Bool { claudeFound }

    func open(_ bundle: URL) -> String? {
        record("open \(bundle.lastPathComponent)")
        if let openFailure { return openFailure }
        onOpen?()
        return nil
    }

    func isAlive(_ processID: Int32) -> Bool { lock.withLock { alive.contains(processID) } }
    /// A copy from before the command: running, but not on the socket.
    var older: Int32?
    /// It quits when asked.
    var olderQuits = true
    func olderCopies() -> [Int32] { lock.withLock { older.map { [$0] } ?? [] } }
    func terminate(_ processID: Int32) -> Bool {
        record("terminate \(processID)")
        lock.withLock {
            if olderQuits, older == processID {
                older = nil
                alive.remove(processID)
            }
        }
        return true
    }
    func sleep(_ duration: Duration) { Thread.sleep(forTimeInterval: 0.002) }

    func latestRelease() async -> UpdateCheck.Release? { release }
    func canUpdateItself() -> Bool { updatable }
    func install(
        version: String, over bundle: URL, progress: @escaping @Sendable (UpdateFlow.Phase) -> Void
    ) async -> String? {
        record("install \(version)")
        progress(.downloading)
        progress(.checking)
        return installFailure
    }

    func trash(_ url: URL) throws {
        record("trash \(url.lastPathComponent)")
        guard let trashFolder else { return }
        try FileManager.default.createDirectory(at: trashFolder, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: url, to: trashFolder.appending(path: url.lastPathComponent))
    }

    func unregisterLoginItem() { record("unregisterLoginItem") }
    func removePreferences() { record("removePreferences") }
    func isInstalledByHomebrew() -> Bool { homebrew }
    func screens() -> [String] { [] }
    func hostName() -> String { "test-host" }
    func runLog(_ arguments: [String]) -> Int32 {
        record("log " + arguments.joined(separator: " "))
        return 0
    }
}

/// A throwaway home with a Claude Code folder, an app bundle and the app's folder. Nothing outside it is named.
struct CommandWorld {
    let home: URL
    let output: CapturedConsole
    let control: FakeControl
    let system: FakeSystem

    init(running: AppControl.Status? = nil, answers: [String] = [], isTerminal: Bool = false) throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "unibrow-cli-\(UUID().uuidString)")
        self.home = home
        let supportDirectory = home.appending(path: "Library/Application Support/Unibrow")
        let manager = FileManager.default
        try manager.createDirectory(at: home.appending(path: ".claude"), withIntermediateDirectories: true)
        try Data(#"{"model":"opus"}"#.utf8).write(to: home.appending(path: ".claude/settings.json"))
        try manager.createDirectory(at: home.appending(path: "Applications/Unibrow.app/Contents"), withIntermediateDirectories: true)
        try manager.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
        output = CapturedConsole(answers: answers, isTerminal: isTerminal)
        control = FakeControl(running: running)
        system = FakeSystem()
        system.trashFolder = home.appending(path: ".Trash")
    }

    var settingsFile: URL { home.appending(path: ".claude/settings.json") }
    var supportDirectory: URL { home.appending(path: "Library/Application Support/Unibrow") }
    var bundle: URL { home.appending(path: "Applications/Unibrow.app") }

    func context(
        quiet: Bool = false, added: CommandLineExtension = .none, version: String = "0.4.12",
        environment: [String: String] = [:]
    ) -> CommandContext {
        CommandContext(
            console: output.console(quiet: quiet), environment: environment, home: home, settingsFile: settingsFile,
            supportDirectory: supportDirectory, legacyLink: home.appending(path: "Library/Application Support/cc-unibrow"),
            bundle: AppBundle(url: bundle, version: version, identifier: "dev.andriitk.unibrow"), control: control,
            system: system, added: added, startTimeout: .milliseconds(300), quitTimeout: .milliseconds(300),
            uninstallTimeout: .seconds(1), pollInterval: .milliseconds(5))
    }

    func remove() { try? FileManager.default.removeItem(at: home) }
}

extension AppControl.Status {
    static func running(_ version: String = "0.4.12", pid: Int32 = 4242, atLogin: Bool = false) -> AppControl.Status {
        AppControl.Status(
            appVersion: version, processID: pid, bundlePath: nil, startsAtLogin: atLogin, hooksConnected: true)
    }
}
