@testable import UnibrowApp

/// A dialog surface that draws nothing and records what it was told.
@MainActor
final class RecordingSurface: DialogSurface {
    let choose: @MainActor (UnibrowDialog.Choice) -> Void
    private(set) var shown: [UnibrowDialog] = []
    private(set) var focusCount = 0
    private(set) var closeCount = 0

    init(choose: @escaping @MainActor (UnibrowDialog.Choice) -> Void) {
        self.choose = choose
    }

    var current: UnibrowDialog? { shown.last }

    func show(_ dialog: UnibrowDialog) { shown.append(dialog) }
    func update(_ dialog: UnibrowDialog) { shown.append(dialog) }
    func focus() { focusCount += 1 }
    func close() { closeCount += 1 }
}
