import Testing
@testable import UnibrowApp

/// A dialog as data: which button Return and Esc mean, and what VoiceOver hears.
@Suite("Dialog model")
struct UnibrowDialogTests {
    @Test func returnTakesTheSuggestedButtonAndEscTheOtherOne() {
        let dialog = UnibrowDialog(title: "T", message: "M", primary: .init("Connect"), secondary: "Not Now")
        #expect(dialog.returnChoice == .primary)
        #expect(dialog.escapeChoice == .secondary)
    }

    /// A key pressed out of habit must not remove anything.
    @Test func returnNeverTakesAButtonThatRemoves() {
        let dialog = UnibrowDialog(
            title: "T", message: "M", primary: .init("Uninstall", emphasis: .destructive), secondary: "Cancel")
        #expect(dialog.returnChoice == .secondary)
        #expect(dialog.escapeChoice == .secondary)
    }

    @Test func aDialogWithOneButtonClosesWithEitherKey() {
        let dialog = UnibrowDialog(title: "T", message: "M", primary: .init("OK"))
        #expect(dialog.returnChoice == .primary)
        #expect(dialog.escapeChoice == .primary)
    }

    @Test func workInProgressCannotBeAnsweredFromTheKeyboard() {
        let dialog = UnibrowDialog(
            title: "T", message: "M", progress: .init(steps: ["A", "B"], current: 0), primary: nil)
        #expect(dialog.returnChoice == nil)
        #expect(dialog.escapeChoice == nil)
    }

    /// A dialog whose only way out is the second button: both keys take it.
    @Test func aDialogWithOnlyASecondButtonClosesWithEitherKey() {
        let dialog = UnibrowDialog(title: "T", message: "M", code: "493 027", primary: nil, secondary: "Cancel")
        #expect(dialog.returnChoice == .secondary)
        #expect(dialog.escapeChoice == .secondary)
    }

    @Test func aCodeIsReadCharacterByCharacterWithAPauseBetweenGroups() {
        var dialog = UnibrowDialog(title: "T", message: "M", code: "493 027", primary: .init("OK"))
        #expect(dialog.spokenCode == "4 9 3, 0 2 7")
        dialog.code = "493027"
        #expect(dialog.spokenCode == "4 9 3 0 2 7")
        dialog.code = "AB12-CD34"
        #expect(dialog.spokenCode == "A B 1 2, C D 3 4")
        dialog.code = nil
        #expect(dialog.spokenCode == nil)
    }

    @Test func voiceOverHearsTheCodeAndTheFootnoteToo() {
        let dialog = UnibrowDialog(
            title: "Title", message: "Message", detail: "detail", code: "12 34", footnote: "Small print",
            primary: .init("OK"))
        #expect(dialog.spokenSummary == "Title. Message. detail. 1 2, 3 4. Small print")
    }

    @Test func theCurrentStepStaysInsideTheSteps() {
        #expect(UnibrowDialog.Progress(steps: ["A", "B"], current: 7).current == 1)
        #expect(UnibrowDialog.Progress(steps: ["A", "B"], current: -1).current == 0)
        #expect(UnibrowDialog.Progress(steps: [], current: 3).current == 0)
    }

    @Test func voiceOverHearsTheTitleTheMessageTheDetailAndTheStep() {
        let dialog = UnibrowDialog(
            title: "Updating", message: "Downloading.", detail: "file",
            progress: .init(steps: ["Download", "Check"], current: 1), primary: nil)
        #expect(dialog.spokenSummary == "Updating. Downloading.. file. Step 2 of 2: Check")
    }
}
