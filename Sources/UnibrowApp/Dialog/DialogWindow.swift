import AppKit
import SwiftUI

/// One dialog on screen: a borderless panel with the SwiftUI dialog in it. Comes to the front although the app is a
/// menu-bar app, floats above other windows, and can be dragged by its background.
@MainActor
final class DialogWindow: DialogSurface {
    private let onChoice: (UnibrowDialog.Choice) -> Void
    private var dialog: UnibrowDialog?
    private(set) var panel: DialogPanel?
    private var hosting: NSHostingView<DialogView>?

    /// `onChoice`: a button was clicked, or Return or Esc chose one.
    init(onChoice: @escaping (UnibrowDialog.Choice) -> Void) {
        self.onChoice = onChoice
    }

    func show(_ dialog: UnibrowDialog) {
        build(dialog)
        focus()
    }

    /// Builds the window without showing it (``show(_:)`` then brings it to the front).
    func build(_ dialog: UnibrowDialog) {
        guard panel == nil else { return update(dialog) }
        self.dialog = dialog
        let hosting = NSHostingView(rootView: view(for: dialog))
        // The view says how large it wants to be; the window is sized by hand (`fit`), so it keeps its top edge
        // when the text changes.
        hosting.sizingOptions = [.intrinsicContentSize]
        let panel = DialogPanel(
            contentRect: NSRect(origin: .zero, size: hosting.fittingSize),
            styleMask: [.borderless], backing: .buffered, defer: true)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.animationBehavior = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .none : .alertPanel
        panel.contentView = hosting
        panel.title = dialog.title
        panel.setAccessibilitySubrole(.dialog)
        panel.onReturn = { [weak self] in self?.pressReturn() }
        panel.onEscape = { [weak self] in self?.pressEscape() }
        self.panel = panel
        self.hosting = hosting
        place(panel)
    }

    func update(_ dialog: UnibrowDialog) {
        guard let panel, let hosting, dialog != self.dialog else { return }
        self.dialog = dialog
        hosting.rootView = view(for: dialog)
        panel.title = dialog.title
        fit(panel, to: hosting.fittingSize)
        NSAccessibility.post(
            element: panel, notification: .announcementRequested,
            userInfo: [.announcement: dialog.spokenSummary, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    func focus() {
        guard let panel else { return }
        // A menu-bar app is not the active app: without this the dialog would open behind other windows.
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        guard let panel else { return }
        panel.onReturn = nil
        panel.onEscape = nil
        panel.orderOut(nil)
        panel.contentView = nil
        self.panel = nil
        hosting = nil
        dialog = nil
    }

    private func view(for dialog: UnibrowDialog) -> DialogView {
        DialogView(dialog: dialog) { [weak self] in self?.onChoice($0) }
    }

    private func pressReturn() {
        if let choice = dialog?.returnChoice { onChoice(choice) }
    }

    private func pressEscape() {
        if let choice = dialog?.escapeChoice { onChoice(choice) }
    }

    /// Centred, a little above the middle of the screen that has the menu bar: where alerts open.
    private func place(_ panel: NSPanel) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let area = screen.visibleFrame
        let size = panel.frame.size
        panel.setFrameOrigin(
            NSPoint(x: area.midX - size.width / 2, y: area.minY + (area.height - size.height) * 0.62))
    }

    /// Resizes around the top edge's middle, so a dialog whose text changed does not jump.
    private func fit(_ panel: NSPanel, to size: NSSize) {
        let old = panel.frame
        guard old.size != size else { return }
        let frame = NSRect(x: old.midX - size.width / 2, y: old.maxY - size.height, width: size.width, height: size.height)
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.setFrame(frame, display: true, animate: panel.isVisible && !reduceMotion)
    }
}
