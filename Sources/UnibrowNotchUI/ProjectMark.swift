import SwiftUI
import UnibrowCore

/// A project's mark in the list: GitHub's for a repository whose `origin` is
/// there, else a folder. `side` is the mark's height in points.
struct ProjectMark: View {
    /// The repository root of the project's requests; `nil` outside git.
    let projectRoot: String?
    var side: CGFloat = 11

    var body: some View {
        if let projectRoot, ProjectMarks.shared.isOnGitHub(projectRoot) {
            GitHubMark().fill(style: FillStyle(eoFill: false)).frame(width: side, height: side)
                .accessibilityLabel("GitHub repository")
        } else {
            Image(systemName: "folder.fill").font(.system(size: side - 1))
                .accessibilityHidden(true)
        }
    }
}

/// Remembers, per repository root, whether it is on GitHub: the config file is
/// read once per root while the app runs, not on every redraw of the list.
@MainActor
final class ProjectMarks {
    static let shared = ProjectMarks()
    /// More roots than anyone has open; past it the oldest answers are dropped.
    static let limit = 256
    private var known: [String: Bool] = [:]

    func isOnGitHub(_ root: String) -> Bool {
        if let answer = known[root] { return answer }
        if known.count >= Self.limit { known.removeAll(keepingCapacity: true) }
        let answer = GitRemote.isOnGitHub(repositoryRoot: root)
        known[root] = answer
        return answer
    }
}

/// GitHub's mark as one shape on a 16 × 16 grid, scaled to its frame. Code,
/// not an image file, so it stays sharp at any size.
struct GitHubMark: Shape {
    /// `M x y`, `C c1x c1y c2x c2y x y`, `Z`.
    static let segments = [
        "M 8 0",
        "C 3.58 0 0 3.58 0 8",
        "C 0 11.54 2.29 14.53 5.47 15.59",
        "C 5.87 15.66 6.02 15.42 6.02 15.21",
        "C 6.02 15.02 6.01 14.39 6.01 13.72",
        "C 4 14.09 3.48 13.23 3.32 12.78",
        "C 3.23 12.55 2.84 11.84 2.5 11.65",
        "C 2.22 11.5 1.82 11.13 2.49 11.12",
        "C 3.12 11.11 3.57 11.7 3.72 11.94",
        "C 4.44 13.15 5.59 12.81 6.05 12.6",
        "C 6.12 12.08 6.33 11.73 6.56 11.53",
        "C 4.78 11.33 2.92 10.64 2.92 7.58",
        "C 2.92 6.71 3.23 5.99 3.74 5.43",
        "C 3.66 5.23 3.38 4.41 3.82 3.31",
        "C 3.82 3.31 4.49 3.1 6.02 4.13",
        "C 6.66 3.95 7.34 3.86 8.02 3.86",
        "C 8.7 3.86 9.38 3.95 10.02 4.13",
        "C 11.55 3.09 12.22 3.31 12.22 3.31",
        "C 12.66 4.41 12.38 5.23 12.3 5.43",
        "C 12.81 5.99 13.12 6.7 13.12 7.58",
        "C 13.12 10.65 11.25 11.33 9.47 11.53",
        "C 9.76 11.78 10.01 12.26 10.01 13.01",
        "C 10.01 14.08 10 14.94 10 15.21",
        "C 10 15.42 10.15 15.67 10.55 15.59",
        "C 13.806 14.491 15.999 11.437 16 8",
        "C 16 3.58 12.42 0 8 0",
        "Z",
    ]

    func path(in rect: CGRect) -> Path {
        let unit = min(rect.width, rect.height) / 16
        func point(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: rect.midX + (x - 8) * unit, y: rect.midY + (y - 8) * unit)
        }
        var path = Path()
        for segment in Self.segments {
            let parts = segment.split(separator: " ")
            let values = parts.dropFirst().compactMap { Double($0) }
            switch parts.first {
            case "M" where values.count == 2:
                path.move(to: point(values[0], values[1]))
            case "C" where values.count == 6:
                path.addCurve(
                    to: point(values[4], values[5]),
                    control1: point(values[0], values[1]),
                    control2: point(values[2], values[3])
                )
            default:
                path.closeSubpath()
            }
        }
        return path
    }
}
