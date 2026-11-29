import Foundation
import Testing
@testable import UnibrowCore

@Suite struct OtherCopiesTests {
    private let brew = OtherCopies.Copy(path: "/Applications/Unibrow.app", version: "0.4.2")
    private let plugin = OtherCopies.Copy(path: "/Users/a/Applications/Unibrow.app", version: "0.3.2")

    @Test func aloneThereIsNothingToSay() {
        #expect(OtherCopies.advice(running: brew, others: []) == .none)
        // The running copy found by the scan is not "another".
        #expect(OtherCopies.advice(running: brew, others: [brew]) == .none)
    }

    @Test func anOlderOrEqualCopyIsOfferedForTheTrash() {
        #expect(OtherCopies.advice(running: brew, others: [brew, plugin]) == .offerToTrash([plugin]))
        let same = OtherCopies.Copy(path: plugin.path, version: "0.4.2")
        #expect(OtherCopies.advice(running: brew, others: [same]) == .offerToTrash([same]))
        // A copy that does not say its version is treated as not newer.
        let unknown = OtherCopies.Copy(path: plugin.path, version: nil)
        #expect(OtherCopies.advice(running: brew, others: [unknown]) == .offerToTrash([unknown]))
    }

    @Test func aNewerCopyIsNeverOfferedForTheTrash() {
        #expect(OtherCopies.advice(running: plugin, others: [brew]) == .useNewer(brew))
    }

    @Test func theSignatureChangesOnlyWhenTheCopiesDo() {
        let a = OtherCopies.signature(of: [brew, plugin])
        #expect(a == OtherCopies.signature(of: [plugin, brew]))
        #expect(a != OtherCopies.signature(of: [brew]))
        #expect(a != OtherCopies.signature(of: [brew, OtherCopies.Copy(path: plugin.path, version: "0.3.3")]))
    }

    @Test func theStandardLocationsAreTheTwoApplicationsFolders() {
        #expect(
            OtherCopies.standardLocations(home: "/Users/a/")
                == ["/Applications/Unibrow.app", "/Users/a/Applications/Unibrow.app"])
    }

    /// The bug the first run on a real Mac showed: the running bundle's URL ends in a slash, the standard
    /// location did not, so the app never recognised itself as installed and never asked.
    @Test func theSameFolderNamedTwoWaysIsOneCopy() {
        let fromBundle = OtherCopies.Copy(path: "/Applications/Unibrow.app/", version: "0.4.2")
        #expect(fromBundle.path == "/Applications/Unibrow.app")
        #expect(OtherCopies.standardLocations(home: "/Users/a").contains(fromBundle.path))
        #expect(OtherCopies.advice(running: fromBundle, others: [brew, plugin]) == .offerToTrash([plugin]))
        #expect(OtherCopies.Copy(path: "/Applications/./Unibrow.app//", version: nil).path == "/Applications/Unibrow.app")
    }
}
