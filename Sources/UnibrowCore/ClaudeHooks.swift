public import Foundation

/// Connects Claude Code by writing Unibrow's hooks into its user settings
/// (`~/.claude/settings.json`), and takes them out again. The transform is
/// `HookSettings`; this is the file work around it.
///
/// Careful with a file that is not ours: it is rewritten only when it parses,
/// a copy of the original is kept beside it the first time, a symlinked
/// settings file stays a symlink, and its permissions are kept.
public enum ClaudeHooks {
    public enum Problem: Error, Equatable {
        /// There is no `~/.claude` folder: Claude Code has not run on this Mac.
        case claudeMissing
        /// The settings file is not JSON Claude Code would write; untouched.
        case unreadableSettings
        case cannotWrite(String)

        public var text: String {
            switch self {
            case .claudeMissing: "Claude Code was not found on this Mac (no ~/.claude folder). Run claude once, then connect."
            case .unreadableSettings: "~/.claude/settings.json could not be read as settings, so it was left untouched."
            case .cannotWrite(let reason): "Could not write ~/.claude/settings.json: \(reason)"
            }
        }
    }

    public static func settingsFile(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        home.appending(path: ".claude/settings.json")
    }

    public static func isConnected(file: URL = settingsFile()) -> Bool {
        HookSettings.isInstalled(in: try? Data(contentsOf: file))
    }

    public static func connect(file: URL = settingsFile()) -> Problem? {
        rewrite(file) { settings throws(HookSettings.Failure) in try HookSettings.installing(into: settings) }
    }

    public static func disconnect(file: URL = settingsFile()) -> Problem? {
        guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return nil }
        return rewrite(file) { settings throws(HookSettings.Failure) in try HookSettings.removing(from: settings) }
    }

    private static func rewrite(
        _ file: URL, _ transform: (Data?) throws(HookSettings.Failure) -> Data
    ) -> Problem? {
        let manager = FileManager.default
        var isDirectory: ObjCBool = false
        let folder = file.deletingLastPathComponent()
        guard manager.fileExists(atPath: folder.path(percentEncoded: false), isDirectory: &isDirectory),
              isDirectory.boolValue
        else { return .claudeMissing }

        // Write through a symlink (dotfile managers), never over it.
        let target = file.resolvingSymlinksInPath()
        let path = target.path(percentEncoded: false)
        let exists = manager.fileExists(atPath: path)
        let original: Data?
        if exists {
            guard let data = try? Data(contentsOf: target) else { return .cannotWrite("the file cannot be read") }
            original = data
        } else {
            original = nil
        }
        let updated: Data
        do {
            updated = try transform(original)
        } catch {
            return .unreadableSettings
        }
        guard updated != original else { return nil }
        do {
            let backup = target.deletingLastPathComponent().appending(path: "settings.json.before-unibrow")
            if let original, !manager.fileExists(atPath: backup.path(percentEncoded: false)) {
                try original.write(to: backup, options: .atomic)
            }
            let permissions = (try? manager.attributesOfItem(atPath: path))?[.posixPermissions]
            try updated.write(to: target, options: .atomic)
            if let permissions { try? manager.setAttributes([.posixPermissions: permissions], ofItemAtPath: path) }
            return nil
        } catch {
            return .cannotWrite(error.localizedDescription)
        }
    }
}
