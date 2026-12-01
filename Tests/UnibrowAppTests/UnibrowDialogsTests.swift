import AppKit
import Testing
@testable import UnibrowApp

/// Showing dialogs: one per id, an answer exactly once, nothing kept after closing.
@MainActor
@Suite("Dialog presenter")
struct UnibrowDialogsTests {
    private let ask = UnibrowDialog(title: "Ask", message: "M", primary: .init("Yes"), secondary: "No")
    private let busy = UnibrowDialog(
        title: "Busy", message: "M", progress: .init(steps: ["A", "B"], current: 0), primary: nil)

    /// A presenter whose surfaces are recorded instead of drawn.
    @MainActor private final class Stage {
        var surfaces: [RecordingSurface] = []
        lazy var dialogs = UnibrowDialogs { [unowned self] choose in
            let surface = RecordingSurface(choose: choose)
            self.surfaces.append(surface)
            return surface
        }
    }

    @Test func aClickAnswersOnceAndClosesTheDialog() {
        let stage = Stage()
        var answers: [UnibrowDialog.Choice] = []
        stage.dialogs.show(ask, id: "a") { answers.append($0) }
        #expect(stage.dialogs.openIDs == ["a"])
        stage.surfaces[0].choose(.primary)
        stage.surfaces[0].choose(.secondary) // a second click on a closing dialog
        #expect(answers == [.primary])
        #expect(stage.surfaces[0].closeCount == 1)
        #expect(stage.dialogs.openIDs.isEmpty)
    }

    @Test func awaitingADialogReturnsItsChoice() async {
        let stage = Stage()
        async let choice = stage.dialogs.present(ask, id: "a")
        while stage.surfaces.isEmpty { await Task.yield() }
        stage.surfaces[0].choose(.secondary)
        #expect(await choice == .secondary)
    }

    @Test func askingForAnOpenDialogAgainFocusesItAndShowsNothingNew() {
        let stage = Stage()
        var first: [UnibrowDialog.Choice] = []
        var second: [UnibrowDialog.Choice] = []
        stage.dialogs.show(ask, id: "a") { first.append($0) }
        stage.dialogs.show(ask, id: "a") { second.append($0) }
        #expect(stage.surfaces.count == 1)
        #expect(stage.surfaces[0].focusCount == 1)
        #expect(second == [.dismissed])
        stage.surfaces[0].choose(.primary)
        #expect(first == [.primary])
        #expect(second == [.dismissed])
    }

    @Test func dialogsWithDifferentIDsAreOpenTogether() {
        let stage = Stage()
        stage.dialogs.show(ask, id: "a")
        stage.dialogs.show(busy, id: "b")
        #expect(stage.surfaces.count == 2)
        #expect(stage.dialogs.openIDs == ["a", "b"])
    }

    @Test func replacingAnswersTheEarlierWaiterAndKeepsTheWindow() {
        let stage = Stage()
        var first: [UnibrowDialog.Choice] = []
        var second: [UnibrowDialog.Choice] = []
        stage.dialogs.show(busy, id: "a") { first.append($0) }
        stage.dialogs.show(ask, id: "a", replacing: true) { second.append($0) }
        #expect(stage.surfaces.count == 1)
        #expect(stage.surfaces[0].current == ask)
        #expect(first == [.dismissed])
        stage.surfaces[0].choose(.secondary)
        #expect(second == [.secondary])
    }

    @Test func updatingChangesTheTextAndKeepsTheWaiter() {
        let stage = Stage()
        var answers: [UnibrowDialog.Choice] = []
        stage.dialogs.show(busy, id: "a") { answers.append($0) }
        stage.dialogs.update(ask, id: "a")
        stage.dialogs.update(ask, id: "unknown") // not open: nothing happens
        #expect(stage.surfaces.count == 1)
        #expect(stage.surfaces[0].current == ask)
        #expect(stage.surfaces[0].focusCount == 0)
        stage.surfaces[0].choose(.primary)
        #expect(answers == [.primary])
    }

    /// Return or a stale click while only progress is shown: there is no such button.
    @Test func aButtonTheDialogDoesNotHaveIsNotAnAnswer() {
        let stage = Stage()
        var answers: [UnibrowDialog.Choice] = []
        stage.dialogs.show(busy, id: "a") { answers.append($0) }
        stage.surfaces[0].choose(.primary)
        stage.surfaces[0].choose(.secondary)
        #expect(answers.isEmpty)
        #expect(stage.dialogs.openIDs == ["a"])
    }

    @Test func dismissingClosesAndAnswersDismissed() {
        let stage = Stage()
        var answers: [UnibrowDialog.Choice] = []
        stage.dialogs.show(ask, id: "a") { answers.append($0) }
        stage.dialogs.dismiss(id: "a")
        stage.dialogs.dismiss(id: "a")
        #expect(answers == [.dismissed])
        #expect(stage.surfaces[0].closeCount == 1)
    }

    /// An offer that turns into its progress: the dialog shown from the answer takes over the same window.
    @Test func aDialogShownFromTheAnswerReusesTheWindow() {
        let stage = Stage()
        let dialogs = stage.dialogs
        dialogs.show(ask, id: "a") { [busy] choice in
            if choice == .primary { dialogs.show(busy, id: "a") }
        }
        stage.surfaces[0].choose(.primary)
        #expect(stage.surfaces.count == 1)
        #expect(stage.surfaces[0].closeCount == 0)
        #expect(stage.surfaces[0].current == busy)
        #expect(dialogs.openIDs == ["a"])
        dialogs.dismiss(id: "a")
        #expect(stage.surfaces[0].closeCount == 1)
    }

    /// The real window, built but never put on screen: after closing, nothing holds the panel or the window object.
    @Test func aClosedWindowIsReleased() {
        weak var panel: DialogPanel?
        weak var window: DialogWindow?
        var chosen: [UnibrowDialog.Choice] = []
        autoreleasepool {
            let surface = DialogWindow { chosen.append($0) }
            surface.build(ask)
            panel = surface.panel
            window = surface
            #expect(panel != nil)
            #expect(panel?.title == "Ask")
            #expect(panel?.canBecomeKey == true)
            // Return and Esc reach the dialog's own rule for them.
            panel?.onReturn?()
            panel?.onEscape?()
            surface.close()
        }
        #expect(chosen == [.primary, .secondary])
        #expect(panel == nil)
        #expect(window == nil)
    }

    @Test func theWindowFollowsItsTextAndKeepsItsWidth() {
        let surface = DialogWindow { _ in }
        surface.build(ask)
        let before = surface.panel?.frame ?? .zero
        var longer = ask
        longer.message = String(repeating: "A longer message that wraps. ", count: 10)
        surface.update(longer)
        let after = surface.panel?.frame ?? .zero
        #expect(abs(before.width - DialogTheme.width) < 0.5)
        #expect(abs(after.width - DialogTheme.width) < 0.5)
        #expect(after.height > before.height + 20)
        #expect(abs(after.maxY - before.maxY) < 0.5, "the top edge stays where it was")
        surface.close()
    }
}
