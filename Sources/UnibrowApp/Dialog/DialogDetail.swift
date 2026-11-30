import SwiftUI

/// The line set apart under the message: a file, a path or a command. It can be selected and copied.
struct DialogDetail: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(.callout, design: .monospaced))
            .foregroundStyle(DialogTheme.body.color)
            .lineSpacing(3)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(DialogTheme.well.color, in: .rect(cornerRadius: 10))
    }
}
