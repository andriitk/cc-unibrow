import SwiftUI

/// Unibrow's face for a dialog: the shapes of the menu bar glyph (``UnibrowFace``), in the app icon's colours: an
/// amber brow and cream eyes on the black island. The frame stands for the glyph's notch outline, so the face sits
/// in the island as it sits in the glyph.
struct DialogFace: View {
    let eyes: UnibrowFace.Eyes

    /// Width to height of the frame the face is made for; in any other frame it is centred at the largest size
    /// that fits.
    static let aspect = UnibrowFace.Fit.notchOutline.width / UnibrowFace.Fit.notchOutline.height

    var body: some View {
        Canvas { context, size in
            let fit = UnibrowFace.Fit.inNotch
            let outline = UnibrowFace.Fit.notchOutline
            let scale = min(size.width / outline.width, size.height / outline.height)
            // The shapes have y up and start at the outline's corner; the canvas has y down.
            var toCanvas = CGAffineTransform(
                a: scale, b: 0, c: 0, d: -scale,
                tx: (size.width - outline.width * scale) / 2 - outline.minX * scale,
                ty: (size.height + outline.height * scale) / 2 + outline.minY * scale)
            func path(_ shape: CGPath) -> Path { Path(shape.copy(using: &toCanvas) ?? shape) }
            context.fill(path(UnibrowFace.brow(fit)), with: .color(DialogTheme.amber.color))
            context.fill(path(UnibrowFace.openEyes(eyes, fit)), with: .color(DialogTheme.eyes.color))
            context.stroke(
                path(UnibrowFace.lids(eyes, fit)), with: .color(DialogTheme.eyes.color),
                style: StrokeStyle(lineWidth: UnibrowFace.lidWidth(fit) * scale, lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}
