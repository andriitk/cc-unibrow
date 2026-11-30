import Foundation
import UnibrowCore
@testable import UnibrowApp

/// Every dialog the app can show, with made-up but realistic values: what the wording tests read and the render
/// test draws.
enum DialogGallery {
    static let release = UpdateCheck.release(
        fromLatestJSON: Data(
            #"{"tag_name":"v0.4.9","html_url":"https://github.com/andriitk/unibrow/releases/tag/v0.4.9"}"#.utf8))!
    static let update = UpdateFlow.Update(release: release, current: "0.4.8")
    static let running = OtherCopies.Copy(path: "/Applications/Unibrow.app", version: "0.4.8")
    static let other = OtherCopies.Copy(path: "/Users/sam/Applications/Unibrow.app", version: "0.4.6")
    static let newer = OtherCopies.Copy(path: "/Users/sam/Applications/Unibrow.app", version: "0.4.9")

    static var all: [(name: String, dialog: UnibrowDialog)] {
        var list: [(String, UnibrowDialog?)] = [
            ("01-connect-offer", AppDialogs.connectOffer(settingsFile: "~/.claude/settings.json")),
            ("02-claude-not-found", AppDialogs.claudeNotFound),
            ("03-update-available", AppDialogs.update(.available(update))),
            ("04-update-downloading", AppDialogs.update(.installing(update, .downloading))),
            ("05-update-checking", AppDialogs.update(.installing(update, .checking))),
            ("06-update-restarting", AppDialogs.update(.installing(update, .restarting))),
            ("07-update-failed", AppDialogs.update(.failed(update, .checksum))),
            ("08-up-to-date", AppDialogs.update(.upToDate(current: "0.4.8"))),
            ("09-update-check-failed", AppDialogs.update(.checkFailed)),
            ("10-update-built-from-source", AppDialogs.update(.manual(update, .builtFromSource))),
            ("11-update-left-to-build", AppDialogs.update(.manual(update, .leftToBuild))),
            ("12-uninstall-confirm", AppDialogs.confirmUninstall(oldPlugin: false, homebrew: false)),
            ("13-uninstall-confirm-homebrew", AppDialogs.confirmUninstall(oldPlugin: false, homebrew: true)),
            ("14-uninstall-confirm-old-plugin", AppDialogs.confirmUninstall(oldPlugin: true, homebrew: true)),
            ("15-uninstall-problem", AppDialogs.uninstallProblems([
                "Could not write ~/.claude/settings.json: Permission denied",
                "Could not move Unibrow's folder to the Trash: The operation couldn’t be completed.",
            ])),
            ("16-other-copies-trash", AppDialogs.otherCopies(.offerToTrash([other]), running: running)),
            ("17-other-copies-newer", AppDialogs.otherCopies(.useNewer(newer), running: running)),
            ("18-could-not-connect", AppDialogs.couldNotConnect(ClaudeHooks.Problem.unreadableSettings.text)),
            ("19-could-not-disconnect", AppDialogs.couldNotDisconnect(
                ClaudeHooks.Problem.cannotWrite("Permission denied").text)),
        ]
        let failures: [(String, AppUpdater.Failure)] = [
            ("download", .download), ("unpack", .unpack), ("wrong-app", .wrongApp), ("signature", .signature),
            ("not-notarized", .notNotarized), ("replace", .replace("The disk is full.")),
        ]
        for (name, failure) in failures {
            list.append(("20-update-failed-\(name)", AppDialogs.update(.failed(update, failure))))
        }
        return list.compactMap { name, dialog in dialog.map { (name, $0) } }
    }
}
