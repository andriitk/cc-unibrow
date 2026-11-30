import CryptoKit
public import Foundation

/// Tells whether a newer Unibrow was released, from GitHub's "latest release"
/// answer for this repository. Pure: the app does the request, once a day on
/// its own (``isAutomaticCheckDue(lastCheck:now:)``) and when the user asks.
public enum UpdateCheck {
    /// How often the app looks for a new release on its own.
    public static let automaticInterval: TimeInterval = 24 * 60 * 60

    /// Whether the once-a-day check should run now: never checked yet, a day
    /// has passed, or the clock was set back past the last check.
    public static func isAutomaticCheckDue(lastCheck: Date?, now: Date) -> Bool {
        guard let lastCheck else { return true }
        let elapsed = now.timeIntervalSince(lastCheck)
        return elapsed >= automaticInterval || elapsed < 0
    }

    /// GitHub's public API; no token, nothing about the user is sent.
    public static let latestReleaseURL = URL(string: "https://api.github.com/repos/andriitk/unibrow/releases/latest")!

    public struct Release: Sendable, Equatable {
        /// Dotted version without the tag's `v`, e.g. `0.3.2`.
        public let version: String
        /// The release's page on github.com.
        public let page: URL
    }

    public enum Outcome: Sendable, Equatable {
        case upToDate
        case newer(Release)
    }

    /// The release in GitHub's answer; `nil` when it is not one this app can
    /// trust: not JSON, no dotted version in the tag, or a page that is not
    /// on github.com.
    public static func release(fromLatestJSON data: Data) -> Release? {
        struct Answer: Decodable {
            let tag_name: String
            let html_url: String
        }
        guard data.count <= 1_000_000,
              let answer = try? JSONDecoder().decode(Answer.self, from: data)
        else { return nil }
        let version = answer.tag_name.hasPrefix("v") ? String(answer.tag_name.dropFirst()) : answer.tag_name
        guard numbers(version) != nil,
              let page = URL(string: answer.html_url), page.scheme == "https", page.host() == "github.com"
        else { return nil }
        return Release(version: version, page: page)
    }

    /// What `latest` means for an app at version `current`.
    public static func outcome(current: String, latest: Release) -> Outcome {
        isNewer(latest.version, than: current) ? .newer(latest) : .upToDate
    }

    /// Whether dotted version `candidate` is higher than `current`
    /// (`0.10.0` > `0.9.9`; a missing part counts as 0). False when either
    /// is not a dotted number.
    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        guard let left = numbers(candidate), let right = numbers(current) else { return false }
        for index in 0..<max(left.count, right.count) {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0
            if a != b { return a > b }
        }
        return false
    }

    /// `0.3.2` → `[0, 3, 2]`; `nil` unless one to four parts of digits.
    static func numbers(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...4).contains(parts.count) else { return nil }
        var result: [Int] = []
        for part in parts {
            guard !part.isEmpty, part.count <= 6, part.allSatisfy(\.isASCII), let number = Int(part), number >= 0
            else { return nil }
            result.append(number)
        }
        return result
    }

    // MARK: - Installing an update

    /// Where a release's app and its checksum are: built from the checked
    /// version, never taken from a server's answer.
    public static func downloads(version: String) -> (app: URL, checksum: URL)? {
        guard numbers(version) != nil,
              let app = URL(string: "https://github.com/andriitk/unibrow/releases/download/v\(version)/Unibrow.zip"),
              let checksum = URL(string: app.absoluteString + ".sha256")
        else { return nil }
        return (app, checksum)
    }

    /// The checksum in a `shasum -a 256` file: 64 lowercase hex digits first.
    public static func checksum(inFile text: String) -> String? {
        guard let first = text.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).first,
              first.count == 64, first.allSatisfy({ $0.isASCII && ($0.isNumber || ("a"..."f").contains($0)) })
        else { return nil }
        return String(first)
    }

    public static func sha256(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// The code requirement an update must meet: signed with a Developer ID
    /// certificate of `team`, the team that signed the running app. `nil`
    /// unless `team` looks like a team identifier.
    public static func developerIDRequirement(team: String) -> String? {
        guard team.count == 10, team.allSatisfy({ $0.isASCII && ($0.isNumber || $0.isUppercase) }) else { return nil }
        return "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists "
            + "and certificate leaf[field.1.2.840.113635.100.6.1.13] exists "
            + "and certificate leaf[subject.OU] = \"\(team)\""
    }
}
