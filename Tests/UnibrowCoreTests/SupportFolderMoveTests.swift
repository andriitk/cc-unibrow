import Foundation
import Testing
@testable import UnibrowCore

/// The folder's move from `cc-unibrow` to `Unibrow`, on a temporary home: once, with a link left behind, never over a
/// folder that is already there.
@Suite struct SupportFolderMoveTests {
    let home: URL
    let old: URL
    let new: URL

    init() {
        home = FileManager.default.temporaryDirectory.appending(path: "unibrow-move-\(UUID().uuidString)")
        old = Paths.legacySupportDirectory(home: home)
        new = Paths.supportDirectory(home: home)
    }

    private func makeOld() throws {
        try FileManager.default.createDirectory(at: old.appending(path: "bin"), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: old.appending(path: "activity.json"))
    }

    private func linkTarget(_ url: URL) -> String? {
        try? FileManager.default.destinationOfSymbolicLink(atPath: url.path(percentEncoded: false))
    }

    @Test func theOldFolderMovesAndALinkStaysAtItsName() throws {
        try makeOld()
        #expect(SupportFolderMove.run(home: home) == .moved)
        #expect(FileManager.default.fileExists(atPath: new.appending(path: "activity.json").path(percentEncoded: false)))
        #expect(linkTarget(old) == "Unibrow")
        // What was written for the old path still reaches the file.
        #expect(try Data(contentsOf: old.appending(path: "activity.json")) == Data("{}".utf8))
    }

    @Test func runningAgainChangesNothing() throws {
        try makeOld()
        #expect(SupportFolderMove.run(home: home) == .moved)
        #expect(SupportFolderMove.run(home: home) == .alreadyMoved)
        #expect(linkTarget(old) == "Unibrow")
    }

    @Test func withoutAnOldFolderNothingIsMadeUp() throws {
        #expect(SupportFolderMove.run(home: home) == .nothing)
        #expect(!FileManager.default.fileExists(atPath: old.path(percentEncoded: false)))
        #expect(!FileManager.default.fileExists(atPath: new.path(percentEncoded: false)))
    }

    @Test func aNewFolderThatIsAlreadyThereIsNeverReplaced() throws {
        try makeOld()
        try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true)
        try Data("new".utf8).write(to: new.appending(path: "activity.json"))
        #expect(SupportFolderMove.run(home: home) == .bothExist)
        #expect(try Data(contentsOf: new.appending(path: "activity.json")) == Data("new".utf8))
        #expect(linkTarget(old) == nil)
    }

    // MARK: The old name ends

    private var settings: URL { home.appending(path: ".claude/settings.json") }

    /// Settings connected by a version that knew only the old folder name, next to a hook the user wrote.
    private func writeOldSettings() throws {
        let user = Data(#"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}]}}"#.utf8)
        let old = String(decoding: try HookSettings.installing(into: user), as: UTF8.self)
            .replacingOccurrences(of: HookSettings.marker, with: HookSettings.legacyMarker)
        try FileManager.default.createDirectory(at: settings.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(old.utf8).write(to: settings)
    }

    @Test func theFirstLaunchRewritesTheHooksAndKeepsTheLinkForRunningSessions() throws {
        try makeOld()
        try writeOldSettings()
        #expect(SupportFolderMove.run(home: home) == .moved)
        #expect(SupportFolderMove.tidy(home: home, settingsFile: settings) == .hooksRewritten)
        let text = String(decoding: try Data(contentsOf: settings), as: UTF8.self)
        #expect(!text.contains(HookSettings.legacyMarker))
        #expect(text.contains(HookSettings.marker) && text.contains("say done"))
        #expect(linkTarget(old) == "Unibrow")
    }

    @Test func theNextLaunchRemovesTheLinkAndNothingElse() throws {
        try makeOld()
        try writeOldSettings()
        #expect(SupportFolderMove.run(home: home) == .moved)
        #expect(SupportFolderMove.tidy(home: home, settingsFile: settings) == .hooksRewritten)
        let rewritten = try Data(contentsOf: settings)
        #expect(SupportFolderMove.run(home: home) == .alreadyMoved)
        #expect(SupportFolderMove.tidy(home: home, settingsFile: settings) == .linkRemoved)
        #expect(linkTarget(old) == nil)
        #expect(!FileManager.default.fileExists(atPath: old.path(percentEncoded: false)))
        #expect(FileManager.default.fileExists(atPath: new.appending(path: "activity.json").path(percentEncoded: false)))
        #expect(try Data(contentsOf: settings) == rewritten)
        // And once more: nothing left to do.
        #expect(SupportFolderMove.run(home: home) == .nothing)
        #expect(SupportFolderMove.tidy(home: home, settingsFile: settings) == .nothing)
    }

    @Test func settingsThatWereNeverConnectedAreNotTouched() throws {
        try makeOld()
        try FileManager.default.createDirectory(at: settings.deletingLastPathComponent(), withIntermediateDirectories: true)
        let user = Data(#"{"model":"opus"}"#.utf8)
        try user.write(to: settings)
        #expect(SupportFolderMove.run(home: home) == .moved)
        #expect(SupportFolderMove.tidy(home: home, settingsFile: settings) == .linkRemoved)
        #expect(try Data(contentsOf: settings) == user)
    }

    @Test func aRealFolderUnderTheOldNameIsNeverRemoved() throws {
        try makeOld()
        try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true)
        #expect(SupportFolderMove.run(home: home) == .bothExist)
        #expect(SupportFolderMove.tidy(home: home, settingsFile: settings) == .nothing)
        #expect(FileManager.default.fileExists(atPath: old.appending(path: "activity.json").path(percentEncoded: false)))
    }
}
