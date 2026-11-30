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

    static func status() async -> Status {
        guard let result = await run("claude plugin list --json") else { return .unknown }
        if result.status == 127 { return .claudeMissing }
        guard result.status == 0 else { return .unknown }
        return isEnabled(inListJSON: result.output) ? .installed : .notInstalled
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
