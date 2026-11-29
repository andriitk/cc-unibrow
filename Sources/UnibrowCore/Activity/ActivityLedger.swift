public import Foundation

/// A local calendar day, `yyyymmdd`.
public struct ActivityDay: Hashable, Comparable, Sendable, Codable, CustomStringConvertible {
    /// `yyyymmdd`, e.g. 20261119.
    public let rawValue: Int

    /// A day from its parts; `nil` when they are not a plausible date.
    public init?(year: Int, month: Int, day: Int) {
        guard (2000...9999).contains(year), (1...12).contains(month), (1...31).contains(day) else { return nil }
        rawValue = year * 10_000 + month * 100 + day
    }

    /// The local day of `date` in `calendar`.
    public init?(_ date: Date, calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        self.init(year: year, month: month, day: day)
    }

    /// The year, e.g. 2026.
    public var year: Int { rawValue / 10_000 }
    /// The month, 1…12.
    public var month: Int { rawValue / 100 % 100 }
    /// The day of the month, 1…31.
    public var day: Int { rawValue % 100 }

    /// Noon of the day in `calendar` (noon: no daylight-saving edge moves it to another day).
    public func date(in calendar: Calendar) -> Date? {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))
    }

    /// The day `count` days later (earlier when negative).
    public func adding(days count: Int, calendar: Calendar) -> ActivityDay? {
        guard let date = date(in: calendar), let moved = calendar.date(byAdding: .day, value: count, to: date) else {
            return nil
        }
        return ActivityDay(moved, calendar: calendar)
    }

    /// Earlier days first.
    public static func < (lhs: ActivityDay, rhs: ActivityDay) -> Bool { lhs.rawValue < rhs.rawValue }

    /// "2026-11-19".
    public var description: String { String(format: "%04d-%02d-%02d", year, month, day) }

    /// Decodes `yyyymmdd`, refusing an impossible day.
    public init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(Int.self)
        guard let day = ActivityDay(year: raw / 10_000, month: raw / 100 % 100, day: raw % 100) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "bad day"))
        }
        self = day
    }

    /// Encodes `yyyymmdd`.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// One day's counts: prompts the person typed, tool calls Claude made, sessions active.
public struct ActivityTotals: Hashable, Sendable {
    /// User lines the person typed (not tool results, meta lines, compact summaries or Claude Code's wrappers).
    public var prompts: Int
    /// `tool_use` blocks in assistant lines.
    public var toolCalls: Int
    /// Distinct sessions with a prompt or a tool call that day.
    public var sessions: Int

    /// Memberwise.
    public init(prompts: Int = 0, toolCalls: Int = 0, sessions: Int = 0) {
        self.prompts = prompts
        self.toolCalls = toolCalls
        self.sessions = sessions
    }
}

/// One counted transcript line: a prompt or an assistant line with tool calls, already reduced to keys.
struct ActivityLine: Sendable, Equatable {
    /// The line's `uuid`, folded to 64 bits: the dedupe key (resumed and forked sessions repeat lines).
    let key: UInt64
    /// The session, folded to 64 bits.
    let session: UInt64
    let day: ActivityDay
    let prompts: Int
    let toolCalls: Int

    /// 64 bits of a UUID string (both halves folded), or FNV-1a of the bytes for anything else. Stable across launches,
    /// unlike `Hasher`.
    static func key(_ text: String) -> UInt64 {
        if let uuid = UUID(uuidString: text) {
            let bytes = withUnsafeBytes(of: uuid.uuid) { Array($0) }
            let high = bytes[0..<8].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            let low = bytes[8..<16].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            return high ^ low
        }
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }
}

/// The per-day totals the Mac menu's activity grid shows, and the system of record for them: transcripts
/// may be deleted, the totals stay.
///
/// Idempotent by construction: a line counts once, by its `uuid`. Every transcript is read again at each
/// launch, and resumed or forked sessions repeat lines; lines already seen are skipped.
/// The keys are kept only for the last ``Limits/openDays`` days; older days are *settled*: their totals are final and
/// lines dated on them are ignored, so a rescan cannot count them twice and the keys stay bounded.
///
/// Bounds: at most ``Limits/maxDays`` days of totals, ``Limits/maxKeysPerDay`` line keys and
/// ``Limits/maxSessionsPerDay`` session keys per open day (beyond them a line is not counted: an undercount, never a
/// count that grows with every rescan).
public struct ActivityLedger: Sendable, Equatable {
    /// Bounds.
    public struct Limits: Sendable, Equatable {
        /// Days of totals kept (older ones are dropped).
        public var maxDays: Int
        /// Days that still take new lines and keep their keys (today included).
        public var openDays: Int
        /// Line keys per open day.
        public var maxKeysPerDay: Int
        /// Session keys per open day.
        public var maxSessionsPerDay: Int

        /// 3 years of totals; the last 60 days open; 5 000 lines and 500 sessions a day (the owner's busiest
        /// measured day: 47 prompts, 405 tool calls, 15 sessions).
        public static let standard = Limits(maxDays: 1_100, openDays: 60, maxKeysPerDay: 5_000, maxSessionsPerDay: 500)

        /// Memberwise.
        public init(maxDays: Int, openDays: Int, maxKeysPerDay: Int, maxSessionsPerDay: Int) {
            self.maxDays = max(1, maxDays)
            self.openDays = max(1, min(openDays, maxDays))
            self.maxKeysPerDay = max(1, maxKeysPerDay)
            self.maxSessionsPerDay = max(1, maxSessionsPerDay)
        }
    }

    struct Day: Sendable, Equatable {
        var prompts = 0
        var toolCalls = 0
        var sessionCount = 0
        /// `nil` once settled.
        var keys: Set<UInt64>? = []
        var sessions: Set<UInt64>? = []

        var totals: ActivityTotals { ActivityTotals(prompts: prompts, toolCalls: toolCalls, sessions: sessionCount) }
    }

    /// The bounds this ledger keeps.
    public let limits: Limits
    private(set) var days: [ActivityDay: Day] = [:]
    /// Days up to this one are final.
    private(set) var settledThrough: ActivityDay?

    /// An empty ledger.
    public init(limits: Limits = .standard) { self.limits = limits }

    /// The days a line may count on when today is `today`: the kept range up to tomorrow (a clock a little ahead).
    func window(today: ActivityDay, calendar: Calendar) -> ClosedRange<ActivityDay>? {
        guard let oldest = today.adding(days: -(limits.maxDays - 1), calendar: calendar),
            let tomorrow = today.adding(days: 1, calendar: calendar)
        else { return nil }
        return oldest...tomorrow
    }

    /// Counts `line` unless it was counted already, its day is settled or outside `window` (``window(today:calendar:)``),
    /// or its day is full. `true` when a total changed.
    @discardableResult
    mutating func record(_ line: ActivityLine, window: ClosedRange<ActivityDay>) -> Bool {
        if let settledThrough, line.day <= settledThrough { return false }
        guard window.contains(line.day) else { return false }
        var day = days[line.day] ?? Day()
        guard var keys = day.keys, var sessions = day.sessions else { return false }
        guard !keys.contains(line.key), keys.count < limits.maxKeysPerDay else { return false }
        keys.insert(line.key)
        day.prompts += line.prompts
        day.toolCalls += line.toolCalls
        if !sessions.contains(line.session), sessions.count < limits.maxSessionsPerDay {
            sessions.insert(line.session)
            day.sessionCount = sessions.count
        }
        day.keys = keys
        day.sessions = sessions
        days[line.day] = day
        return true
    }

    /// Settles every day older than the open window and drops days older than the kept range. Run after a full
    /// reconcile (so the first launch counts all history first) and before each save. `true` when anything changed.
    @discardableResult
    public mutating func settle(today: ActivityDay, calendar: Calendar) -> Bool {
        guard let lastSettled = today.adding(days: -limits.openDays, calendar: calendar),
            let oldest = today.adding(days: -(limits.maxDays - 1), calendar: calendar)
        else { return false }
        var changed = false
        for (key, day) in days {
            if key < oldest {
                days[key] = nil
                changed = true
            } else if key <= lastSettled, day.keys != nil {
                days[key]?.keys = nil
                days[key]?.sessions = nil
                changed = true
            }
        }
        if settledThrough.map({ $0 < lastSettled }) ?? true {
            settledThrough = lastSettled
            changed = true
        }
        return changed
    }

    /// The totals of every day from `first` on.
    public func totals(since first: ActivityDay) -> [ActivityDay: ActivityTotals] {
        var result: [ActivityDay: ActivityTotals] = [:]
        for (key, day) in days where key >= first { result[key] = day.totals }
        return result
    }

    /// The day the ledger has counts for that comes first; `nil` when empty (the grid says "since" it).
    public var firstDay: ActivityDay? { days.keys.min() }
}

// MARK: - File

extension ActivityLedger {
    /// Larger files are not read: the bound is ~60 open days × 5 000 keys plus the totals, far below it.
    static let maxFileBytes = 16 * 1024 * 1024

    private struct File: Codable {
        var version: Int
        var settledThrough: ActivityDay?
        var days: [StoredDay]
    }

    private struct StoredDay: Codable {
        var day: ActivityDay
        var prompts: Int
        var toolCalls: Int
        var sessions: Int
        /// Packed little-endian `UInt64`s, base64 (absent once settled).
        var keys: Data?
        var sessionKeys: Data?
    }

    /// The file's bytes (JSON; the keys packed).
    func encoded() throws -> Data {
        let stored = days.sorted { $0.key < $1.key }.map { key, day in
            StoredDay(
                day: key, prompts: day.prompts, toolCalls: day.toolCalls, sessions: day.sessionCount,
                keys: day.keys.map(Self.pack), sessionKeys: day.sessions.map(Self.pack))
        }
        return try JSONEncoder().encode(File(version: 1, settledThrough: settledThrough, days: stored))
    }

    /// Reads a file written by ``encoded()``, within `limits`. Throws on anything else (the caller keeps the bad file
    /// aside instead of overwriting history).
    init(decoding data: Data, limits: Limits) throws {
        guard data.count <= Self.maxFileBytes else { throw CocoaError(.fileReadTooLarge) }
        let file = try JSONDecoder().decode(File.self, from: data)
        guard file.version == 1, file.days.count <= limits.maxDays else { throw CocoaError(.fileReadCorruptFile) }
        self.init(limits: limits)
        settledThrough = file.settledThrough
        for stored in file.days {
            guard stored.prompts >= 0, stored.toolCalls >= 0, stored.sessions >= 0 else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let keys = try stored.keys.map { try Self.unpack($0, limit: limits.maxKeysPerDay) }
            let sessions = try stored.sessionKeys.map { try Self.unpack($0, limit: limits.maxSessionsPerDay) }
            days[stored.day] = Day(
                prompts: stored.prompts, toolCalls: stored.toolCalls, sessionCount: stored.sessions,
                keys: keys, sessions: (keys == nil) ? nil : (sessions ?? []))
        }
    }

    private static func pack(_ keys: Set<UInt64>) -> Data {
        var data = Data(capacity: keys.count * 8)
        for key in keys.sorted() { withUnsafeBytes(of: key.littleEndian) { data.append(contentsOf: $0) } }
        return data
    }

    private static func unpack(_ data: Data, limit: Int) throws -> Set<UInt64> {
        guard data.count % 8 == 0, data.count / 8 <= limit else { throw CocoaError(.fileReadCorruptFile) }
        var keys = Set<UInt64>(minimumCapacity: data.count / 8)
        let bytes = [UInt8](data)
        for start in stride(from: 0, to: bytes.count, by: 8) {
            let value = bytes[start..<(start + 8)].reversed().reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            keys.insert(value)
        }
        return keys
    }
}

/// The ledger's file in the app's folder (`activity.json`, 0600, atomic). A file that cannot be read is moved aside to
/// `activity.json.unreadable` (one, replaced each time) and counting starts again, so history is never silently
/// overwritten.
public struct ActivityStore: Sendable {
    /// The file.
    public let url: URL

    /// A store at `url`.
    public init(url: URL) { self.url = url }

    /// The saved ledger; an empty one when there is none or it was unreadable (then kept aside).
    func load(limits: ActivityLedger.Limits) -> ActivityLedger {
        guard let data = try? Data(contentsOf: url) else { return ActivityLedger(limits: limits) }
        do {
            return try ActivityLedger(decoding: data, limits: limits)
        } catch {
            let aside = url.appendingPathExtension("unreadable")
            try? FileManager.default.removeItem(at: aside)
            try? FileManager.default.moveItem(at: url, to: aside)
            return ActivityLedger(limits: limits)
        }
    }

    func save(_ ledger: ActivityLedger) throws {
        let manager = FileManager.default
        try manager.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        try ledger.encoded().write(to: url, options: .atomic)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path(percentEncoded: false))
    }
}

/// How activity is counted.
public struct ActivityConfiguration: Sendable {
    /// The ledger's file; `nil` keeps it in memory (tests).
    public var file: URL?
    /// Bounds of the ledger.
    public var limits: ActivityLedger.Limits
    /// The calendar that decides a line's day (the user's, kept current).
    public var calendar: Calendar
    /// Now (tests fix it).
    public var now: @Sendable () -> Date
    /// How long after a change the file is written (changes in between share the write).
    public var saveDelay: Duration

    /// Memberwise; defaults for the product.
    public init(
        file: URL?, limits: ActivityLedger.Limits = .standard, calendar: Calendar = .autoupdatingCurrent,
        now: @escaping @Sendable () -> Date = Date.init, saveDelay: Duration = .seconds(30)
    ) {
        self.file = file
        self.limits = limits
        self.calendar = calendar
        self.now = now
        self.saveDelay = saveDelay
    }
}

/// What the activity grid draws: day totals of the last ``maxDays`` days (days without activity are absent).
public struct ActivitySnapshot: Sendable, Equatable {
    /// Days a snapshot covers: a 53-week grid at most.
    public static let maxDays = 371

    /// Totals per day.
    public var days: [ActivityDay: ActivityTotals]
    /// The first day the ledger has counts for, possibly older than ``days`` ("since …").
    public var firstDay: ActivityDay?

    /// Memberwise.
    public init(days: [ActivityDay: ActivityTotals], firstDay: ActivityDay?) {
        self.days = days
        self.firstDay = firstDay
    }
}
