import SwiftUI

/// The dialogs' capsule buttons: the notch's pills at a size for a window. Amber suggests, red removes, the
/// outlined one cancels or postpones.
struct DialogButtonStyle: ButtonStyle {
    enum Kind {
        case suggested, destructive, secondary
    }

    let kind: Kind
    /// As wide as the row: for buttons stacked one above the other.
    var fillsWidth = false

    func makeBody(configuration: Configuration) -> some View {
        DialogButtonBody(configuration: configuration, kind: kind, fillsWidth: fillsWidth)
    }
}

extension ButtonStyle where Self == DialogButtonStyle {
    static func dialog(_ kind: DialogButtonStyle.Kind, fillsWidth: Bool = false) -> DialogButtonStyle {
        DialogButtonStyle(kind: kind, fillsWidth: fillsWidth)
    }
}
