import AppKit

/// The menu bar glyph: the app icon's face — a unibrow over two eyes — drawn
/// as a template image so macOS tints it for light and dark menu bars.
///
/// - Eyes open: watching for requests.
/// - Eyes closed: paused, everything goes to the terminal.
/// - Left eye closed: a wink, for a moment, when the menu opens.
enum MenuBarIcon {
    enum Mood {
        case watching, paused, winking
    }

    /// Cached per mood; drawing is cheap but the label re-renders often.
    @MainActor private static var cache: [Mood: NSImage] = [:]
    @MainActor private static var dottedCache: [Mood: NSImage] = [:]

    /// The glyph; with `updateAvailable`, an orange dot at its upper right says a new version is out.
    @MainActor
    static func image(_ mood: Mood, updateAvailable: Bool = false) -> NSImage {
        if updateAvailable {
            if let image = dottedCache[mood] { return image }
            let image = withUpdateDot(image(mood))
            dottedCache[mood] = image
            return image
        }
        if let image = cache[mood] { return image }
        let image = draw(mood)
        cache[mood] = image
        return image
    }

    static let updateDotColor = NSColor.systemOrange

    /// Where the dot sits, in points from the top left of the 28.4 × 20 pt glyph: on the notch outline's upper
    /// right corner, with a gap cut around it so it reads as a badge, not a blob. The lower right corner stays free.
    static let updateDot = (center: CGPoint(x: 23.8, y: 4.6), radius: 2.9, gap: 1.3)

    /// A template image is one colour, so the glyph is drawn in the menu bar's label colour at draw time (it follows
    /// light, dark and the highlighted button), then the gap is cleared and the dot drawn in orange.
    private static func withUpdateDot(_ template: NSImage) -> NSImage {
        let image = NSImage(size: template.size, flipped: true) { rect in
            template.draw(in: rect)
            NSColor.labelColor.set()
            rect.fill(using: .sourceAtop)
            let dot = updateDot
            func circle(_ radius: Double) -> NSBezierPath {
                NSBezierPath(
                    ovalIn: CGRect(
                        x: dot.center.x - radius, y: dot.center.y - radius, width: radius * 2, height: radius * 2))
            }
            NSGraphicsContext.current?.compositingOperation = .clear
            circle(dot.radius + dot.gap).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            updateDotColor.setFill()
            circle(dot.radius).fill()
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = template.accessibilityDescription
        return image
    }

    /// The glyph's file in the app bundle (`Resources/MenuBar/*.pdf`, copied
    /// by `scripts/build-app.sh`): the face in the notch's outline.
    private static func fileName(_ mood: Mood) -> String {
        switch mood {
        case .watching: "MenuBarGlyph"
        case .paused: "MenuBarGlyphPaused"
        case .winking: "MenuBarGlyphWink"
        }
    }

    /// The bundled glyph; the drawn face below when running unbundled
    /// (`swift run`), which has no resources.
    private static func draw(_ mood: Mood) -> NSImage {
        guard let url = Bundle.main.url(forResource: fileName(mood), withExtension: "pdf"),
              let image = NSImage(contentsOf: url)
        else { return drawFace(mood) }
        image.isTemplate = true
        image.accessibilityDescription = "Unibrow"
        return image
    }

    private static func drawFace(_ mood: Mood) -> NSImage {
        let size = NSSize(width: 22, height: 16)
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setFill()
            NSColor.black.setStroke()

            // Unibrow: two soft arches meeting in a gentle dip, tapered ends.
            let brow = NSBezierPath()
            brow.move(to: NSPoint(x: 1.5, y: 9.2))
            brow.curve(to: NSPoint(x: 7, y: 13.6), controlPoint1: NSPoint(x: 3, y: 11.8), controlPoint2: NSPoint(x: 4.8, y: 13.5))
            brow.curve(to: NSPoint(x: 11, y: 12.7), controlPoint1: NSPoint(x: 9, y: 13.7), controlPoint2: NSPoint(x: 10, y: 12.8))
            brow.curve(to: NSPoint(x: 15, y: 13.6), controlPoint1: NSPoint(x: 12, y: 12.8), controlPoint2: NSPoint(x: 13, y: 13.7))
            brow.curve(to: NSPoint(x: 20.5, y: 9.2), controlPoint1: NSPoint(x: 17.2, y: 13.5), controlPoint2: NSPoint(x: 19, y: 11.8))
            brow.curve(to: NSPoint(x: 15, y: 11.4), controlPoint1: NSPoint(x: 18.8, y: 10.6), controlPoint2: NSPoint(x: 17, y: 11.4))
            brow.curve(to: NSPoint(x: 11, y: 10.8), controlPoint1: NSPoint(x: 13.2, y: 11.4), controlPoint2: NSPoint(x: 12, y: 10.8))
            brow.curve(to: NSPoint(x: 7, y: 11.4), controlPoint1: NSPoint(x: 10, y: 10.8), controlPoint2: NSPoint(x: 8.8, y: 11.4))
            brow.curve(to: NSPoint(x: 1.5, y: 9.2), controlPoint1: NSPoint(x: 5, y: 11.4), controlPoint2: NSPoint(x: 3.2, y: 10.6))
            brow.close()
            brow.fill()

            switch mood {
            case .watching:
                for x in [7.0, 15.0] {
                    NSBezierPath(ovalIn: NSRect(x: x - 1.9, y: 3.2, width: 3.8, height: 3.8)).fill()
                }
            case .paused:
                for x in [7.0, 15.0] { closedEye(at: x) }
            case .winking:
                closedEye(at: 7)
                NSBezierPath(ovalIn: NSRect(x: 15 - 1.9, y: 3.2, width: 3.8, height: 3.8)).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Unibrow"
        return image
    }

    private static func closedEye(at x: Double) {
        let lid = NSBezierPath()
        lid.lineWidth = 1.5
        lid.lineCapStyle = .round
        lid.move(to: NSPoint(x: x - 2.2, y: 5.4))
        lid.curve(to: NSPoint(x: x + 2.2, y: 5.4), controlPoint1: NSPoint(x: x - 1, y: 4), controlPoint2: NSPoint(x: x + 1, y: 4))
        lid.stroke()
    }
}
