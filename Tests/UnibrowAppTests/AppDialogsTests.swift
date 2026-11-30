import Testing
import UnibrowCore
@testable import UnibrowApp

/// The app's dialogs as written: short, plain, and readable on their surface.
@Suite("Dialog wording and colours")
struct AppDialogsTests {
    @Test func everyDialogIsShortAndHasAWayOut() {
        for (name, dialog) in DialogGallery.all {
            #expect(dialog.title.count <= 44, "\(name): the title is long")
            #expect(dialog.message.count <= 260, "\(name): the message is long")
            #expect(!dialog.title.hasSuffix("."), "\(name)")
            // Only work in progress has no button.
            #expect((dialog.primary == nil) == (dialog.progress != nil), "\(name)")
            for title in [dialog.primary?.title, dialog.secondary].compactMap({ $0 }) {
                #expect(title.count <= 20, "\(name): \(title)")
            }
        }
    }

    /// The retired plugin is named only to someone who still has a copy of it, and only in Uninstall.
    @Test func noDialogMentionsAPluginUnlessOneIsInstalled() {
        for (name, dialog) in DialogGallery.all where name != "14-uninstall-confirm-old-plugin" {
            let text = [dialog.title, dialog.message, dialog.detail ?? ""].joined(separator: " ").lowercased()
            #expect(!text.contains("plugin"), "\(name)")
        }
        let withPlugin = AppDialogs.confirmUninstall(oldPlugin: true, homebrew: false)
        #expect(withPlugin.detail == "claude plugin uninstall cc-unibrow@cc-unibrow")
    }

    /// No link, no instructions, nothing to sell: only that it was not found and that nothing was changed.
    @Test func theNoteAboutMissingClaudeCodePointsNowhere() {
        let dialog = AppDialogs.claudeNotFound
        let text = (dialog.title + " " + dialog.message).lowercased()
        for word in ["http", "install it", "download", "brew", "npm", "get claude"] {
            #expect(!text.contains(word), "\(word)")
        }
        #expect(dialog.detail == nil)
        #expect(dialog.secondary == nil)
    }

    @Test func uninstallAsksWithAButtonThatReturnDoesNotPress() {
        let dialog = AppDialogs.confirmUninstall(oldPlugin: false, homebrew: false)
        #expect(dialog.primary == .init("Uninstall", emphasis: .destructive))
        #expect(dialog.returnChoice == .secondary)
        #expect(dialog.detail == nil)
        #expect(AppDialogs.confirmUninstall(oldPlugin: false, homebrew: true).detail == "brew uninstall --cask unibrow")
    }

    @Test func whatUninstallCouldNotRemoveIsReadAsSentences() {
        let dialog = AppDialogs.uninstallProblems(["Could not write the file: Permission denied", "The folder stays."])
        #expect(dialog.message == "Could not write the file: Permission denied. The folder stays. "
            + "Unibrow stays installed; choose Uninstall again after fixing this.")
        #expect(dialog.detail == nil)
    }

    @Test func theConnectOfferNamesTheFileItChanges() {
        let dialog = AppDialogs.connectOffer(settingsFile: "~/.claude/settings.json")
        #expect(dialog.detail == "~/.claude/settings.json")
        #expect(dialog.primary?.title == "Connect")
        #expect(dialog.secondary == "Not Now")
    }

    @Test func otherCopiesAreNamedWithTheirVersion() {
        #expect(AppDialogs.otherCopies(.none, running: DialogGallery.running) == nil)
        let trash = AppDialogs.otherCopies(.offerToTrash([DialogGallery.other]), running: DialogGallery.running)
        #expect(trash?.detail == "/Users/sam/Applications/Unibrow.app (0.4.6)")
        #expect(trash?.primary?.title == "Move to Trash")
        let newer = AppDialogs.otherCopies(.useNewer(DialogGallery.newer), running: DialogGallery.running)
        #expect(newer?.primary == .init("Quit This Copy"))
        #expect(newer?.secondary == "Close")
    }

    /// WCAG 2: 4.5:1 or more for every text colour on what it is drawn on.
    @Test func textIsReadableOnItsBackground() {
        let pairs: [(String, DialogTheme.Tone, DialogTheme.Tone)] = [
            ("title on surface", DialogTheme.title, DialogTheme.surface),
            ("message on surface", DialogTheme.body, DialogTheme.surface),
            ("step name on surface", DialogTheme.quiet, DialogTheme.surface),
            ("detail in its well", DialogTheme.body, DialogTheme.well),
            ("suggested button", DialogTheme.onAmber, DialogTheme.amber),
            ("destructive button", DialogTheme.onRed, DialogTheme.red),
            ("second button", DialogTheme.title, DialogTheme.ghost),
            ("code in its well", DialogTheme.title, DialogTheme.well),
            ("footnote on surface", DialogTheme.quiet, DialogTheme.surface),
        ]
        for (name, text, background) in pairs {
            #expect(text.contrast(with: background) >= 4.5, "\(name): \(text.contrast(with: background))")
        }
        // Buttons stand out from the surface (3:1 for a control's shape).
        #expect(DialogTheme.amber.contrast(with: DialogTheme.surface) >= 3)
        #expect(DialogTheme.red.contrast(with: DialogTheme.surface) >= 3)
        // The face on its island, and a problem's red dot beside the title.
        #expect(DialogTheme.amber.contrast(with: DialogTheme.island) >= 3)
        #expect(DialogTheme.eyes.contrast(with: DialogTheme.island) >= 3)
    }
}
