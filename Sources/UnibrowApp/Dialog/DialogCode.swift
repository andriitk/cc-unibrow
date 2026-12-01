import SwiftUI

/// A short code to read or compare: large, centred, every digit the same width, spaced out. It can be selected and
/// copied; VoiceOver reads `spoken` (the characters one by one) instead of a number.
struct DialogCode: View {
    let code: String
    let spoken: String

    var body: some View {
        Text(code)
            .font(.system(size: 34, weight: .semibold))
            .monospacedDigit()
            .tracking(3)
            .foregroundStyle(DialogTheme.title.color)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .padding(.horizontal, 12)
            .background(DialogTheme.well.color, in: .rect(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(DialogTheme.line) }
            .accessibilityLabel(spoken)
    }
}
