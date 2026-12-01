import SwiftUI

/// One line of small text: centred under a code, else at the text's leading edge.
struct DialogFootnote: View {
    let text: String
    let isCentred: Bool

    var body: some View {
        Text(text)
            .font(.callout)
            .monospacedDigit()
            .foregroundStyle(DialogTheme.quiet.color)
            .multilineTextAlignment(isCentred ? .center : .leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: isCentred ? .center : .leading)
    }
}
