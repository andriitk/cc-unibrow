import Foundation
import Testing
@testable import UnibrowCore

/// Uninstall, on a temporary home: what goes, in which order, and what a
/// failure leaves for the next try. "The Trash" here is a folder of the test.
@Suite struct AppRemovalTests {
    struct Refused: Error {}

    let home: URL
    let settings: URL
    let support: URL
    let app: URL
    let trashFolder: URL

    init() throws {
        let manager = FileManager.default
        home = manager.temporaryDirectory.appending(path: "unibrow-removal-\(UUID().uuidString)")
        settings = ClaudeHooks.settingsFile(home: home, environment: [:])
        support = home.appending(path: "Library/Application Support/Unibrow")
        app = home.appending(path: "Applications/Unibrow.app")
        trashFolder = home.appending(path: ".Trash")
        for folder in [settings.deletingLastPathComponent(), support, app, trashFolder] {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try Data(#"{"model":"opus"}"#.utf8).write(to: settings)
        try Data("{}".utf8).write(to: support.appending(path: "activity.json"))
    }

    func removal(refusing refused: URL? = nil) -> AppRemoval {
        AppRemoval(settingsFile: settings, supportDirectory: support, appBundle: app) { [trashFolder] item in
            if item == refused { throw Refused() }
            try FileManager.default.moveItem(at: item, to: trashFolder.appending(path: item.lastPathComponent))
        }
    }

    func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
    }

    @Test func theHooksTheFolderAndTheAppGo() throws {
        #expect(ClaudeHooks.connect(file: settings) == nil)
        #expect(removal().run().isEmpty)
        #expect(!ClaudeHooks.isConnected(file: settings))
        // The rest of the user's settings stays.
        #expect(String(decoding: try Data(contentsOf: settings), as: UTF8.self).contains("opus"))
        #expect(!exists(support))
        #expect(!exists(app))
        #expect(exists(trashFolder.appending(path: "Unibrow/activity.json")))
        #expect(exists(trashFolder.appending(path: "Unibrow.app")))
    }

    @Test func settingsThatWereNeverConnectedStayByteForByte() throws {
        let before = try Data(contentsOf: settings)
        #expect(removal().run().isEmpty)
        #expect(try Data(contentsOf: settings) == before)
    }

    @Test func aFailureKeepsTheAppSoTheMenuCanTryAgain() throws {
        let problems = removal(refusing: support).run()
        #expect(problems.count == 1)
        #expect(exists(support))
        #expect(exists(app))
        // The second try does only what is left.
        #expect(removal().run().isEmpty)
        #expect(!exists(support))
        #expect(!exists(app))
    }

    @Test func somethingThatIsNotAnAppBundleIsNeverTrashed() throws {
        let binary = home.appending(path: "build/Unibrow")
        try FileManager.default.createDirectory(at: binary, withIntermediateDirectories: true)
        var removal = removal()
        removal.appBundle = binary
        #expect(removal.run().isEmpty)
        #expect(exists(binary))
    }

    @Test func theLinkAtTheOldFolderNameGoesToo() throws {
        let legacy = home.appending(path: "Library/Application Support/cc-unibrow")
        try FileManager.default.createSymbolicLink(atPath: legacy.path(percentEncoded: false), withDestinationPath: "Unibrow")
        let removal = AppRemoval(settingsFile: settings, supportDirectory: support, legacyLink: legacy, appBundle: app) {
            [trashFolder] item in
            try FileManager.default.moveItem(at: item, to: trashFolder.appending(path: item.lastPathComponent))
        }
        #expect(removal.run().isEmpty)
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: legacy.path(percentEncoded: false))) == nil)
        #expect(!exists(support) && !exists(app))
    }
}
