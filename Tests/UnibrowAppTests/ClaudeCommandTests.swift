import Foundation
import Testing
import UnibrowCore
@testable import UnibrowApp

/// `Unibrow connect | disconnect | status` from a script, on a Mac with and without Claude Code. Every test works in
/// its own made-up home folder.
@Suite("Command-line verbs")
struct ClaudeCommandTests {
    private func home() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "claudecommand-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func contents(of folder: URL) -> [String] {
        (try? FileManager.default.subpathsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
    }

    /// Even with a `~/.claude` folder left behind: no `claude` command, so no settings file.
    @Test func connectCreatesNothingWithoutClaudeCode() async throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let file = ClaudeHooks.settingsFile(home: home, environment: [:])

        var result = await ClaudeCommand.run(["Unibrow", "connect"], file: file) { false }
        #expect(result?.code == 4)
        #expect(result?.message == "Claude Code was not found on this Mac. Nothing was changed.")
        #expect(contents(of: home).isEmpty, "no folder was created")

        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        result = await ClaudeCommand.run(["Unibrow", "connect"], file: file) { false }
        #expect(result?.code == 4)
        #expect(contents(of: home) == [".claude"], "no settings file was created")
    }

    /// A script can tell "no Claude Code" from a failed write and from "not connected".
    @Test func theCodeForMissingClaudeCodeIsItsOwn() async throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let file = ClaudeHooks.settingsFile(home: home, environment: [:])
        // Claude Code is there but never ran (no folder): the write fails with 1.
        #expect(await ClaudeCommand.run(["Unibrow", "connect"], file: file) { true }?.code == 1)
        #expect(await ClaudeCommand.run(["Unibrow", "status"], file: file) { true }?.code == 3)
        #expect(ClaudeCommand.claudeNotFoundCode == 4)
    }

    @Test func connectWorksAsBeforeWithClaudeCode() async throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let file = ClaudeHooks.settingsFile(home: home, environment: [:])
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        #expect(await ClaudeCommand.run(["Unibrow", "connect"], file: file) { true }?.code == 0)
        #expect(ClaudeHooks.isConnected(file: file))
    }

    /// Homebrew's uninstall runs `disconnect`: it removes the hooks whether or not Claude Code is still there, and
    /// never asks.
    @Test func disconnectAndStatusNeverLookForClaudeCode() async throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let file = ClaudeHooks.settingsFile(home: home, environment: [:])
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        #expect(ClaudeHooks.connect(file: file) == nil)

        let asked = Asked()
        #expect(await ClaudeCommand.run(["Unibrow", "status"], file: file) { await asked.note() }?.code == 0)
        let result = await ClaudeCommand.run(["Unibrow", "disconnect"], file: file) { await asked.note() }
        #expect(result?.code == 0)
        #expect(!ClaudeHooks.isConnected(file: file))
        #expect(await ClaudeCommand.run(["Unibrow", "status"], file: file) { await asked.note() }?.code == 3)
        // Nothing to disconnect is still a success.
        #expect(await ClaudeCommand.run(["Unibrow", "disconnect"], file: file) { await asked.note() }?.code == 0)
        #expect(await asked.count == 0)
    }

    @Test func otherArgumentsStartTheApp() async {
        let file = URL(filePath: "/nonexistent/settings.json")
        #expect(await ClaudeCommand.run(["Unibrow"], file: file) { true } == nil)
        #expect(await ClaudeCommand.run(["Unibrow", "update"], file: file) { true } == nil)
        #expect(await ClaudeCommand.run(["Unibrow", "-NSDocumentRevisionsDebugMode", "YES"], file: file) { true } == nil)
        #expect(!ClaudeCommand.isVerb(["Unibrow", "screen"]))
        #expect(ClaudeCommand.isVerb(["Unibrow", "connect"]))
    }

    /// The menu's Connect and the verb share one rule.
    @Test func theAppAndTheVerbDecideTheSameWay() {
        #expect(ClaudeSetup.mayConnect(status: .claudeMissing) == ClaudeSetup.mayConnect(claudeFound: false))
        #expect(ClaudeSetup.mayConnect(status: .notInstalled) == ClaudeSetup.mayConnect(claudeFound: true))
        #expect(!ClaudeSetup.mayConnect(claudeFound: false))
    }
}

/// Counts how often the verbs asked whether Claude Code is there.
private actor Asked {
    private(set) var count = 0
    func note() -> Bool {
        count += 1
        return false
    }
}

private func == (lhs: (code: Int32, message: String)?, rhs: (code: Int32, message: String)?) -> Bool {
    lhs?.code == rhs?.code && lhs?.message == rhs?.message
}
