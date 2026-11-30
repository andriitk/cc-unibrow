import Foundation
import Testing
@testable import UnibrowCore

@Suite struct UpdateCheckTests {
    private func json(tag: String, url: String) -> Data {
        Data(#"{"tag_name":"\#(tag)","html_url":"\#(url)","name":"Unibrow"}"#.utf8)
    }

    @Test func versionsCompareAsNumbersNotText() {
        #expect(UpdateCheck.isNewer("0.10.0", than: "0.9.9"))
        #expect(UpdateCheck.isNewer("0.3.3", than: "0.3.2"))
        #expect(UpdateCheck.isNewer("1.0", than: "0.9.9"))
        #expect(!UpdateCheck.isNewer("0.3.2", than: "0.3.2"))
        #expect(!UpdateCheck.isNewer("0.3", than: "0.3.0"))
        #expect(!UpdateCheck.isNewer("0.3.1", than: "0.3.2"))
        #expect(!UpdateCheck.isNewer("banana", than: "0.3.2"))
        #expect(!UpdateCheck.isNewer("0.4.0", than: ""))
    }

    @Test func gitHubsAnswerBecomesAReleaseOnlyWhenItIsTrustworthy() throws {
        let page = "https://github.com/andriitk/unibrow/releases/tag/v0.3.3"
        let release = try #require(UpdateCheck.release(fromLatestJSON: json(tag: "v0.3.3", url: page)))
        #expect(release.version == "0.3.3" && release.page.absoluteString == page)

        #expect(UpdateCheck.release(fromLatestJSON: json(tag: "nightly", url: page)) == nil)
        #expect(UpdateCheck.release(fromLatestJSON: json(tag: "v0.3.3", url: "https://evil.example/x")) == nil)
        #expect(UpdateCheck.release(fromLatestJSON: json(tag: "v0.3.3", url: "http://github.com/x")) == nil)
        #expect(UpdateCheck.release(fromLatestJSON: Data("not json".utf8)) == nil)
        #expect(UpdateCheck.release(fromLatestJSON: Data(#"{"message":"rate limit"}"#.utf8)) == nil)
    }

    @Test func theOutcomeNamesTheNewerRelease() throws {
        let release = try #require(
            UpdateCheck.release(
                fromLatestJSON: json(tag: "v0.4.0", url: "https://github.com/andriitk/unibrow/releases/tag/v0.4.0")))
        #expect(UpdateCheck.outcome(current: "0.3.2", latest: release) == .newer(release))
        #expect(UpdateCheck.outcome(current: "0.4.0", latest: release) == .upToDate)
        #expect(UpdateCheck.outcome(current: "0.5.0", latest: release) == .upToDate)
    }

    @Test func downloadsAreBuiltFromTheCheckedVersionOnly() throws {
        let urls = try #require(UpdateCheck.downloads(version: "0.4.1"))
        #expect(urls.app.absoluteString == "https://github.com/andriitk/unibrow/releases/download/v0.4.1/Unibrow.zip")
        #expect(urls.checksum.absoluteString == urls.app.absoluteString + ".sha256")
        for bad in ["", "v0.4.1", "0.4.1/../../evil", "0.4.1?x=1", "latest"] {
            #expect(UpdateCheck.downloads(version: bad) == nil, "\(bad)")
        }
    }

    @Test func aChecksumFileYieldsItsDigestOrNothing() {
        let digest = String(repeating: "ab12", count: 16)
        #expect(UpdateCheck.checksum(inFile: "\(digest)  Unibrow.zip\n") == digest)
        #expect(UpdateCheck.checksum(inFile: digest) == digest)
        #expect(UpdateCheck.checksum(inFile: digest.uppercased() + "  Unibrow.zip") == nil)
        #expect(UpdateCheck.checksum(inFile: String(digest.dropLast()) + "  Unibrow.zip") == nil)
        #expect(UpdateCheck.checksum(inFile: "<html>Not Found</html>") == nil)
        #expect(UpdateCheck.checksum(inFile: "") == nil)
        // The digest of known bytes (the SHA-256 of "abc").
        #expect(
            UpdateCheck.sha256(of: Data("abc".utf8))
                == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @Test func theRequirementNamesTheTeamAndRefusesAnythingElse() throws {
        let requirement = try #require(UpdateCheck.developerIDRequirement(team: "ABCDE12345"))
        #expect(requirement.contains("certificate leaf[subject.OU] = \"ABCDE12345\""))
        #expect(requirement.hasPrefix("anchor apple generic"))
        for bad in ["", "abcde12345", "ABCDE1234", "ABCDE123456", "ABCDE\" or 1", "ABCDE 1234"] {
            #expect(UpdateCheck.developerIDRequirement(team: bad) == nil, "\(bad)")
        }
    }
}

@Suite struct AutomaticUpdateCheckTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func runsOnceADay() {
        #expect(UpdateCheck.isAutomaticCheckDue(lastCheck: nil, now: now))
        #expect(!UpdateCheck.isAutomaticCheckDue(lastCheck: now.addingTimeInterval(-60), now: now))
        #expect(!UpdateCheck.isAutomaticCheckDue(lastCheck: now.addingTimeInterval(-23 * 3600), now: now))
        #expect(UpdateCheck.isAutomaticCheckDue(lastCheck: now.addingTimeInterval(-24 * 3600), now: now))
        #expect(UpdateCheck.isAutomaticCheckDue(lastCheck: now.addingTimeInterval(-30 * 24 * 3600), now: now))
    }

    @Test func aClockSetBackDoesNotSilenceTheCheck() {
        #expect(UpdateCheck.isAutomaticCheckDue(lastCheck: now.addingTimeInterval(3600), now: now))
    }
}
