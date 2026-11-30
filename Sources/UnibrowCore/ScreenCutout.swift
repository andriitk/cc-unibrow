public import Foundation

/// What the top of a screen has where the camera is, as far as the notch's
/// look goes. macOS reports either cut-out only as geometry (the gap between
/// `NSScreen.auxiliaryTopLeftArea` and `auxiliaryTopRightArea`, and the top
/// safe-area inset), with no API that names it, so the shape tells them apart.
public enum ScreenCutout: Sendable, Equatable {
    /// A tab hanging from the top edge (MacBook Air, mini-LED MacBook Pro):
    /// the island is flush with the edge and grows out of it.
    case notch
    /// A pill under the top edge (the MacBook Pro with a Dynamic Island):
    /// the island floats as a pill around it.
    case island
    /// Nothing there (external displays, older Macs): a virtual notch.
    case none

    /// A notch is about six times as wide as it is tall (185 × 32 pt on a 14"
    /// MacBook Pro, 220 × 38 on a 16"), and stays above four even with
    /// Larger Text scaling (about 110 × 26). The island area reports about
    /// 59 × 40 pt (Mac17,13, macOS 27.2). Three sits safely between them.
    public static let islandMaxAspect: Double = 3

    /// The cut-out for a gap `width` wide in a band `height` tall; no band, no cut-out.
    public static func classify(width: Double, height: Double) -> ScreenCutout {
        guard width > 0, height > 0 else { return .none }
        return width / height < islandMaxAspect ? .island : .notch
    }

    /// The island floats this far under the top edge; its pill fills the rest
    /// of the band (5 pt and 35 pt of 40, as measured on Mac17,13).
    public static let islandTopGap: Double = 5
}
