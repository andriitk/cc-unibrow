public import Foundation

/// Moves the app's folder from its name before 0.4.9 (`cc-unibrow`) to `Unibrow`, once, at launch, before anything
/// reads or writes it. A link under the old name points at the new folder, so sessions that are running keep reaching
/// the relay by the old path. ``tidy(home:settingsFile:)`` then rewrites the hooks and, a launch later, removes the
/// link. Running it again changes nothing.
public enum SupportFolderMove {
    public enum Outcome: Equatable, Sendable {
        /// There was no old folder.
        case nothing
        /// The old folder was moved and a link left in its place.
        case moved
        /// Already done: the old name is a link.
        case alreadyMoved
        /// Both folders exist (the old one is not a link): the new one is used, the old one is left as it is.
        case bothExist
        /// The move failed; the old folder is left as it was and the new name is used from now on.
        case failed(String)
    }

    public static func run(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Outcome {
        let manager = FileManager.default
        let old = Paths.legacySupportDirectory(home: home)
        let new = Paths.supportDirectory(home: home)
        let oldPath = old.path(percentEncoded: false)
        if (try? manager.destinationOfSymbolicLink(atPath: oldPath)) != nil { return .alreadyMoved }
        var isFolder: ObjCBool = false
        guard manager.fileExists(atPath: oldPath, isDirectory: &isFolder), isFolder.boolValue else { return .nothing }
        if manager.fileExists(atPath: new.path(percentEncoded: false)) { return .bothExist }
        do {
            try manager.moveItem(at: old, to: new)
        } catch {
            return .failed(error.localizedDescription)
        }
        do {
            // Relative, so the link survives a renamed home folder.
            try manager.createSymbolicLink(atPath: oldPath, withDestinationPath: Paths.appSupportName)
        } catch {
            return .failed("moved, but no link at the old name: \(error.localizedDescription)")
        }
        return .moved
    }

    /// What ``tidy(home:settingsFile:)`` did.
    public enum Tidy: Equatable, Sendable {
        /// Nothing names the old folder and there is no link.
        case nothing
        /// Our hooks in Claude Code's settings now use the new path. The link stays for this run: sessions that
        /// were already running keep the commands they started with.
        case hooksRewritten
        /// No hook used the old path any more, so the link was removed.
        case linkRemoved
        /// The settings could not be rewritten, or the link not removed; the link stays and everything works.
        case failed(String)
    }

    /// After ``run(home:)``: ends the old name. Hooks of ours that still run the relay through the old path are
    /// rewritten with the new one (the same change Connect makes, with the same copy of the file kept first). On a
    /// launch that finds none left, the link under the old name is removed. So the link lives from the launch that
    /// moved the folder to the next one, which is as long as a session started before the move can need it.
    public static func tidy(
        home: URL = FileManager.default.homeDirectoryForCurrentUser, settingsFile: URL
    ) -> Tidy {
        if HookSettings.usesOldPath(in: try? Data(contentsOf: settingsFile)) {
            if let problem = ClaudeHooks.connect(file: settingsFile) { return .failed(problem.text) }
            return .hooksRewritten
        }
        let manager = FileManager.default
        let oldPath = Paths.legacySupportDirectory(home: home).path(percentEncoded: false)
        // Only ever a link: a real folder under the old name is never removed here.
        guard (try? manager.destinationOfSymbolicLink(atPath: oldPath)) != nil else { return .nothing }
        do {
            try manager.removeItem(atPath: oldPath)
        } catch {
            return .failed(error.localizedDescription)
        }
        return .linkRemoved
    }
}
