import SwiftUI

/// The dialog's buttons: side by side at the trailing edge, the first button last (where the hand expects it);
/// stacked at full width when the titles do not fit one line.
struct DialogButtonRow: View {
    let primary: UnibrowDialog.Action?
    let secondary: String?
    let choose: (UnibrowDialog.Choice) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                buttons(fillWidth: false, primaryFirst: false)
            }
            VStack(spacing: 10) {
                buttons(fillWidth: true, primaryFirst: true)
            }
        }
    }

    @ViewBuilder
    private func buttons(fillWidth: Bool, primaryFirst: Bool) -> some View {
        if primaryFirst { primaryButton(fillWidth) }
        if let secondary {
            Button(secondary, action: chooseSecondary)
                .buttonStyle(.dialog(.secondary, fillsWidth: fillWidth))
        }
        if !primaryFirst { primaryButton(fillWidth) }
    }

    @ViewBuilder
    private func primaryButton(_ fillWidth: Bool) -> some View {
        if let primary {
            Button(primary.title, action: choosePrimary)
                .buttonStyle(
                    .dialog(primary.emphasis == .destructive ? .destructive : .suggested, fillsWidth: fillWidth))
        }
    }

    private func choosePrimary() { choose(.primary) }
    private func chooseSecondary() { choose(.secondary) }
}
