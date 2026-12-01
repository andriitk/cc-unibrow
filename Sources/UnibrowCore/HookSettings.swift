public import Foundation

/// Unibrow's hooks as entries of Claude Code's user settings
/// (`~/.claude/settings.json`, key `hooks`): what the app writes when it
/// connects Claude Code (Connect).
///
/// Pure transforms of the file's bytes. Everything that is not ours is kept
/// as it is; ours are recognised by the relay path in their command, so
/// connecting twice changes nothing and disconnecting removes exactly them.
public enum HookSettings {
    public struct Hook: Sendable, Equatable {
        public let event: String
        public let timeout: Int
        public let isAsync: Bool
        public let matcher: String?
    }

    /// The events the relay handles, with the timeout, mode and matcher each
    /// hook is registered with. The only source of this list (a test pins it).
    public static let hooks: [Hook] = [
        Hook(event: "PermissionRequest", timeout: 3600, isAsync: false, matcher: nil),
        Hook(event: "Elicitation", timeout: 120, isAsync: false, matcher: nil),
        Hook(event: "PostToolUse", timeout: 5, isAsync: true, matcher: nil),
        Hook(event: "PostToolUseFailure", timeout: 5, isAsync: true, matcher: nil),
        Hook(event: "PermissionDenied", timeout: 5, isAsync: true, matcher: nil),
        Hook(event: "PostToolBatch", timeout: 5, isAsync: true, matcher: nil),
        Hook(event: "UserPromptSubmit", timeout: 5, isAsync: true, matcher: nil),
        Hook(event: "Stop", timeout: 5, isAsync: true, matcher: nil),
        Hook(event: "StopFailure", timeout: 5, isAsync: true, matcher: nil),
        Hook(event: "Notification", timeout: 5, isAsync: true, matcher: "agent_needs_input"),
        Hook(event: "SubagentStart", timeout: 5, isAsync: true, matcher: nil),
        Hook(event: "SubagentStop", timeout: 5, isAsync: true, matcher: nil),
        Hook(event: "SessionEnd", timeout: 5, isAsync: true, matcher: nil),
    ]

    /// Part of every command of ours and of nothing else: the relay's stable
    /// path under the user's Library.
    public static let marker = "Application Support/Unibrow/bin/unibrow-hook"

    /// The same path under the folder's name before 0.4.9: commands written then are still ours. They keep working
    /// through the link ``SupportFolderMove`` leaves until the app rewrites them with the new path.
    public static let legacyMarker = "Application Support/cc-unibrow/bin/unibrow-hook"

    /// The command for one event. It never breaks a session: without the app
    /// (removed, never started) it reads its input to the end and exits 0,
    /// which Claude Code takes as "no decision".
    public static func command(for event: String) -> String {
        "h=\"$HOME/Library/\(marker)\"; if [ -x \"$h\" ]; then exec \"$h\" \(event); fi; "
            + "cat >/dev/null 2>&1; exit 0"
    }

    public enum Failure: Error, Equatable {
        /// The file is not a JSON object, or its `hooks` is not what Claude
        /// Code writes there. Nothing is changed.
        case unreadable
    }

    /// Whether every hook of ours is in the settings.
    public static func isInstalled(in settings: Data?) -> Bool {
        guard let root = try? object(settings), let all = root["hooks"] as? [String: Any] else { return false }
        return hooks.allSatisfy { hook in
            (all[hook.event] as? [Any] ?? []).contains { isOurs($0) }
        }
    }

    /// Whether a hook of ours still runs the relay through the folder's old name (``legacyMarker``).
    public static func usesOldPath(in settings: Data?) -> Bool {
        guard let root = try? object(settings), let all = root["hooks"] as? [String: Any] else { return false }
        return all.values.contains { groups in
            (groups as? [Any] ?? []).contains { group in
                guard isOurs(group), let entries = (group as? [String: Any])?["hooks"] as? [Any] else { return false }
                return entries.contains { (($0 as? [String: Any])?["command"] as? String)?.contains(legacyMarker) == true }
            }
        }
    }

    /// The settings with our hooks added (replacing older ones of ours).
    /// `settings` is the file's content, `nil` when there is no file yet.
    public static func installing(into settings: Data?) throws(Failure) -> Data {
        var root = try object(removing(from: settings))
        var all = root["hooks"] as? [String: Any] ?? [:]
        for hook in hooks {
            var groups = all[hook.event] as? [Any] ?? []
            var entry: [String: Any] = ["type": "command", "command": command(for: hook.event), "timeout": hook.timeout]
            if hook.isAsync { entry["async"] = true }
            var group: [String: Any] = ["hooks": [entry]]
            if let matcher = hook.matcher { group["matcher"] = matcher }
            groups.append(group)
            all[hook.event] = groups
        }
        root["hooks"] = all
        return try data(root)
    }

    /// The settings without our hooks; an event left with no hooks, and a
    /// `hooks` left with no events, are dropped.
    public static func removing(from settings: Data?) throws(Failure) -> Data {
        var root = try object(settings)
        guard root["hooks"] != nil else { return try data(root) }
        guard var all = root["hooks"] as? [String: Any] else { throw .unreadable }
        for (event, value) in all {
            guard let groups = value as? [Any] else { throw .unreadable }
            let kept = groups.filter { !isOurs($0) }
            if kept.isEmpty { all[event] = nil } else { all[event] = kept }
        }
        if all.isEmpty { root["hooks"] = nil } else { root["hooks"] = all }
        return try data(root)
    }

    /// A group is ours when every command in it is ours (we write one command
    /// per group, so a group the user wrote is never taken for ours).
    private static func isOurs(_ group: Any) -> Bool {
        guard let entries = (group as? [String: Any])?["hooks"] as? [Any], !entries.isEmpty else { return false }
        return entries.allSatisfy { entry in
            guard let command = (entry as? [String: Any])?["command"] as? String else { return false }
            return command.contains(marker) || command.contains(legacyMarker)
        }
    }

    private static func object(_ settings: Data?) throws(Failure) -> [String: Any] {
        guard let settings, !settings.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) else {
            return [:]
        }
        guard settings.count <= 4_000_000,
              let root = try? JSONSerialization.jsonObject(with: settings) as? [String: Any]
        else { throw .unreadable }
        return root
    }

    private static func data(_ root: [String: Any]) throws(Failure) -> Data {
        guard let data = try? JSONSerialization.data(
            withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        else { throw .unreadable }
        return data + Data("\n".utf8)
    }
}
