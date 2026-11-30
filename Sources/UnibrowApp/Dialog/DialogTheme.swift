import SwiftUI

/// The dialogs' colours and measures, in one place. The palette is the notch's and the site's: a near-black warm
/// surface, cream text, the amber of the icon's brow. Text colours are checked against the surface in
/// `DialogContrastTests` (4.5:1 or more).
enum DialogTheme {
    /// One colour as numbers, so tests can measure contrast, and as a `Color` for drawing.
    struct Tone: Equatable {
        let red: Double
        let green: Double
        let blue: Double

        init(_ hex: UInt32) {
            red = Double((hex >> 16) & 0xFF) / 255
            green = Double((hex >> 8) & 0xFF) / 255
            blue = Double(hex & 0xFF) / 255
        }

        var color: Color { Color(red: red, green: green, blue: blue) }

        /// Relative luminance (WCAG 2).
        var luminance: Double {
            func linear(_ channel: Double) -> Double {
                channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        }

        /// Contrast ratio against `other` (WCAG 2), 1 to 21.
        func contrast(with other: Tone) -> Double {
            let (light, dark) = (max(luminance, other.luminance), min(luminance, other.luminance))
            return (light + 0.05) / (dark + 0.05)
        }
    }

    static let surface = Tone(0x15110D)
    /// The detail line's well and the progress track sit a step below the surface.
    static let well = Tone(0x0B0907)
    static let island = Tone(0x000000)
    static let title = Tone(0xF7F2EA)
    static let body = Tone(0xB9B0A5)
    static let quiet = Tone(0x928A80)
    static let amber = Tone(0xF89A22)
    static let onAmber = Tone(0x1C0E00)
    static let red = Tone(0xF87171)
    static let onRed = Tone(0x2A0707)
    /// The second button: cream at low strength over the surface, flattened here to measure its label against.
    static let ghost = Tone(0x2A251F)
    static let eyes = Tone(0xF4F1EC)

    /// Cream hairline around the surface and the ghost button.
    static let line = Color(red: 1, green: 0.925, blue: 0.84).opacity(0.12)

    static let width: Double = 440
    static let padding: Double = 28
    static let corner: Double = 24
    static let buttonHeight: Double = 36
}
