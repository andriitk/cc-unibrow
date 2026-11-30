/// What a dialog says and offers, as plain data: the app's dialogs and an extension's are written as values of this
/// type and shown with ``UnibrowDialogs``. Nothing here draws or opens a window, so every dialog can be compared and
/// tested.
public struct UnibrowDialog: Equatable, Sendable {
    /// The face at the top of the dialog: the app's own, in the mood that fits what is said.
    public enum Mark: Equatable, Sendable {
        /// Eyes open: a question or an offer.
        case asking
        /// A wink: it went well.
        case pleased
        /// Eyes closed: busy, nothing to answer yet.
        case working
        /// A worried brow: something did not work or needs care.
        case worried
    }

    /// How the first button is drawn.
    public enum Emphasis: Equatable, Sendable {
        /// The amber button: the action the dialog suggests.
        case suggested
        /// The red button: it removes something.
        case destructive
    }

    /// The first button.
    public struct Action: Equatable, Sendable {
        public var title: String
        public var emphasis: Emphasis

        public init(_ title: String, emphasis: Emphasis = .suggested) {
            self.title = title
            self.emphasis = emphasis
        }
    }

    /// Work in progress, shown as a bar with the steps' names under it.
    public struct Progress: Equatable, Sendable {
        /// Every step, in order (e.g. Download, Check, Restart).
        public var steps: [String]
        /// The index of the step that runs now.
        public var current: Int

        public init(steps: [String], current: Int) {
            self.steps = steps
            self.current = min(max(current, 0), max(steps.count - 1, 0))
        }
    }

    /// How a dialog ended.
    public enum Choice: Equatable, Sendable {
        /// The first button.
        case primary
        /// The second button.
        case secondary
        /// No button: the dialog was closed by the app, replaced, or was already open when asked for again.
        case dismissed
    }

    public var mark: Mark
    public var title: String
    /// One or two sentences.
    public var message: String
    /// A line set apart under the message: the file that changes, a path, a command to copy.
    public var detail: String?
    public var progress: Progress?
    /// `nil` only while there is nothing to answer (work in progress).
    public var primary: Action?
    /// The second button's title: the one that cancels or postpones.
    public var secondary: String?

    public init(
        mark: Mark = .asking, title: String, message: String, detail: String? = nil, progress: Progress? = nil,
        primary: Action?, secondary: String? = nil
    ) {
        self.mark = mark
        self.title = title
        self.message = message
        self.detail = detail
        self.progress = progress
        self.primary = primary
        self.secondary = secondary
    }

    /// What Return does: the first button, unless it removes something. Then Return takes the second button, so a
    /// key pressed out of habit never deletes. `nil` when the dialog has no buttons.
    public var returnChoice: Choice? {
        guard let primary else { return secondary == nil ? nil : .secondary }
        if primary.emphasis == .destructive, secondary != nil { return .secondary }
        return .primary
    }

    /// What Esc does: the second button; a dialog with one button closes with it. `nil` when the dialog has no
    /// buttons: work in progress cannot be dismissed from the keyboard.
    public var escapeChoice: Choice? {
        if secondary != nil { return .secondary }
        return primary == nil ? nil : .primary
    }

    /// What VoiceOver reads when the dialog opens.
    public var spokenSummary: String {
        var parts = [title, message]
        if let detail { parts.append(detail) }
        if let progress, progress.steps.indices.contains(progress.current) {
            parts.append("Step \(progress.current + 1) of \(progress.steps.count): \(progress.steps[progress.current])")
        }
        return parts.joined(separator: ". ")
    }
}
