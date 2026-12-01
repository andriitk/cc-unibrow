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
}
