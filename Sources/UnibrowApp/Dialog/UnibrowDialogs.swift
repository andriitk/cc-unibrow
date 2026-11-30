/// Shows ``UnibrowDialog`` values: the app's own dialogs and an extension's go through the same instance
/// (``shared``), so they look and behave alike.
///
/// Each dialog has an `id` the caller picks (e.g. `"update"`). Only one dialog per id is open: asking for an open one
/// again brings it to the front and answers ``UnibrowDialog/Choice/dismissed``; nothing is shown twice. Dialogs with
/// different ids may be open together.
///
/// ```swift
/// // From async code:
/// if await UnibrowDialogs.shared.present(dialog, id: "connect") == .primary { connect() }
/// // From a menu action:
/// UnibrowDialogs.shared.show(dialog, id: "uninstall") { choice in … }
/// // Work in progress: a dialog without buttons, changed as the work goes on.
/// UnibrowDialogs.shared.show(downloading, id: "update")
/// UnibrowDialogs.shared.update(checking, id: "update")
/// let choice = await UnibrowDialogs.shared.present(failed, id: "update", replacing: true)
/// ```
@MainActor
public final class UnibrowDialogs {
    /// The app's dialogs.
    public static let shared = UnibrowDialogs()

    private struct Open {
        let surface: any DialogSurface
        var dialog: UnibrowDialog
        var answer: (@MainActor (UnibrowDialog.Choice) -> Void)?
    }

    private var open: [String: Open] = [:]
    /// Dialogs that were just answered, until their `onChoice` returns: a dialog shown from there under the same id
    /// takes over the window (an offer turns into its progress in place).
    private var answered: [String: any DialogSurface] = [:]
    private let makeSurface: @MainActor (@escaping @MainActor (UnibrowDialog.Choice) -> Void) -> any DialogSurface

    public convenience init() {
        self.init { DialogWindow(onChoice: $0) }
    }

    /// `makeSurface`: where a dialog is drawn, given what to call when a button is chosen.
    init(makeSurface: @escaping @MainActor (@escaping @MainActor (UnibrowDialog.Choice) -> Void) -> any DialogSurface) {
        self.makeSurface = makeSurface
    }

    /// The ids of the dialogs on screen.
    public var openIDs: Set<String> { Set(open.keys) }

    /// Shows the dialog and waits for its answer. `replacing`: an open dialog with this id gets this content
    /// instead of only coming to the front (whoever waited for the earlier content is answered `.dismissed`).
    public func present(
        _ dialog: UnibrowDialog, id: String, replacing: Bool = false
    ) async -> UnibrowDialog.Choice {
        await withCheckedContinuation { continuation in
            show(dialog, id: id, replacing: replacing) { continuation.resume(returning: $0) }
        }
    }

    /// Shows the dialog and returns at once; `onChoice` is called exactly once, with how the dialog ended.
    public func show(
        _ dialog: UnibrowDialog, id: String, replacing: Bool = false,
        onChoice: (@MainActor (UnibrowDialog.Choice) -> Void)? = nil
    ) {
        if var entry = open[id] {
            guard replacing else {
                entry.surface.focus()
                onChoice?(.dismissed)
                return
            }
            let earlier = entry.answer
            entry.dialog = dialog
            entry.answer = onChoice
            open[id] = entry
            entry.surface.update(dialog)
            entry.surface.focus()
            earlier?(.dismissed)
            return
        }
        if let surface = answered.removeValue(forKey: id) {
            open[id] = Open(surface: surface, dialog: dialog, answer: onChoice)
            surface.update(dialog)
            return
        }
        let surface = makeSurface { [weak self] choice in self?.choose(choice, id: id) }
        open[id] = Open(surface: surface, dialog: dialog, answer: onChoice)
        surface.show(dialog)
    }

    /// Changes what an open dialog says (the next step of work in progress). Whoever waits for its answer keeps
    /// waiting. Nothing happens when no dialog with this id is open.
    public func update(_ dialog: UnibrowDialog, id: String) {
        guard var entry = open[id] else { return }
        entry.dialog = dialog
        open[id] = entry
        entry.surface.update(dialog)
    }

    /// Closes the dialog without a choice; whoever waits is answered `.dismissed`.
    public func dismiss(id: String) {
        finish(id, with: .dismissed)
    }

    /// A button, Return or Esc. Counts only when the dialog as it is now has that button.
    private func choose(_ choice: UnibrowDialog.Choice, id: String) {
        guard let dialog = open[id]?.dialog else { return }
        switch choice {
        case .primary: guard dialog.primary != nil else { return }
        case .secondary: guard dialog.secondary != nil else { return }
        case .dismissed: break
        }
        finish(id, with: choice)
    }

    private func finish(_ id: String, with choice: UnibrowDialog.Choice) {
        guard let entry = open.removeValue(forKey: id) else { return }
        answered[id] = entry.surface
        entry.answer?(choice)
        answered.removeValue(forKey: id)?.close()
    }
}
