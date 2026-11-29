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
        let places = OtherCopies.standardLocations(home: URL(filePath: "/Users/a")).map(\.path)
        #expect(places == ["/Applications/Unibrow.app", "/Users/a/Applications/Unibrow.app"])
    }
}
