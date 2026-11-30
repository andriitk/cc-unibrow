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

    @Test func theSwiftListMatchesThePluginsHooksFile() throws {
        let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "plugin/hooks/hooks.json")
        let plugin = try #require(try object(Data(contentsOf: file))["hooks"] as? [String: [[String: Any]]])
        var expected: [HookSettings.Hook] = []
        for (event, groups) in plugin where event != "SessionStart" {
            for group in groups {
                let entry = try #require((group["hooks"] as? [[String: Any]])?.first)
                expected.append(HookSettings.Hook(
                    event: event, timeout: try #require(entry["timeout"] as? Int),
                    isAsync: entry["async"] as? Bool ?? false, matcher: group["matcher"] as? String))
            }
        }
        let sort: (HookSettings.Hook, HookSettings.Hook) -> Bool = { $0.event < $1.event }
        #expect(HookSettings.hooks.sorted(by: sort) == expected.sorted(by: sort))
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
