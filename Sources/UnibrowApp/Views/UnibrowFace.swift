import AppKit

/// Unibrow's face, as shapes: the brow (two arches that meet in a dip) over two eyes. The one place its geometry is
/// written down: the menu bar glyph (``MenuBarIcon``) and the dialogs' face (`DialogFace`) both draw from here, so
/// they cannot differ.
///
/// The numbers are in the face's own grid, 22 × 16 with y up. A ``Fit`` puts them where a drawing wants them.
enum UnibrowFace {
    /// What the eyes do. The brow never changes.
    enum Eyes: Equatable, Sendable {
        case open
        /// The left eye closed.
        case wink
        case closed
    }

    /// Where the face goes: the grid scaled by `x` and `y`, then moved by `offset`. Eyes stay round and the lids
    /// keep one thickness: both follow `x` only.
    struct Fit: Equatable, Sendable {
        var x: Double
        var y: Double
        var offset: CGPoint
        /// The size of the drawing the face sits in.
        var size: CGSize

        /// The face alone, on its own grid: the menu bar glyph of a copy run outside an app bundle.
        static let plain = Fit(x: 1, y: 1, offset: .zero, size: CGSize(width: 22, height: 16))

        /// The face as it sits inside the notch outline of the bundled menu bar glyph
        /// (`Resources/MenuBar/*.pdf`, 28.4 × 20 pt): narrower and flatter, as on the app icon.
        static let inNotch = Fit(
            x: 8.0 / 11, y: 5.0 / 8, offset: CGPoint(x: 6, y: 5), size: CGSize(width: 28.4, height: 20))

        /// The notch outline of the bundled glyph, in that glyph's points: what the face is centred in.
        static let notchOutline = CGRect(x: 3, y: 3, width: 22, height: 14)

        func point(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: x * self.x + offset.x, y: y * self.y + offset.y)
        }
    }

    static let eyeCentres = [7.0, 15.0]
    static let eyeHeight = 5.1
    static let eyeRadius = 1.9
    static let lidWidth = 1.5

    /// One curve of the brow: its end point and two control points.
    private typealias Curve = (to: (Double, Double), c1: (Double, Double), c2: (Double, Double))

    private static let browStart = (1.5, 9.2)
    private static let browCurves: [Curve] = [
        ((7, 13.6), (3, 11.8), (4.8, 13.5)),
        ((11, 12.7), (9, 13.7), (10, 12.8)),
        ((15, 13.6), (12, 12.8), (13, 13.7)),
        ((20.5, 9.2), (17.2, 13.5), (19, 11.8)),
        ((15, 11.4), (18.8, 10.6), (17, 11.4)),
        ((11, 10.8), (13.2, 11.4), (12, 10.8)),
        ((7, 11.4), (10, 10.8), (8.8, 11.4)),
        ((1.5, 9.2), (5, 11.4), (3.2, 10.6)),
    ]

    /// The brow, closed, to be filled.
    static func brow(_ fit: Fit) -> CGPath {
        let path = CGMutablePath()
        path.move(to: fit.point(browStart.0, browStart.1))
        for curve in browCurves {
            path.addCurve(
                to: fit.point(curve.to.0, curve.to.1), control1: fit.point(curve.c1.0, curve.c1.1),
                control2: fit.point(curve.c2.0, curve.c2.1))
        }
        path.closeSubpath()
        return path
    }

    /// The open eyes of `eyes`, to be filled (empty when both are closed).
    static func openEyes(_ eyes: Eyes, _ fit: Fit) -> CGPath {
        let path = CGMutablePath()
        let radius = eyeRadius * fit.x
        for (index, x) in eyeCentres.enumerated() where !isClosed(eyes, eye: index) {
            let centre = fit.point(x, eyeHeight)
            // AppKit's oval, not Core Graphics' ellipse: their curves differ by a shade at the edge, and the menu
            // bar glyph was always drawn with this one.
            path.addPath(
                NSBezierPath(
                    ovalIn: CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2)
                ).cgPath)
        }
        return path
    }

    /// The closed eyes of `eyes`: lids to be stroked ``lidWidth(_:)`` wide with round ends (empty when both are
    /// open).
    static func lids(_ eyes: Eyes, _ fit: Fit) -> CGPath {
        let path = CGMutablePath()
        for (index, x) in eyeCentres.enumerated() where isClosed(eyes, eye: index) {
            path.move(to: fit.point(x - 2.2, 5.4))
            path.addCurve(to: fit.point(x + 2.2, 5.4), control1: fit.point(x - 1, 4), control2: fit.point(x + 1, 4))
        }
        return path
    }

    static func lidWidth(_ fit: Fit) -> Double { lidWidth * fit.x }

    static func isClosed(_ eyes: Eyes, eye index: Int) -> Bool {
        switch eyes {
        case .open: false
        case .wink: index == 0
        case .closed: true
        }
    }
}
