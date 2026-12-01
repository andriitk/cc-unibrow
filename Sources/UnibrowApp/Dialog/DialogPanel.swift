import AppKit

/// The dialog's window: no title bar, so the dialog draws its own shape, yet it takes the keyboard like any window.
/// Return and Esc are handled here because which button each means depends on the dialog
/// (``UnibrowDialog/returnChoice``, ``UnibrowDialog/escapeChoice``).
final class DialogPanel: NSPanel {
    var onReturn: (() -> Void)?
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76: onReturn?() // Return, Enter
        case 53: onEscape?()
        default: super.keyDown(with: event)
        }
    }

    /// Esc and Command-period, when the system routes them here instead of `keyDown`.
    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}
