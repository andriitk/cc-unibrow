import AppKit
import SwiftUI
import Testing
import UnibrowCore
@testable import UnibrowApp

/// What Uninstall asks of an extension, and the menu line of a build without one.
@MainActor
@Suite struct ExtensionUninstallTests {
    /// Records what it is asked, in order.
    final class Recorder: AppExtension {
        var calls: [String] = []
        var answer: ExtensionRemoval = .removed
        var isRunning = true
        /// What `uninstall()` saw: an extension that was already stopped cannot remove what it keeps elsewhere.
        var wasRunningAtUninstall: Bool?

        var menuSection: MenuSection { MenuSection(title: "Test", entries: []) }
        func perform(_ id: String) {}
        func decorate(glyph: NSImage) -> NSImage { glyph }
        var buildNote: String? { nil }
        var installsUpdates: Bool { true }
        var mirror: (any NotchMirror)? { nil }
        func start() {}
        func stop() async {
            calls.append("stop")
            isRunning = false
        }
        var requests: [UninstallRequest] = []
        func uninstall(_ request: UninstallRequest) async -> ExtensionRemoval {
            requests.append(request)
            calls.append("uninstall")
            wasRunningAtUninstall = isRunning
            return answer
        }
    }

    @Test func theExtensionUninstallsWhileItStillRunsAndIsStoppedAfterwards() async {
        let recorder = Recorder()
        #expect(await AppModel.removing(recorder, .fromMenu) == .removed)
        #expect(recorder.calls == ["uninstall", "stop"])
        #expect(recorder.requests == [UninstallRequest(mayAsk: true)])
        #expect(recorder.wasRunningAtUninstall == true)
    }

    @Test(arguments: [ExtensionRemoval.cancelled, .failed(["Not now."])])
    func anExtensionThatDoesNotRemoveItselfKeepsRunning(answer: ExtensionRemoval) async {
        let recorder = Recorder()
        recorder.answer = answer
        // A change of mind comes back as that, not as something that went wrong.
        // From the command: the extension hears that it may not ask, and which of its flags were passed.
        let request = UninstallRequest(mayAsk: false, flags: ["--leave-it"])
        #expect(await AppModel.removing(recorder, request) == answer)
        #expect(recorder.requests == [request])
        #expect(recorder.calls == ["uninstall"])
        #expect(recorder.isRunning)
    }

    @Test func aBuildWithoutAnExtensionSaysWhatIsComing() {
        #expect(MenuSection.comingSoon.entries == [.note(title: "Connect iPhone", symbol: "iphone", badge: "Coming Soon")])
    }

    @Test func aStatusLineShowsItsSymbolAndAGreenDotOnlyWhileOn() throws {
        let on = StatusMenu.statusItem(title: "Device", symbol: "circle", isOn: true)
        #expect(on.image != nil)
        #expect(!on.isEnabled)
        let title = try #require(on.attributedTitle)
        #expect(title.string == "Device ●")
        let dot = title.attribute(.foregroundColor, at: title.length - 1, effectiveRange: nil) as? NSColor
        #expect(dot == StatusMenu.statusDotColor)

        let off = StatusMenu.statusItem(title: "Device · Paused", symbol: "circle", isOn: false)
        #expect(off.image != nil)
        #expect(off.attributedTitle == nil)
        #expect(off.title == "Device · Paused")
    }

    /// With `UNIBROW_DIALOG_SHOTS` set to a folder, the menu line is drawn there to be looked at.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["UNIBROW_DIALOG_SHOTS"] != nil))
    func savesTheMenuNoteWhenAskedTo() throws {
        let folder = URL(filePath: ProcessInfo.processInfo.environment["UNIBROW_DIALOG_SHOTS"] ?? "")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, scheme, backdrop) in [("40-menu-note-dark", ColorScheme.dark, 0.17), ("41-menu-note-light", .light, 0.93)] {
            let view = VStack(alignment: .leading, spacing: 0) {
                Text("Remote").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    .padding(.leading, 31).frame(height: 22)
                MenuNoteRow(title: "Connect iPhone", symbol: "iphone", badge: "Coming Soon")
                Text("No pending approvals").font(.system(size: 13)).foregroundStyle(.tertiary)
                    .padding(.leading, 31).frame(height: 22)
            }
            .frame(width: 300, alignment: .leading)
            .padding(.vertical, 6)
            .background(Color(white: backdrop))
            .environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 3
            let image = try #require(renderer.nsImage)
            let tiff = try #require(image.tiffRepresentation)
            let png = try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
            try png.write(to: folder.appending(path: "\(name).png"))
        }
    }
}
