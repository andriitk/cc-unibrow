import SwiftUI

/// The black island at the dialog's top edge with the face in it: the notch, in small.
struct DialogIsland: View {
    let mark: UnibrowDialog.Mark

    var body: some View {
        DialogFace(mark: mark)
            .frame(width: 60, height: 38)
            .padding(.horizontal, 30)
            .padding(.top, 10)
            .padding(.bottom, 11)
            .background(DialogTheme.island.color, in: DialogIslandShape())
            .shadow(color: DialogTheme.amber.color.opacity(0.22), radius: 18, y: 6)
    }
}
