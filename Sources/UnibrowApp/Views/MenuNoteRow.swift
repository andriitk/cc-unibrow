import SwiftUI

/// A menu line that is not a command: a dimmed title with a small amber label after it
/// ("Connect iPhone" · "Coming Soon"), and a symbol before the title when one is given. The label is what the
/// eye should catch, so it keeps its colour although the line cannot be chosen.
struct MenuNoteRow: View {
    let title: String
    var symbol: String? = nil
    let badge: String

    /// Starts in the menu's title column, like the sound row and the activity grid (measured on macOS 27: 31 pt).
    private static let leading: CGFloat = {
        if #available(macOS 27, *) { return 31 }
        return 14
    }()

    /// Where the symbol sits. macOS 27 has a column before the titles (ticks and item images): the symbol goes
    /// there and the title stays in line with the others. Before that there is no such column, so the symbol comes
    /// first in the title's own place.
    private static let symbolInGutter: Bool = {
        if #available(macOS 27, *) { return true }
        return false
    }()

    /// The middle of the column before the titles on macOS 27.
    private static let gutterCenter: CGFloat = 18

    @Environment(\.colorScheme) private var colorScheme

    /// The amber of the icon's brow, as in the dialogs (``DialogTheme``); on a light menu a darker amber for the
    /// letters, which the bright one cannot carry there.
    private static let amber = DialogTheme.amber.color
    private var ink: Color { colorScheme == .dark ? Self.amber : Color(red: 0.62, green: 0.33, blue: 0.0) }

    private func symbolImage(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: NSFont.menuFont(ofSize: 0).pointSize, weight: .regular))
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }

    var body: some View {
        HStack(spacing: 8) {
            if let symbol, !Self.symbolInGutter {
                symbolImage(symbol).padding(.trailing, -2)
            }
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
        .overlay(alignment: .leading) {
            if let symbol, Self.symbolInGutter {
                symbolImage(symbol)
                    .frame(width: 20)
                    .padding(.leading, Self.gutterCenter - 10)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(badge)")
    }
}
