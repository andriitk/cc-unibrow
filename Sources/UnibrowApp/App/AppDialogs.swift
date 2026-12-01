import Foundation
import UnibrowCore

/// Every dialog the app shows, as values: the wording lives here, in one place, and is tested and rendered without
/// opening a window.
enum AppDialogs {
    /// The ids the app's dialogs are shown under (``UnibrowDialogs``): one dialog of a kind at a time.
    enum ID {
        static let setup = "unibrow.setup"
        static let copies = "unibrow.copies"
        static let update = "unibrow.update"
        static let uninstall = "unibrow.uninstall"
        static let connection = "unibrow.connection"
    }

    // MARK: Claude Code

    /// The first-run offer. `settingsFile`: the file Connect changes, as the user would write it.
    static func connectOffer(settingsFile: String) -> UnibrowDialog {
        UnibrowDialog(
            title: "Show Claude Code's prompts in the notch?",
            message: "Connect adds a few lines to Claude Code's settings file and saves a copy of the file first. "
                + "You can disconnect any time from Unibrow's menu.",
            detail: settingsFile,
            primary: .init("Connect"), secondary: "Not Now")
    }

    static let claudeNotFound = UnibrowDialog(
        mark: .problem,
        title: "Claude Code was not found on this Mac",
        message: "Unibrow shows Claude Code's prompts, so it needs Claude Code installed to work. "
            + "Nothing was changed on this Mac.",
        primary: .init("OK"))

    static func couldNotConnect(_ problem: String) -> UnibrowDialog {
        UnibrowDialog(
            mark: .problem, title: "Could not connect to Claude Code", message: problem, primary: .init("OK"))
    }

    static func couldNotDisconnect(_ problem: String) -> UnibrowDialog {
        UnibrowDialog(
            mark: .problem, title: "Could not disconnect from Claude Code", message: problem, primary: .init("OK"))
    }

    // MARK: Other copies

    /// `nil` when there is nothing to say.
    static func otherCopies(_ advice: OtherCopies.Advice, running: OtherCopies.Copy) -> UnibrowDialog? {
        switch advice {
        case .none:
            return nil
        case .useNewer(let newer):
            return UnibrowDialog(
                title: "A newer copy of Unibrow is installed",
                message: "You opened \(label(running)). Quit it and open the newer copy, "
                    + "so only one answers Claude Code.",
                detail: label(newer),
                primary: .init("Quit This Copy"), secondary: "Close")
        case .offerToTrash(let copies):
            return UnibrowDialog(
                title: "Unibrow is installed twice",
                message: "You are running \(label(running)). One copy is enough: "
                    + "move the other to the Trash?",
                detail: copies.map(label).joined(separator: "\n"),
                primary: .init("Move to Trash"), secondary: "Keep Both")
        }
    }

    /// `~/Applications/Unibrow.app (0.4.8)`.
    private static func label(_ copy: OtherCopies.Copy) -> String {
        let path = (copy.path as NSString).abbreviatingWithTildeInPath
        return copy.version.map { "\(path) (\($0))" } ?? path
    }

    // MARK: Uninstall

    /// `oldPlugin`: a copy of the retired plugin is still installed. `homebrew`: Homebrew installed this app. Each
    /// leaves something Uninstall cannot remove, with the command that does.
    static func confirmUninstall(oldPlugin: Bool, homebrew: Bool) -> UnibrowDialog {
        var message = "Unibrow disconnects from Claude Code, removes its settings and activity history, and moves "
            + "itself to the Trash. Prompts go back to the terminal."
        var commands: [String] = []
        if oldPlugin { commands.append("claude plugin uninstall \(ClaudePlugin.id)") }
        if homebrew { commands.append("brew uninstall --cask unibrow") }
        switch (oldPlugin, homebrew) {
        case (true, true):
            message += " Its old Claude Code plugin and Homebrew's record stay. To remove them too, run:"
        case (true, false):
            message += " Its old Claude Code plugin stays and would install Unibrow again. To remove it too, run:"
        case (false, true):
            message += " Homebrew still lists Unibrow afterwards. To clear that, run:"
        case (false, false):
            break
        }
        return UnibrowDialog(
            title: "Uninstall Unibrow?", message: message,
            detail: commands.isEmpty ? nil : commands.joined(separator: "\n"),
            primary: .init("Uninstall", emphasis: .destructive), secondary: "Cancel")
    }

    /// The problems are sentences (``AppRemoval/run()``), so they are read as the message, not set apart like a path.
    static func uninstallProblems(_ problems: [String]) -> UnibrowDialog {
        let sentences = problems.map { $0.hasSuffix(".") ? $0 : $0 + "." }
        return UnibrowDialog(
            mark: .problem,
            title: "Unibrow could not be removed completely",
            message: (sentences + ["Unibrow stays installed; choose Uninstall again after fixing this."])
                .joined(separator: " "),
            primary: .init("OK"))
    }

    // MARK: Updates

    static let updateSteps = ["Download", "Check", "Restart"]

    /// What an update state shows; `nil` when it shows no dialog.
    static func update(_ state: UpdateFlow.State) -> UnibrowDialog? {
        switch state {
        case .idle, .checking:
            return nil
        case .checkFailed:
            return UnibrowDialog(
                mark: .problem,
                title: "Could not check for updates",
                message: "GitHub did not answer. Check your connection and try again.",
                primary: .init("Try Again"), secondary: "Close")
        case .upToDate(let current):
            return UnibrowDialog(
                mark: .pleased,
                title: "Unibrow is up to date",
                message: "Version \(current) is the latest release.",
                primary: .init("OK"))
        case .available(let update):
            return UnibrowDialog(
                title: "Unibrow \(update.release.version) is available",
                message: "You have \(update.current). Unibrow downloads the new version, checks its signature "
                    + "and restarts.",
                primary: .init("Install Update"), secondary: "Later")
        case .manual(let update, let ability):
            let why = switch ability {
            case .builtFromSource: "This copy was built from source, so it cannot check and replace itself."
            case .installs, .leftToBuild: "This build of Unibrow does not install updates itself."
            }
            return UnibrowDialog(
                title: "Unibrow \(update.release.version) is available",
                message: "You have \(update.current). \(why)",
                primary: .init("Open Releases Page"), secondary: "Close")
        case .installing(let update, let phase):
            let message = switch phase {
            case .downloading: "Downloading the new version."
            case .checking: "Checking the download: its checksum, its signature and Apple's notarization."
            case .restarting: "The new version is in place. Unibrow restarts now."
            }
            return UnibrowDialog(
                mark: .working,
                title: "Updating to Unibrow \(update.release.version)",
                message: message,
                progress: .init(steps: updateSteps, current: phase.rawValue),
                primary: nil)
        case .failed(let update, let failure):
            return UnibrowDialog(
                mark: .problem,
                title: "Unibrow was not updated",
                message: "\(failure.text) You still have \(update.current), and it works as before.",
                primary: .init("Try Again"), secondary: "Close")
        }
    }
}
