import SwiftUI

/// The dialog's title. A problem gets a small red dot before it: the only red in a dialog that removes nothing.
struct DialogTitle: View {
    let text: String
    let isProblem: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if isProblem {
                Circle()
                    .fill(DialogTheme.red.color)
                    .frame(width: 8, height: 8)
                    // Lifted from the baseline to the middle of the capitals.
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2.5 }
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(.title2.weight(.semibold))
                .foregroundStyle(DialogTheme.title.color)
                .accessibilityAddTraits(.isHeader)
        }
    }
}
