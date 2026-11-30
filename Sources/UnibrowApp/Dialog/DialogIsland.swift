import SwiftUI

/// The black island at the dialog's top edge with the face in it: the notch, in small.
struct DialogIsland: View {
    let mark: UnibrowDialog.Mark

    var body: some View {
        DialogFace(eyes: mark.eyes)
            .frame(width: 94, height: 94 / DialogFace.aspect)
            .padding(.horizontal, 10)
            .background(DialogTheme.island.color, in: DialogIslandShape())
            .shadow(color: DialogTheme.amber.color.opacity(0.22), radius: 18, y: 6)
    }
}
