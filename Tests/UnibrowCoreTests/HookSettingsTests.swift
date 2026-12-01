import Foundation
import Testing
@testable import UnibrowCore

@Suite struct HookSettingsTests {
    private func object(_ data: Data) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private let theirs = Data("""
        {
          "model": "opus",
          "permissions": { "allow": ["Bash(ls:*)"], "defaultMode": "plan" },
          "hooks": {
            "Stop": [ { "hooks": [ { "type": "command", "command": "say done", "timeout": 3 } ] } ],
            "PreToolUse": [ { "matcher": "Bash", "hooks": [ { "type": "command", "command": "~/bin/guard" } ] } ]
          }
        }
        """.utf8)

    /// The list is the contract with Claude Code and with every Mac already
    /// connected: an event, timeout, mode or matcher changes only on purpose,
    /// here and in `HookSettings.hooks` together.
    @Test func theHookListIsPinned() throws {
        // event, timeout in seconds, async, matcher
        let pinned: [(String, Int, Bool, String?)] = [
            ("PermissionRequest", 3600, false, nil),
            ("Elicitation", 120, false, nil),
            ("PostToolUse", 5, true, nil),
            ("PostToolUseFailure", 5, true, nil),
            ("PermissionDenied", 5, true, nil),
            ("PostToolBatch", 5, true, nil),
            ("UserPromptSubmit", 5, true, nil),
            ("Stop", 5, true, nil),
            ("StopFailure", 5, true, nil),
            ("Notification", 5, true, "agent_needs_input"),
            ("SubagentStart", 5, true, nil),
            ("SubagentStop", 5, true, nil),
            ("SessionEnd", 5, true, nil),
        ]
        let expected = pinned.map { HookSettings.Hook(event: $0.0, timeout: $0.1, isAsync: $0.2, matcher: $0.3) }
        #expect(HookSettings.hooks == expected)
        #expect(Set(HookSettings.hooks.map(\.event)) == Set(HookEvent.allCases.map(\.rawValue)))

        // What is written to the settings file says the same, entry by entry.
        let written = try #require(
            try object(HookSettings.installing(into: nil))["hooks"] as? [String: [[String: Any]]])
        #expect(written.count == pinned.count)
        for (event, timeout, isAsync, matcher) in pinned {
            let groups = try #require(written[event])
            #expect(groups.count == 1, "\(event)")
            let entries = try #require(groups[0]["hooks"] as? [[String: Any]])
            #expect(entries.count == 1, "\(event)")
            #expect(entries[0]["type"] as? String == "command", "\(event)")
            #expect(entries[0]["command"] as? String == HookSettings.command(for: event), "\(event)")
            #expect(entries[0]["timeout"] as? Int == timeout, "\(event)")
            #expect(entries[0]["async"] as? Bool == (isAsync ? true : nil), "\(event)")
            #expect(groups[0]["matcher"] as? String == matcher, "\(event)")
        }
    }

    @Test func installingIntoNothingWritesOnlyOurHooks() throws {
        for empty in [nil, Data(), Data("  \n".utf8)] as [Data?] {
            let written = try HookSettings.installing(into: empty)
            let root = try object(written)
            #expect(Set(root.keys) == ["hooks"])
            let hooks = try #require(root["hooks"] as? [String: [[String: Any]]])
            #expect(Set(hooks.keys) == Set(HookSettings.hooks.map(\.event)))
            #expect(hooks["Notification"]?.first?["matcher"] as? String == "agent_needs_input")
            let request = try #require((hooks["PermissionRequest"]?.first?["hooks"] as? [[String: Any]])?.first)
            #expect(request["timeout"] as? Int == 3600 && request["async"] == nil)
            #expect(HookSettings.isInstalled(in: written))
        }
        #expect(!HookSettings.isInstalled(in: nil))
    }

    @Test func theUsersOwnSettingsAndHooksAreKept() throws {
        let written = try HookSettings.installing(into: theirs)
        let root = try object(written)
        #expect(root["model"] as? String == "opus")
        #expect((root["permissions"] as? [String: Any])?["defaultMode"] as? String == "plan")
        let hooks = try #require(root["hooks"] as? [String: [[String: Any]]])
        #expect(hooks["Stop"]?.count == 2)
        #expect((hooks["Stop"]?.first?["hooks"] as? [[String: Any]])?.first?["command"] as? String == "say done")
        #expect(hooks["PreToolUse"]?.count == 1)
    }

    @Test func connectingTwiceChangesNothingAndDisconnectingRestoresTheFile() throws {
        let once = try HookSettings.installing(into: theirs)
        let twice = try HookSettings.installing(into: once)
        #expect(once == twice)

        let removed = try HookSettings.removing(from: twice)
        #expect(!HookSettings.isInstalled(in: removed))
        let before = try object(theirs) as NSDictionary
        #expect(before.isEqual(try object(removed)))

        // With nothing else in the file, nothing of ours is left behind.
        let alone = try HookSettings.removing(from: try HookSettings.installing(into: nil))
        #expect(try object(alone).isEmpty)
    }

    @Test func aFileThatIsNotSettingsIsNeverRewritten() {
        for bad in ["[1,2]", "{ broken", "\"text\"", "{\"hooks\": [1]}", "{\"hooks\": {\"Stop\": 3}}"] {
            #expect(throws: HookSettings.Failure.unreadable) {
                _ = try HookSettings.installing(into: Data(bad.utf8))
            }
        }
    }

    @Test func theCommandIsHarmlessWithoutTheApp() throws {
        // Run the real command with HOME pointing at an empty folder: no relay there.
        let home = FileManager.default.temporaryDirectory.appending(path: "hooksettings-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", HookSettings.command(for: "PermissionRequest")]
        process.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin"]
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = output
        try process.run()
        input.fileHandleForWriting.write(Data(#"{"tool_name":"Bash"}"#.utf8))
        try input.fileHandleForWriting.close()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        #expect(output.fileHandleForReading.readDataToEndOfFile().isEmpty)
    }

    /// Claude Code 2.1.299+ refuses an action when it cannot hand a hook its whole input, so the command must read
    /// its input to the end even when there is no app to pass it to. 4 MB is far more than a pipe holds: a command
    /// that exited without reading would break the pipe under the writer.
    @Test func withoutTheAppTheCommandStillReadsItsWholeInput() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "hooksettings-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        // A broken pipe must be an error of the write below, not the end of the test run.
        signal(SIGPIPE, SIG_IGN)
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", HookSettings.command(for: "PostToolUse")]
        process.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin"]
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = output
        try process.run()
        try input.fileHandleForWriting.write(contentsOf: Data(repeating: UInt8(ascii: "x"), count: 4_000_000))
        try input.fileHandleForWriting.close()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        #expect(output.fileHandleForReading.readDataToEndOfFile().isEmpty)
    }

    @Test func hooksWrittenForTheOldFolderNameAreStillOursAndConnectReplacesThem() throws {
        let fresh = try HookSettings.installing(into: theirs)
        let old = Data(String(decoding: fresh, as: UTF8.self)
            .replacingOccurrences(of: HookSettings.marker, with: HookSettings.legacyMarker).utf8)
        #expect(!String(decoding: old, as: UTF8.self).contains(HookSettings.marker))
        #expect(HookSettings.isInstalled(in: old))

        let rewritten = String(decoding: try HookSettings.installing(into: old), as: UTF8.self)
        #expect(!rewritten.contains(HookSettings.legacyMarker))
        #expect(rewritten.components(separatedBy: HookSettings.marker).count - 1 == HookSettings.hooks.count)
        // The user's own hooks stay.
        #expect(rewritten.contains("say done") && rewritten.contains("~/bin/guard"))

        let removed = String(decoding: try HookSettings.removing(from: old), as: UTF8.self)
        #expect(!removed.contains("unibrow-hook") && removed.contains("say done"))
    }
}
