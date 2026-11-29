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

    /// Claude Code's user settings: in `CLAUDE_CONFIG_DIR` when that names an
    /// absolute folder (as Claude Code itself reads it), else in `~/.claude`.
    ///
    /// No defaults on purpose, here and on the functions below: the caller
    /// names the home folder, the environment and the file, so nothing but
    /// the app can reach a user's real settings by leaving an argument out
    /// (a test run once did, through a default).
    public static func settingsFile(home: URL, environment: [String: String]) -> URL {
        if let folder = environment["CLAUDE_CONFIG_DIR"], folder.hasPrefix("/") {
            return URL(filePath: folder, directoryHint: .isDirectory).appending(path: "settings.json")
        }
        return home.appending(path: ".claude/settings.json")
    }

    /// The app's command-line verbs, for scripts and for Homebrew's uninstall:
    /// `connect`, `disconnect`, `status`. Returns the exit code and the line
    /// to print, or `nil` when the arguments are not a verb (the app starts).
    public static func command(_ arguments: [String], file: URL) -> (code: Int32, message: String)? {
        guard arguments.count == 2 else { return nil }
        switch arguments[1] {
        case "connect":
            if let problem = connect(file: file) { return (1, problem.text) }
            return (0, "Connected: Unibrow's hooks are in \(file.path(percentEncoded: false)).")
        case "disconnect":
            if let problem = disconnect(file: file) { return (1, problem.text) }
            return (0, "Disconnected: Unibrow's hooks are not in \(file.path(percentEncoded: false)).")
        case "status":
            return isConnected(file: file) ? (0, "connected") : (3, "not connected")
        default:
            return nil
        }
    }

    public static func isConnected(file: URL) -> Bool {
        HookSettings.isInstalled(in: try? Data(contentsOf: file))
    }

    public static func connect(file: URL) -> Problem? {
        rewrite(file) { settings throws(HookSettings.Failure) in try HookSettings.installing(into: settings) }
    }

    public static func disconnect(file: URL) -> Problem? {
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
        // Nothing of ours to add or take out: the file is left exactly as it
        // is, bytes and formatting (a rewrite would only reorder its keys).
        guard updated != original, !sameSettings(updated, original) else { return nil }
        // The settings can hold secrets (`env`): the copy and the new file are
        // created with the original's permissions (owner-only when there is no
        // original), never looser, not even for a moment.
        let mode: mode_t
        if exists {
            guard let recorded = (try? manager.attributesOfItem(atPath: path))?[.posixPermissions] as? NSNumber else {
                return .cannotWrite("the file's permissions cannot be read")
            }
            mode = mode_t(recorded.uint16Value) & 0o777
        } else {
            mode = 0o600
        }
        let backup = target.deletingLastPathComponent().appending(path: "settings.json.before-unibrow")
        if let original, !manager.fileExists(atPath: backup.path(percentEncoded: false)) {
            if let reason = writeNew(original, to: backup, mode: mode) { return .cannotWrite(reason) }
        }
        if let reason = writeNew(updated, to: target, mode: mode) { return .cannotWrite(reason) }
        return nil
    }

    /// Whether two settings files hold the same JSON, whatever their formatting.
    private static func sameSettings(_ lhs: Data, _ rhs: Data?) -> Bool {
        guard let rhs,
              let left = try? JSONSerialization.jsonObject(with: lhs) as? NSDictionary,
              let right = try? JSONSerialization.jsonObject(with: rhs) as? NSDictionary
        else { return false }
        return left == right
    }

    /// Writes `data` to `url` through a new file beside it that has `mode`
    /// from its first byte (`O_EXCL`, then `fchmod` past the umask), then
    /// renames it into place. Returns why it failed, `nil` when done.
    private static func writeNew(_ data: Data, to url: URL, mode: mode_t) -> String? {
        let temporary = url.deletingLastPathComponent()
            .appending(path: ".\(url.lastPathComponent).unibrow-\(UUID().uuidString)")
        let path = temporary.path(percentEncoded: false)
        let descriptor = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { return String(cString: strerror(errno)) }
        var failure: String?
        if fchmod(descriptor, mode) != 0 {
            failure = String(cString: strerror(errno))
        } else {
            failure = data.withUnsafeBytes { buffer -> String? in
                var offset = 0
                while offset < buffer.count {
                    let written = write(descriptor, buffer.baseAddress?.advanced(by: offset), buffer.count - offset)
                    if written < 0 {
                        if errno == EINTR { continue }
                        return String(cString: strerror(errno))
                    }
                    offset += written
                }
                return nil
            }
            if failure == nil, fsync(descriptor) != 0 { failure = String(cString: strerror(errno)) }
        }
        close(descriptor)
        if failure == nil, rename(path, url.path(percentEncoded: false)) != 0 {
            failure = String(cString: strerror(errno))
        }
        if failure != nil { unlink(path) }
        return failure
    }
}
