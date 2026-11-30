import AppKit
import SwiftUI
import Testing
@testable import UnibrowApp

/// Draws every dialog without opening a window. With `UNIBROW_DIALOG_SHOTS` set to a folder, the drawings are saved
/// there as PNG files at 2x, to be looked at.
@MainActor
@Suite("Dialogs drawn")
struct DialogRenderTests {
    private func size(_ dialog: UnibrowDialog) -> CGSize {
        let view = DialogView(dialog: dialog, choose: { _ in })
        return NSHostingController(rootView: view).sizeThatFits(in: CGSize(width: 2_000, height: 4_000))
    }

    @Test("Every dialog keeps its width and stays compact")
    func compact() {
        for (name, dialog) in DialogGallery.all {
            let measured = size(dialog)
            #expect(abs(measured.width - DialogTheme.width) < 0.5, "\(name)")
            #expect(measured.height > 150 && measured.height < 380, "\(name): \(measured.height) pt tall")
        }
    }

    @Test("A code, a footnote and a detail line each add their height, and the width stays")
    func codeAndFootnote() {
        let plain = UnibrowDialog(title: "T", message: "M", primary: .init("OK"), secondary: "Cancel")
        var withCode = plain
        withCode.code = "493 027"
        var withFootnote = withCode
        withFootnote.footnote = "Expires in 2:00"
        var withDetail = withFootnote
        withDetail.detail = "office-display.local"
        let heights = [plain, withCode, withFootnote, withDetail].map { size($0).height }
        #expect(heights[1] > heights[0] + 50, "the code is large")
        #expect(heights[2] > heights[1] + 15)
        #expect(heights[3] > heights[2] + 30)
        for (name, dialog) in DialogGallery.withCode {
            let measured = size(dialog)
            #expect(abs(measured.width - DialogTheme.width) < 0.5, "\(name)")
            #expect(measured.height < 420, "\(name): \(measured.height) pt tall")
        }
        // A code too long for the line is scaled down, never wrapped onto a second line.
        var long = withCode
        long.code = "4930 2781 5546 0912 3377"
        #expect(size(long).height <= heights[1] + 0.5)
        #expect(abs(size(long).width - DialogTheme.width) < 0.5)
    }

    @Test("More text makes a dialog taller instead of being cut off")
    func growsWithText() {
        let short = UnibrowDialog(title: "Title", message: "One line.", primary: .init("OK"))
        var long = short
        long.title = String(repeating: "A long title that has to wrap onto more lines ", count: 3)
        long.message = String(repeating: "A long message that has to wrap onto more lines. ", count: 12)
        long.detail = String(repeating: "/a/very/long/path/that/wraps", count: 8)
        let (small, large) = (size(short), size(long))
        #expect(abs(large.width - DialogTheme.width) < 0.5)
        #expect(large.height > small.height + 150)
    }

    @Test("Button titles too long for one row are stacked, not squeezed")
    func longButtonsStack() {
        let sideBySide = UnibrowDialog(title: "T", message: "M", primary: .init("Connect"), secondary: "Not Now")
        let stacked = UnibrowDialog(
            title: "T", message: "M", primary: .init("Open the Releases Page in the Browser Now"),
            secondary: "Close This Dialog and Do Nothing Else")
        #expect(size(stacked).height > size(sideBySide).height + 30)
        #expect(abs(size(stacked).width - DialogTheme.width) < 0.5)
    }

    @Test("Saves the drawings when asked to", .enabled(if: ProcessInfo.processInfo.environment["UNIBROW_DIALOG_SHOTS"] != nil))
    func saveDrawings() throws {
        let folder = URL(filePath: ProcessInfo.processInfo.environment["UNIBROW_DIALOG_SHOTS"] ?? "")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var shots = DialogGallery.all + DialogGallery.withCode
        // Wording far longer than the app's own, and button titles that do not fit one row: nothing may be clipped.
        shots.append((
            "90-long-text",
            UnibrowDialog(
                mark: .problem,
                title: "A title long enough that it has to wrap onto a second line of the dialog",
                message: String(repeating: "A message much longer than any the app shows wraps and makes the "
                    + "dialog taller. ", count: 4),
                detail: "/Users/someone/Library/Application Support/a/very/long/folder/name/that/wraps/settings.json",
                primary: .init("Open the Releases Page in the Browser"), secondary: "Close and Decide Later")))
        for (name, dialog) in shots {
            // On a mid-grey backdrop, so the dialog's own edge and corners show.
            let view = DialogView(dialog: dialog, choose: { _ in })
                .padding(24)
                .background(Color(white: 0.5))
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let image = try #require(renderer.nsImage)
            let tiff = try #require(image.tiffRepresentation)
            let png = try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
            try png.write(to: folder.appending(path: "\(name).png"))
        }
        try Bitmaps.png(faceMoods())?.write(to: folder.appending(path: "30-face-moods.png"))
        try Bitmaps.png(faceComparison())?.write(to: folder.appending(path: "31-face-compare.png"))
    }

    private func image(_ view: some View) -> NSImage {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        return renderer.nsImage ?? NSImage()
    }

    private func island(_ mark: UnibrowDialog.Mark) -> NSImage {
        image(DialogIsland(mark: mark).scaleEffect(2.2, anchor: .top).frame(width: 300, height: 150, alignment: .top)
            .background(DialogTheme.surface.color))
    }

    /// The three faces the dialogs use, side by side: eyes open, a wink, eyes closed.
    private func faceMoods() -> NSBitmapImageRep {
        let marks: [UnibrowDialog.Mark] = [.asking, .pleased, .working]
        return Bitmaps.render(size: CGSize(width: 960, height: 170), scale: 2) {
            NSColor(white: 0.5, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: 960, height: 170).fill()
            for (index, mark) in marks.enumerated() {
                island(mark).draw(in: NSRect(x: 15 + index * 315, y: 10, width: 300, height: 150))
            }
        }
    }

    /// The app icon, the bundled menu bar glyph scaled up, and the dialog's face: one face.
    private func faceComparison() throws -> NSBitmapImageRep {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let icon = try #require(NSImage(contentsOf: root.appending(path: "docs/icon.png")))
        let glyph = try #require(NSImage(contentsOf: root.appending(path: "Resources/MenuBar/MenuBarGlyph.pdf")))
        let face = island(.asking)
        return Bitmaps.render(size: CGSize(width: 960, height: 320), scale: 2) {
            NSColor(white: 0.5, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: 960, height: 320).fill()
            icon.draw(in: NSRect(x: 10, y: 10, width: 300, height: 300))
            NSColor.white.setFill()
            NSRect(x: 330, y: 60, width: 300, height: 200).fill()
            // The glyph's page is 28.4 x 20 pt: ten times that.
            glyph.draw(in: NSRect(x: 338, y: 60, width: 284, height: 200))
            face.draw(in: NSRect(x: 650, y: 85, width: 300, height: 150))
        }
    }
}
