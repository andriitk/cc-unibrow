public import Foundation

/// What **Uninstall Unibrow…** removes, in order: the app's hooks in Claude
/// Code's settings, the app's own folder, then the app itself. Things go to
/// the Trash through `trash`, never deleted in place, so a mistake can be
/// undone. Running it again after a failure only does what is still left.
public struct AppRemoval {
    /// Claude Code's settings file (`ClaudeHooks.settingsFile`).
    public var settingsFile: URL
    /// The app's folder (`Paths.supportDirectory()`).
    public var supportDirectory: URL
    /// The link under the folder's name before 0.4.9 (`Paths.legacySupportDirectory()`); `nil` to leave it.
    public var legacyLink: URL?
    /// The running app's bundle; `nil` when it is not a bundle (`swift run`).
    public var appBundle: URL?
    /// Moves one item to the Trash.
    public var trash: (URL) throws -> Void

    /// Memberwise.
    public init(
        settingsFile: URL, supportDirectory: URL, legacyLink: URL? = nil, appBundle: URL?,
        trash: @escaping (URL) throws -> Void
    ) {
        self.settingsFile = settingsFile
        self.supportDirectory = supportDirectory
        self.legacyLink = legacyLink
        self.appBundle = appBundle
        self.trash = trash
    }

    /// Removes everything; returns what could not be removed, in plain words (empty when all went well). The app is
    /// left in place when anything before it failed, so the user can try again from the menu.
    public func run() -> [String] {
        var problems: [String] = []
        if ClaudeHooks.isConnected(file: settingsFile), let problem = ClaudeHooks.disconnect(file: settingsFile) {
            problems.append(problem.text)
        }
        let manager = FileManager.default
        if manager.fileExists(atPath: supportDirectory.path(percentEncoded: false)) {
            do {
                try trash(supportDirectory)
            } catch {
                problems.append("Could not move Unibrow's folder to the Trash: \(error.localizedDescription)")
            }
        }
        // The link the folder move left under the old name (``SupportFolderMove``); only ever a link.
        if let legacyLink, (try? manager.destinationOfSymbolicLink(atPath: legacyLink.path(percentEncoded: false))) != nil {
            do {
                try trash(legacyLink)
            } catch {
                problems.append("Could not move Unibrow's old folder link to the Trash: \(error.localizedDescription)")
            }
        }
        guard problems.isEmpty, let appBundle, appBundle.pathExtension == "app",
              manager.fileExists(atPath: appBundle.path(percentEncoded: false))
        else { return problems }
        do {
            try trash(appBundle)
        } catch {
            problems.append("Could not move Unibrow to the Trash: \(error.localizedDescription)")
        }
        return problems
    }
}
