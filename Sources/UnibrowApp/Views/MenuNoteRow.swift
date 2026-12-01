import SwiftUI

/// A menu line that is not a command: a dimmed title with a small amber label after it
/// ("Connect iPhone" · "Coming Soon"). The label is what the eye should catch, so it keeps its colour
/// although the line cannot be chosen.
struct MenuNoteRow: View {
    let title: String
    let badge: String

    /// Starts in the menu's title column, like the sound row and the activity grid (measured on macOS 27: 31 pt).
    private static let leading: CGFloat = {
        if #available(macOS 27, *) { return 31 }
        return 14
    }()

    @Environment(\.colorScheme) private var colorScheme

    /// The amber of the icon's brow, as in the dialogs (``DialogTheme``); on a light menu a darker amber for the
    /// letters, which the bright one cannot carry there.
    private static let amber = DialogTheme.amber.color
    private var ink: Color { colorScheme == .dark ? Self.amber : Color(red: 0.62, green: 0.33, blue: 0.0) }

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: NSFont.menuFont(ofSize: 0).pointSize))
                .foregroundStyle(.tertiary)
            Text(badge)
                .font(.system(size: 10.5, weight: .semibold))
                .textCase(.uppercase)
                .tracking(0.4)
                .foregroundStyle(ink)
                .padding(.horizontal, 7)
                .frame(height: 17)
                .background(Capsule().fill(Self.amber.opacity(0.16)))
                .overlay(Capsule().strokeBorder(Self.amber.opacity(0.45), lineWidth: 0.5))
        }
        .lineLimit(1)
        .fixedSize()
        .padding(.leading, Self.leading)
        .padding(.trailing, 14)
        .frame(height: 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(badge)")
    }
}
