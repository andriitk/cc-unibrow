import SwiftUI

/// The app icon's face, drawn in code: the amber unibrow over two eyes, inside the black island. The mood follows
/// what the dialog says (``UnibrowDialog/Mark``).
struct DialogFace: View {
    let mark: UnibrowDialog.Mark

    var body: some View {
        Canvas { context, size in
            // The face is drawn on a 22 x 14 grid, like the menu bar glyph.
            let unit = min(size.width / 22, size.height / 14)
            let origin = CGPoint(x: (size.width - 22 * unit) / 2, y: (size.height - 14 * unit) / 2)
            func point(_ x: Double, _ y: Double) -> CGPoint {
                CGPoint(x: origin.x + x * unit, y: origin.y + y * unit)
            }
            context.fill(Self.brow(mark, point: point), with: .color(DialogTheme.amber.color))
            for (index, x) in [7.0, 15.0].enumerated() {
                if Self.isClosed(mark, eye: index) {
                    var lid = Path()
                    lid.move(to: point(x - 2.1, 9.6))
                    lid.addQuadCurve(to: point(x + 2.1, 9.6), control: point(x, 11.6))
                    context.stroke(
                        lid, with: .color(DialogTheme.eyes.color),
                        style: StrokeStyle(lineWidth: 1.3 * unit, lineCap: .round))
                } else {
                    let radius = 1.8
                    let eye = Path(ellipseIn: CGRect(
                        origin: point(x - radius, 10 - radius),
                        size: CGSize(width: radius * 2 * unit, height: radius * 2 * unit)))
                    context.fill(eye, with: .color(DialogTheme.eyes.color))
                }
            }
        }
        .accessibilityHidden(true)
    }

    private static func isClosed(_ mark: UnibrowDialog.Mark, eye: Int) -> Bool {
        switch mark {
        case .asking, .worried: false
        case .pleased: eye == 0
        case .working: true
        }
    }

    /// Two arches that meet in a dip. Worried, the middle rises and the ends drop.
    private static func brow(_ mark: UnibrowDialog.Mark, point: (Double, Double) -> CGPoint) -> Path {
        let worried = mark == .worried
        let ends = worried ? 7.2 : 6.2
        let peak = worried ? 2.7 : 1.6
        let middle = worried ? 1.5 : 2.6
        let thickness = 2.1
        var path = Path()
        path.move(to: point(1.2, ends))
        path.addCurve(to: point(7, peak), control1: point(2.8, ends - 2.6), control2: point(4.8, peak))
        path.addCurve(to: point(11, middle), control1: point(9, peak), control2: point(10, middle))
        path.addCurve(to: point(15, peak), control1: point(12, middle), control2: point(13, peak))
        path.addCurve(to: point(20.8, ends), control1: point(17.2, peak), control2: point(19.2, ends - 2.6))
        path.addCurve(
            to: point(15, peak + thickness), control1: point(19, ends - 1.2), control2: point(17, peak + thickness))
        path.addCurve(
            to: point(11, middle + thickness * 0.9), control1: point(13.2, peak + thickness),
            control2: point(12, middle + thickness * 0.9))
        path.addCurve(
            to: point(7, peak + thickness), control1: point(10, middle + thickness * 0.9),
            control2: point(8.8, peak + thickness))
        path.addCurve(to: point(1.2, ends), control1: point(5, peak + thickness), control2: point(3, ends - 1.2))
        path.closeSubpath()
        return path
    }
}
