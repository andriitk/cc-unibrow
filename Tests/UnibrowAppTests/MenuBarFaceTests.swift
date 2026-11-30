import AppKit
import CryptoKit
import Testing
@testable import UnibrowApp

/// The face has one set of shapes (`UnibrowFace`). Moving the menu bar glyph's drawing onto it must not change the
/// glyph by a pixel, and the shapes must be those of the glyph every user has in the menu bar.
@MainActor
@Suite("The face's one geometry")
struct MenuBarFaceTests {
    private static let moods: [(MenuBarIcon.Mood, String)] = [
        (.watching, "MenuBarGlyph"), (.paused, "MenuBarGlyphPaused"), (.winking, "MenuBarGlyphWink"),
    ]

    private static var resources: URL {
        URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Resources/MenuBar")
    }

    /// The drawn glyph (a copy outside an app bundle), before and after: the same bytes at 1x, 2x and 3x.
    @Test func theDrawnGlyphIsPixelForPixelWhatItWas() {
        for (mood, name) in Self.moods {
            for scale in 1...3 {
                let now = Bitmaps.bytes(Bitmaps.render(MenuBarIcon.drawFace(mood), scale: scale))
                let before = Bitmaps.bytes(Bitmaps.render(Self.faceAsDrawnBefore(mood), scale: scale))
                #expect(!now.isEmpty && now.contains { $0 != 0 }, "\(name): nothing was drawn")
                let different = zip(now, before).filter { $0 != $1 }
                let worst = different.map { abs(Int($0) - Int($1)) }.max() ?? 0
                #expect(
                    now.count == before.count && different.isEmpty,
                    "\(name) at \(scale)x: \(different.count) bytes differ, by up to \(worst)")
            }
        }
    }

    /// The bundled glyph is three files this change does not touch.
    @Test func theBundledGlyphFilesAreUntouched() throws {
        let expected = [
            "MenuBarGlyph": "51dc6b07e867e4f028e917267a4ad91288b9dcbe3a715ce1b44b13f91e6b9fe2",
            "MenuBarGlyphPaused": "332344f3ba850ba7e3d30f98429324c3d0bf0a9cf65a5f53daa60b11eb36acb0",
            "MenuBarGlyphWink": "1ff42a5b6c96a1b2c35be8d77beef34a2be906552c6a4142febd6675476c353c",
        ]
        for (name, hash) in expected {
            let data = try Data(contentsOf: Self.resources.appending(path: "\(name).pdf"))
            #expect(SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == hash, "\(name)")
        }
    }

    /// The shared shapes, placed with `Fit.inNotch`, cover the face in the bundled glyph: inside the notch outline
    /// the two drawings agree: edge pixels may differ by a shade (the PDF renderer smooths differently), never by a shape.
    @Test func theSharedShapesAreTheBundledGlyphsFace() throws {
        let fit = UnibrowFace.Fit.inNotch
        // The part of the glyph that holds the face and none of the outline's stroke.
        let inside = CGRect(x: 6.5, y: 6.25, width: 15, height: 7.75)
        let scale = 8
        for (mood, name) in Self.moods {
            // The file's own page, drawn as it is stored (AppKit rounds its 28.4 pt width up to 29 in the menu bar).
            let url = Self.resources.appending(path: "\(name).pdf")
            let pdf = try #require(CGPDFDocument(url as CFURL)?.page(at: 1))
            #expect(abs(pdf.getBoxRect(.mediaBox).width - fit.size.width) < 0.001)
            let page = Bitmaps.render(size: fit.size, scale: scale) {
                NSGraphicsContext.current?.cgContext.drawPDFPage(pdf)
            }
            let bundled = Bitmaps.alpha(page, in: inside, scale: scale)
            let eyes = MenuBarIcon.eyes(mood)
            let drawn = Bitmaps.alpha(
                Bitmaps.render(size: fit.size, scale: scale) {
                    NSColor.black.set()
                    NSBezierPath(cgPath: UnibrowFace.brow(fit)).fill()
                    NSBezierPath(cgPath: UnibrowFace.openEyes(eyes, fit)).fill()
                    let lids = NSBezierPath(cgPath: UnibrowFace.lids(eyes, fit))
                    lids.lineWidth = UnibrowFace.lidWidth(fit)
                    lids.lineCapStyle = .round
                    lids.stroke()
                }, in: inside, scale: scale)
            #expect(bundled.count == drawn.count && !drawn.isEmpty)
            #expect(bundled.contains { $0 > 200 }, "\(name): the file drew no face")
            // At 8 pixels a point, a shape moved by 0.05 pt changes edge pixels by 100 of 255. The PDF renderer
            // smooths edges a little differently, which stays under 48.
            let differences = zip(bundled, drawn).map { abs(Int($0) - Int($1)) }
            let worst = differences.max() ?? 255
            let mean = Double(differences.reduce(0, +)) / Double(max(differences.count, 1))
            #expect(worst <= 48, "\(name): a pixel differs by \(worst) of 255")
            #expect(mean < 1, "\(name): pixels differ by \(mean) of 255 on average")
        }
    }

    @Test func onlyTheEyesChangeWithTheMood() {
        let fit = UnibrowFace.Fit.plain
        #expect(UnibrowFace.openEyes(.closed, fit).isEmpty)
        #expect(UnibrowFace.lids(.open, fit).isEmpty)
        #expect(UnibrowFace.isClosed(.wink, eye: 0) && !UnibrowFace.isClosed(.wink, eye: 1))
        // The dialogs use the same three, and nothing else.
        #expect(UnibrowDialog.Mark.asking.eyes == .open)
        #expect(UnibrowDialog.Mark.problem.eyes == .open)
        #expect(UnibrowDialog.Mark.pleased.eyes == .wink)
        #expect(UnibrowDialog.Mark.working.eyes == .closed)
    }

    // MARK: The drawing code as it was before `UnibrowFace` (release 0.4.8), kept to compare with

    private static func faceAsDrawnBefore(_ mood: MenuBarIcon.Mood) -> NSImage {
        let size = NSSize(width: 22, height: 16)
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setFill()
            NSColor.black.setStroke()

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
                for x in [7.0, 15.0] { closedEyeBefore(at: x) }
            case .winking:
                closedEyeBefore(at: 7)
                NSBezierPath(ovalIn: NSRect(x: 15 - 1.9, y: 3.2, width: 3.8, height: 3.8)).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func closedEyeBefore(at x: Double) {
        let lid = NSBezierPath()
        lid.lineWidth = 1.5
        lid.lineCapStyle = .round
        lid.move(to: NSPoint(x: x - 2.2, y: 5.4))
        lid.curve(to: NSPoint(x: x + 2.2, y: 5.4), controlPoint1: NSPoint(x: x - 1, y: 4), controlPoint2: NSPoint(x: x + 1, y: 4))
        lid.stroke()
    }
}
