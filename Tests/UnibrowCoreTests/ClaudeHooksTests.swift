import Foundation
import Testing
@testable import UnibrowCore

@Suite struct ClaudeHooksTests {
    private func home() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "claudehooks-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func withoutClaudeCodeNothingIsCreated() throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let file = ClaudeHooks.settingsFile(home: home, environment: [:])
        #expect(ClaudeHooks.connect(file: file) == .claudeMissing)
        #expect(!FileManager.default.fileExists(atPath: home.appending(path: ".claude").path))
    }

    @Test func connectKeepsACopyThePermissionsAndTheRest() throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let file = ClaudeHooks.settingsFile(home: home, environment: [:])
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let original = Data(#"{"model":"opus"}"#.utf8)
        try original.write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)

        #expect(ClaudeHooks.connect(file: file) == nil)
        #expect(ClaudeHooks.isConnected(file: file))
        let backup = file.deletingLastPathComponent().appending(path: "settings.json.before-unibrow")
        #expect(try Data(contentsOf: backup) == original)
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        // The copy can hold the same secrets: it is as private as the original.
        #expect(try FileManager.default.attributesOfItem(atPath: backup.path)[.posixPermissions] as? Int == 0o600)
        // No temporary file is left beside them.
        let names = try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path)
        #expect(Set(names) == ["settings.json", "settings.json.before-unibrow"])

        // A second connect changes nothing, and the first copy is the one kept.
        let connected = try Data(contentsOf: file)
        #expect(ClaudeHooks.connect(file: file) == nil)
        #expect(try Data(contentsOf: file) == connected)
        #expect(try Data(contentsOf: backup) == original)

        #expect(ClaudeHooks.disconnect(file: file) == nil)
        #expect(!ClaudeHooks.isConnected(file: file))
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: String]
        #expect(root == ["model": "opus"])
    }

    @Test func aSymlinkedSettingsFileStaysASymlink() throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let file = ClaudeHooks.settingsFile(home: home, environment: [:])
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let real = home.appending(path: "dotfiles/claude-settings.json")
        try FileManager.default.createDirectory(at: real.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: real)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: real)

        #expect(ClaudeHooks.connect(file: file) == nil)
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: file.path)) != nil)
        #expect(HookSettings.isInstalled(in: try Data(contentsOf: real)))
    }

    @Test func aBrokenSettingsFileIsLeftAlone() throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let file = ClaudeHooks.settingsFile(home: home, environment: [:])
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let broken = Data("{ not json".utf8)
        try broken.write(to: file)
        #expect(ClaudeHooks.connect(file: file) == .unreadableSettings)
        #expect(try Data(contentsOf: file) == broken)
    }

    @Test func aFreshClaudeFolderGetsANewSettingsFile() throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let file = ClaudeHooks.settingsFile(home: home, environment: [:])
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        #expect(ClaudeHooks.connect(file: file) == nil)
        #expect(ClaudeHooks.isConnected(file: file))
        // A file the app creates is the owner's alone.
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        #expect(ClaudeHooks.disconnect(file: file) == nil)
    }

    @Test func aSharedFileKeepsItsOwnPermissions() throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let file = ClaudeHooks.settingsFile(home: home, environment: [:])
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        #expect(ClaudeHooks.connect(file: file) == nil)
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o644)
    }

    @Test func theCommandLineVerbsConnectReportAndDisconnect() throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let file = ClaudeHooks.settingsFile(home: home, environment: [:])
        #expect(file.path.hasSuffix("/.claude/settings.json"))
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)

        #expect(ClaudeHooks.command(["Unibrow", "status"], file: file)?.code == 3)
        #expect(ClaudeHooks.command(["Unibrow", "connect"], file: file)?.code == 0)
        #expect(ClaudeHooks.command(["Unibrow", "status"], file: file)?.code == 0)
        #expect(ClaudeHooks.command(["Unibrow", "disconnect"], file: file)?.code == 0)
        #expect(ClaudeHooks.command(["Unibrow", "status"], file: file)?.code == 3)

        // Not verbs: the app starts as usual.
        #expect(ClaudeHooks.command(["Unibrow"], file: file) == nil)
        #expect(ClaudeHooks.command(["Unibrow", "-NSDocumentRevisionsDebugMode", "YES"], file: file) == nil)
        #expect(ClaudeHooks.command(["Unibrow", "launch"], file: file) == nil)
    }

    @Test func claudeConfigDirIsHonouredWhenAbsolute() {
        let home = URL(filePath: "/Users/someone")
        #expect(
            ClaudeHooks.settingsFile(home: home, environment: ["CLAUDE_CONFIG_DIR": "/Users/someone/.claude-work"]).path
                == "/Users/someone/.claude-work/settings.json")
        #expect(
            ClaudeHooks.settingsFile(home: home, environment: ["CLAUDE_CONFIG_DIR": "relative/dir"]).path
                == "/Users/someone/.claude/settings.json")
    }

    @Test func disconnectingWhatWasNeverConnectedLeavesTheFileByteForByte() throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let file = ClaudeHooks.settingsFile(home: home, environment: [:])
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Someone else's formatting and key order, with a hook of their own.
        let theirs = Data(#"{"model":"opus",   "hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}]}}"#.utf8)
        try theirs.write(to: file)

        #expect(ClaudeHooks.disconnect(file: file) == nil)
        #expect(try Data(contentsOf: file) == theirs)
        let names = try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path)
        #expect(names == ["settings.json"])

        // Connecting twice writes once: the second time nothing changes.
        #expect(ClaudeHooks.connect(file: file) == nil)
        let connected = try Data(contentsOf: file)
        #expect(ClaudeHooks.connect(file: file) == nil)
        #expect(try Data(contentsOf: file) == connected)
    }
}
