public import Foundation

/// Moves the app's folder from its name before 0.4.7 (`cc-unibrow`) to `Unibrow`, once, at launch, before anything
/// reads or writes it. A link under the old name points at the new folder, so what was written for the old path keeps
/// working: hook commands in Claude Code's settings (Connect rewrites them), an older plugin's scripts, a relay or a
/// socket reached by the old path. Running it again changes nothing.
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
}
