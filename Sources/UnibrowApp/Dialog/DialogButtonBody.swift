import SwiftUI

/// A view (not the style itself) so it can own hover state.
struct DialogButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: DialogButtonStyle.Kind
    let fillsWidth: Bool

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .font(.body.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(foreground.color)
            .padding(.horizontal, 18)
            .frame(minWidth: 92, maxWidth: fillsWidth ? .infinity : nil, minHeight: DialogTheme.buttonHeight)
            .background(background.color, in: .capsule)
            .overlay {
                if kind == .secondary { Capsule().strokeBorder(DialogTheme.line) }
            }
            .contentShape(.capsule)
            .contentShape(.focusEffect, .capsule)
            .brightness(isHovered ? 0.07 : 0)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .onHover { isHovered = $0 }
    }

    private var foreground: DialogTheme.Tone {
        switch kind {
        case .suggested: DialogTheme.onAmber
        case .destructive: DialogTheme.onRed
        case .secondary: DialogTheme.title
        }
    }

    private var background: DialogTheme.Tone {
        switch kind {
        case .suggested: DialogTheme.amber
        case .destructive: DialogTheme.red
        case .secondary: DialogTheme.ghost
        }
    }
}
