public import Foundation

/// What to do about another copy of the app on the same Mac (the retired
/// plugin installed to `~/Applications`, Homebrew installs to `/Applications`,
/// so one Mac can end up with both). Pure: the app finds the copies and asks the user.
public enum OtherCopies {
    public struct Copy: Sendable, Equatable {
        public let path: String
        /// Dotted version, `nil` when the bundle does not say.
        public let version: String?

        /// `path` is kept in one form (no trailing slash, no `.` or `..`), so
        /// the same folder named two ways is one copy: a bundle's own URL ends
        /// in a slash, a path typed by hand does not.
        public init(path: String, version: String?) {
            self.path = OtherCopies.normalized(path)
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

    /// The folders an installer puts the app in, as normalized paths.
    public static func standardLocations(home: String) -> [String] {
        ["/Applications/Unibrow.app", normalized(home) + "/Applications/Unibrow.app"]
    }

    public static func normalized(_ path: String) -> String {
        var result = (path as NSString).standardizingPath
        while result.count > 1, result.hasSuffix("/") { result.removeLast() }
        return result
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
