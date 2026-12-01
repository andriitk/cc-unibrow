/// Where a dialog is drawn. The app's is a window (``DialogWindow``); tests pass one that only records.
@MainActor
protocol DialogSurface: AnyObject {
    /// Puts the dialog on screen, in front.
    func show(_ dialog: UnibrowDialog)
    /// Replaces what is shown.
    func update(_ dialog: UnibrowDialog)
    /// Brings the dialog to the front again.
    func focus()
    /// Takes the dialog off screen and lets go of everything it holds.
    func close()
}
