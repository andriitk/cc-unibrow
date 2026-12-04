public import SwiftUI

/// Unibrow's mark, drawn cell by cell: an orange brow (#FFB04A) over two white
/// eyes, 14 × 8 cells, the same drawing as the website's. Code, not an image
/// file, so it stays sharp at any size. Pick `cell` (points) so one cell is a
/// whole number of pixels: 1.5 pt is 3 px on a Retina display.
public struct UnibrowMark: View {
    /// The cells, one string per row: `#` brow, `o` eye, `.` empty.
    nonisolated public static let rows = [
        "..............",
        ".############.",
        "##############",
        "#............#",
        "..............",
        "...oo....oo...",
        "...oo....oo...",
        "..............",
    ]
    nonisolated public static let columns = 14
    /// The brow's orange.
    nonisolated public static let browColor = Color(red: 0xFF / 255, green: 0xB0 / 255, blue: 0x4A / 255)
    /// The eyes' white.
    nonisolated public static let eyeColor = Color.white

    /// The side of one cell in points.
    public let cell: CGFloat

    public init(cell: CGFloat = 1.5) {
        self.cell = cell
    }

    public var body: some View {
        ZStack {
            CellShape(mark: "#").fill(Self.browColor)
            CellShape(mark: "o").fill(Self.eyeColor)
        }
        .frame(width: CGFloat(Self.columns) * cell, height: CGFloat(Self.rows.count) * cell)
        .accessibilityElement()
        .accessibilityLabel("Unibrow")
    }
}

/// The cells marked `mark` as one shape, scaled to the frame it gets.
private struct CellShape: Shape {
    let mark: Character

    func path(in rect: CGRect) -> Path {
        let width = rect.width / CGFloat(UnibrowMark.columns)
        let height = rect.height / CGFloat(UnibrowMark.rows.count)
        var path = Path()
        for (y, row) in UnibrowMark.rows.enumerated() {
            for (x, cell) in row.enumerated() where cell == mark {
                path.addRect(CGRect(x: rect.minX + CGFloat(x) * width, y: rect.minY + CGFloat(y) * height, width: width, height: height))
            }
        }
        return path
    }
}
