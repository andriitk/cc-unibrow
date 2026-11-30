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

    /// The face alone, from the shared shapes (``UnibrowFace``).
    static func drawFace(_ mood: Mood) -> NSImage {
        let fit = UnibrowFace.Fit.plain
        let eyes = eyes(mood)
        let image = NSImage(size: fit.size, flipped: false) { _ in
            NSColor.black.setFill()
            NSColor.black.setStroke()
            NSBezierPath(cgPath: UnibrowFace.brow(fit)).fill()
            NSBezierPath(cgPath: UnibrowFace.openEyes(eyes, fit)).fill()
            let lids = NSBezierPath(cgPath: UnibrowFace.lids(eyes, fit))
            lids.lineWidth = UnibrowFace.lidWidth(fit)
            lids.lineCapStyle = .round
            lids.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Unibrow"
        return image
    }

    static func eyes(_ mood: Mood) -> UnibrowFace.Eyes {
        switch mood {
        case .watching: .open
        case .paused: .closed
        case .winking: .wink
        }
    }
}
