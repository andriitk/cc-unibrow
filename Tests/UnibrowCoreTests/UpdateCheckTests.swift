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
        let page = "https://github.com/andriitk/cc-unibrow/releases/tag/v0.3.3"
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
                fromLatestJSON: json(tag: "v0.4.0", url: "https://github.com/andriitk/cc-unibrow/releases/tag/v0.4.0")))
        #expect(UpdateCheck.outcome(current: "0.3.2", latest: release) == .newer(release))
        #expect(UpdateCheck.outcome(current: "0.4.0", latest: release) == .upToDate)
        #expect(UpdateCheck.outcome(current: "0.5.0", latest: release) == .upToDate)
    }
}
