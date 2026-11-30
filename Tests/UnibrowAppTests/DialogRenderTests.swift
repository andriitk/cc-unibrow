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
        var shots = DialogGallery.all
        // Wording far longer than the app's own, and button titles that do not fit one row: nothing may be clipped.
        shots.append((
            "90-long-text",
            UnibrowDialog(
                mark: .worried,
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
    }
}
