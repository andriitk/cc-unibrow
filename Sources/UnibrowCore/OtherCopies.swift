public import Foundation

/// What to do about another copy of the app on the same Mac (the plugin
/// installs to `~/Applications`, Homebrew to `/Applications`, so one Mac can
/// end up with both). Pure: the app finds the copies and asks the user.
public enum OtherCopies {
    public struct Copy: Sendable, Equatable {
        public let path: String
        /// Dotted version, `nil` when the bundle does not say.
        public let version: String?

        public init(path: String, version: String?) {
            self.path = path
            self.version = version
        }
    }

    public enum Advice: Sendable, Equatable {
        /// Nothing else is installed.
        case none
        /// The other copies are not newer than the running one: offer to move
        /// them to the Trash.
        case offerToTrash([Copy])
        /// A newer copy exists: this one should not be the one that runs.
        case useNewer(Copy)
    }

    /// The folders an installer puts the app in.
    public static func standardLocations(home: URL) -> [URL] {
        [URL(filePath: "/Applications/Unibrow.app"), home.appending(path: "Applications/Unibrow.app")]
    }

    public static func advice(running: Copy, others: [Copy]) -> Advice {
        let others = others.filter { $0.path != running.path }
        guard !others.isEmpty else { return .none }
        if let running = running.version,
           let newer = others.first(where: { $0.version.map { UpdateCheck.isNewer($0, than: running) } ?? false }) {
            return .useNewer(newer)
        }
        return .offerToTrash(others)
    }

    /// One answer per set of copies: asked again only when the set changes.
    public static func signature(of copies: [Copy]) -> String {
        copies.map { "\($0.path)@\($0.version ?? "?")" }.sorted().joined(separator: "|")
    }
}
