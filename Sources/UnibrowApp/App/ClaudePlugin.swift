import Foundation
import os

/// Tells through the `claude` CLI whether a copy of the retired Claude Code
/// plugin is still installed. The plugin is no longer distributed, but an
/// installed copy keeps delivering hooks from Claude Code's cache: then its
/// hooks already reach the app, and the app does not add its own
/// (`ClaudeHooks`), so no request arrives twice.
///
/// The CLI is run through the user's login shell: a GUI app does not inherit
/// the PATH where `claude` lives (Homebrew, npm, ~/.local/bin…).
enum ClaudePlugin {
    enum Status: Equatable {
        case unknown
        case installed
        case notInstalled
        /// The `claude` command was not found.
        case claudeMissing
    }

    static let id = "cc-unibrow@cc-unibrow"
    static let repository = "andriitk/unibrow"

    /// What a hook event says about the plugin while the app's own hooks are not connected. Only when the CLI could
    /// not tell: an event then proves that something delivers hooks, and that can only be the plugin. A definite "not
    /// installed" stays: sessions started before the plugin was removed keep sending its hooks until they end, and
    /// taking those for an installed plugin would hide Connect from the very user who has to connect.
    static func afterHookEvent(_ status: Status, hooksConnected: Bool) -> Status {
        guard !hooksConnected else { return status }
        switch status {
        case .unknown, .claudeMissing: return .installed
        case .installed, .notInstalled: return status
        }
    }

    private static let logger = Logger(subsystem: "dev.andriitk.unibrow", category: "plugin")

    /// Asks the CLI. `home`: the user's home folder, where two installers put `claude` outside the login shell's PATH.
    static func status(home: URL) async -> Status {
        var result = await run("claude plugin list --json")
        // Not on the PATH, but installed where some installers put it (reached through an alias in interactive
        // shells only): ask that copy.
        if result?.status == 127, let path = installedExecutable(home: home) {
            result = await run("\(quoted(path)) plugin list --json")
        }
        return status(exitCode: result?.status, output: result?.output ?? "")
    }

    /// What the CLI's answer means; `exitCode` is `nil` when it could not be run or did not end in time.
    static func status(exitCode: Int32?, output: String) -> Status {
        switch exitCode {
        case 127: .claudeMissing
        case 0: isEnabled(inListJSON: output) ? .installed : .notInstalled
        default: .unknown
        }
    }

    /// Whether Claude Code is on this Mac, without starting it: the command in the login shell's PATH, or a copy
    /// where its installers put one. The cheap check that runs when the menu opens.
    static func isClaudeFound(home: URL) async -> Bool {
        if installedExecutable(home: home) != nil { return true }
        return await run("command -v claude >/dev/null 2>&1", timeout: .seconds(15))?.status == 0
    }

    /// Where Claude Code's installers put `claude` that a login shell's PATH may not cover.
    static func knownExecutables(home: URL) -> [String] {
        [".local/bin/claude", ".claude/local/claude"].map { home.appending(path: $0).path(percentEncoded: false) }
    }

    /// The first of ``knownExecutables(home:)`` that is there and can be run.
    static func installedExecutable(
        home: URL, isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) -> String? {
        knownExecutables(home: home).first(where: isExecutable)
    }

    /// `path` as one shell word.
    static func quoted(_ path: String) -> String {
        "'" + path.replacing("'", with: "'\\''") + "'"
    }

    /// `claude plugin list --json` prints an array of `{id, enabled, …}`.
    /// Login shells may print banners first, so start at the first `[`.
    static func isEnabled(inListJSON output: String) -> Bool {
        struct Entry: Decodable {
            let id: String
            let enabled: Bool?
        }
        guard let start = output.firstIndex(of: "["),
              let entries = try? JSONDecoder().decode([Entry].self, from: Data(output[start...].utf8))
        else { return false }
        return entries.contains { $0.id == id && $0.enabled != false }
    }

    // MARK: - Shell

    private struct Result {
        let status: Int32
        let output: String
    }

    /// Runs `command` in the user's login shell, off the main thread, with a timeout.
    private static func run(_ command: String, timeout: Duration = .seconds(60)) async -> Result? {
        await Task.detached(priority: .utility) { () -> Result? in
            let shell = ProcessInfo.processInfo.environment["SHELL"].flatMap { $0.isEmpty ? nil : $0 } ?? "/bin/zsh"
            let process = Process()
            process.executableURL = URL(filePath: shell)
            process.arguments = ["-l", "-c", command]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            process.standardInput = FileHandle.nullDevice
            do {
                try process.run()
            } catch {
                logger.error("Cannot run the login shell: \(error.localizedDescription, privacy: .public)")
                return nil
            }

            let deadline = DispatchTime.now() + .seconds(Int(timeout.components.seconds))
            DispatchQueue.global().asyncAfter(deadline: deadline) {
                if process.isRunning { process.terminate() }
            }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return Result(status: process.terminationStatus, output: String(decoding: data, as: UTF8.self))
        }.value
    }
}
