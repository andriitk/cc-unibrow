import SwiftUI

/// One dialog, drawn: the island with the face hanging from the top edge (as the notch hangs from the screen), the
/// title, the message, an optional detail line, code, footnote or progress, and the buttons. A fixed width; the height follows the
/// text, so larger text makes the dialog taller instead of clipping.
struct DialogView: View {
    let dialog: UnibrowDialog
    let choose: (UnibrowDialog.Choice) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DialogIsland(mark: dialog.mark)
                .frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 8) {
                DialogTitle(text: dialog.title, isProblem: dialog.mark == .problem)
                Text(dialog.message)
                    .font(.body)
                    .lineSpacing(3)
                    .foregroundStyle(DialogTheme.body.color)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 22)
            if let detail = dialog.detail {
                DialogDetail(text: detail)
                    .padding(.top, 16)
            }
            if let code = dialog.code {
                DialogCode(code: code, spoken: dialog.spokenCode ?? code)
                    .padding(.top, 16)
            }
            if let footnote = dialog.footnote {
                DialogFootnote(text: footnote, isCentred: dialog.code != nil)
                    .padding(.top, 10)
            }
            if let progress = dialog.progress {
                DialogProgressBar(progress: progress)
                    .padding(.top, 20)
            }
            if dialog.primary != nil || dialog.secondary != nil {
                DialogButtonRow(primary: dialog.primary, secondary: dialog.secondary, choose: choose)
                    .padding(.top, 24)
            }
        }
        .padding([.horizontal, .bottom], DialogTheme.padding)
        .frame(width: DialogTheme.width)
        .background(DialogTheme.surface.color)
        // The island's glow stays inside the dialog.
        .clipShape(.rect(cornerRadius: DialogTheme.corner))
        .overlay { RoundedRectangle(cornerRadius: DialogTheme.corner).strokeBorder(DialogTheme.line) }
        .environment(\.colorScheme, .dark)
    }
}
