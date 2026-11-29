public import Foundation

/// Counts Claude Code's activity for the menu's grid by reading the
/// transcripts under one `projects` folder (`~/.claude/projects`).
///
/// What counts: a main-thread `user` line the person typed is a prompt (a
/// slash command counts; tool results, `isMeta` lines, compact summaries and
/// Claude Code's own wrappers do not); each `tool_use` block of a main-thread
/// `assistant` line is a tool call; subagent lines (`isSidechain`) never
/// count. A line counts once, by its `uuid`, on the local day of its
/// `timestamp` (``ActivityLedger``), so reading a file again changes nothing.
///
/// Cost: each ``refresh()`` reads only what was appended since the last one
/// (a byte offset per file, kept in memory); the first one after launch reads
/// everything. Memory is bounded by one chunk plus one line (``lineCap``).
/// Nothing leaves the Mac: the totals are saved to one local file.
public actor ActivityCounter {
    /// Where one transcript was read up to.
    private struct FileState {
        var identity: UInt64
        var offset: UInt64
    }

    /// Lines longer than this are skipped (a pasted image is megabytes of base64 on one line).
    static let lineCap = 8 * 1024 * 1024
    static let chunkSize = 1024 * 1024

    private let projects: URL
    private let configuration: ActivityConfiguration
    private var ledger: ActivityLedger
    private var files: [String: FileState] = [:]
    private var isDirty = false
    private var lastSave: ContinuousClock.Instant?

    /// Counts the transcripts under `projects` with `configuration` (its file holds the totals between launches).
    public init(projects: URL, configuration: ActivityConfiguration) {
        self.projects = projects
        self.configuration = configuration
        ledger =
            configuration.file.map { ActivityStore(url: $0).load(limits: configuration.limits) }
            ?? ActivityLedger(limits: configuration.limits)
    }

    /// Reads what is new and returns the totals the grid draws; `nil` when today has no calendar day.
    public func refresh() -> ActivitySnapshot? {
        let calendar = configuration.calendar
        guard let today = ActivityDay(configuration.now(), calendar: calendar),
              let window = ledger.window(today: today, calendar: calendar)
        else { return nil }
        for file in transcripts() { read(file, window: window, calendar: calendar) }
        // Only after a whole pass: settling closes old days, so the first launch must count all history first.
        if ledger.settle(today: today, calendar: calendar) { isDirty = true }
        saveIfDue()
        guard let first = today.adding(days: -(ActivitySnapshot.maxDays - 1), calendar: calendar) else { return nil }
        return ActivitySnapshot(days: ledger.totals(since: first), firstDay: ledger.firstDay)
    }

    /// Saves the totals now (the app quits).
    public func flush() {
        save()
    }

    // MARK: Files

    /// `<projects>/<project>/<session>.jsonl`. A linked project folder is skipped: it is another folder's content and
    /// would be read twice. Subagent transcripts live deeper and never count.
    private func transcripts() -> [URL] {
        let manager = FileManager.default
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
        guard let folders = try? manager.contentsOfDirectory(at: projects, includingPropertiesForKeys: keys) else {
            return []
        }
        var result: [URL] = []
        for folder in folders {
            guard let values = try? folder.resourceValues(forKeys: Set(keys)),
                  values.isDirectory == true, values.isSymbolicLink != true,
                  let entries = try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            else { continue }
            result += entries.filter { $0.pathExtension == "jsonl" }
        }
        return result
    }

    private func read(_ url: URL, window: ClosedRange<ActivityDay>, calendar: Calendar) {
        let path = url.path(percentEncoded: false)
        var status = stat()
        // `lstat`: a linked file is not followed.
        guard lstat(path, &status) == 0, status.st_mode & S_IFMT == S_IFREG else {
            files[path] = nil
            return
        }
        let identity = UInt64(status.st_ino)
        let size = UInt64(status.st_size)
        var state = files[path] ?? FileState(identity: identity, offset: 0)
        // Replaced or cut: from the start (lines already counted are skipped by their `uuid`).
        if state.identity != identity || size < state.offset { state = FileState(identity: identity, offset: 0) }
        defer { files[path] = state }
        guard size > state.offset, let handle = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: state.offset)) != nil else { return }

        let session = url.deletingPathExtension().lastPathComponent
        var pending = Data()
        var skipping = false
        var position = state.offset
        while position < size {
            let wanted = Int(min(UInt64(Self.chunkSize), size - position))
            guard let chunk = try? handle.read(upToCount: wanted), !chunk.isEmpty else { break }
            position += UInt64(chunk.count)
            var start = chunk.startIndex
            while let newline = chunk[start...].firstIndex(of: 0x0A) {
                if skipping {
                    skipping = false
                } else if pending.count + (newline - start) <= Self.lineCap {
                    pending.append(chunk[start..<newline])
                    count(pending, session: session, window: window, calendar: calendar)
                }
                pending.removeAll(keepingCapacity: true)
                start = chunk.index(after: newline)
                // Everything up to this newline is done: the next refresh starts after it.
                state.offset = position - UInt64(chunk.endIndex - start)
            }
            if !skipping {
                pending.append(chunk[start...])
                if pending.count > Self.lineCap {
                    pending.removeAll()
                    skipping = true
                }
            }
        }
    }

    private func count(_ line: Data, session: String, window: ClosedRange<ActivityDay>, calendar: Calendar) {
        guard let event = TranscriptActivity(line: line),
              let date = TranscriptActivity.date(event.timestamp),
              let day = ActivityDay(date, calendar: calendar)
        else { return }
        let counted = ActivityLine(
            key: ActivityLine.key(event.uuid), session: ActivityLine.key(event.sessionID ?? session),
            day: day, prompts: event.prompts, toolCalls: event.toolCalls)
        if ledger.record(counted, window: window) { isDirty = true }
    }

    // MARK: Saving

    private func saveIfDue() {
        guard isDirty else { return }
        if let lastSave, ContinuousClock.now - lastSave < configuration.saveDelay { return }
        save()
    }

    private func save() {
        guard isDirty, let file = configuration.file else { return }
        if (try? ActivityStore(url: file).save(ledger)) != nil {
            isDirty = false
            lastSave = .now
        }
    }
}

/// What one transcript line adds to the activity counts, or nothing.
struct TranscriptActivity: Equatable {
    let uuid: String
    let sessionID: String?
    let timestamp: String
    let prompts: Int
    let toolCalls: Int

    /// `nil` for a line that does not count (see ``ActivityCounter``) or is not a transcript line.
    init?(line: Data) {
        // Only `user` and `assistant` lines can count: skip decoding the rest.
        guard line.range(of: Self.userMark) != nil || line.range(of: Self.assistantMark) != nil,
              let head = try? JSONDecoder().decode(Head.self, from: line),
              !head.isSidechain, let uuid = head.uuid, let timestamp = head.timestamp
        else { return nil }
        let isPrompt = head.type == "user" && head.isPersonPrompt && !head.isMeta && !head.isCompactSummary
        let tools = head.type == "assistant" ? head.toolUses : 0
        guard isPrompt || tools > 0 else { return nil }
        self.uuid = uuid
        sessionID = head.sessionID
        self.timestamp = timestamp
        prompts = isPrompt ? 1 : 0
        toolCalls = tools
    }

    private static let userMark = Data(#""type":"user""#.utf8)
    private static let assistantMark = Data(#""type":"assistant""#.utf8)

    /// A transcript `timestamp` (ISO 8601, with or without fractional seconds).
    static func date(_ raw: String) -> Date? {
        guard raw.utf8.count <= 64 else { return nil }
        if let date = try? Date(raw, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) {
            return date
        }
        return try? Date(raw, strategy: Date.ISO8601FormatStyle())
    }

    /// What the person typed: a slash command counts; Claude Code's other
    /// wrappers (`<local-command-stdout>`, `<bash-input>`,
    /// `<task-notification>`, interrupt notices) do not.
    static func isPersonPrompt(_ text: String) -> Bool {
        let trimmed = text.drop(while: \.isWhitespace)
        if trimmed.hasPrefix("<command-name>") || trimmed.hasPrefix("<command-message>") { return true }
        guard let first = trimmed.first, first != "<" else { return false }
        return !trimmed.hasPrefix("[Request interrupted")
    }

    /// The fields of a line the count needs, decoded leniently: an unexpected type in one does not discard the line.
    private struct Head: Decodable {
        let type: String?
        let timestamp: String?
        let uuid: String?
        let sessionID: String?
        let isSidechain: Bool
        let isMeta: Bool
        let isCompactSummary: Bool
        let isPersonPrompt: Bool
        let toolUses: Int

        private enum Keys: String, CodingKey {
            case type, timestamp, uuid, sessionId, isSidechain, isMeta, isCompactSummary, message
        }

        private enum MessageKeys: String, CodingKey {
            case content
        }

        private struct Block: Decodable {
            let type: String?

            private enum Keys: String, CodingKey {
                case type
            }

            init(from decoder: any Decoder) throws {
                type = try? decoder.container(keyedBy: Keys.self).decodeIfPresent(String.self, forKey: .type)
            }
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: Keys.self)
            type = try? container.decodeIfPresent(String.self, forKey: .type)
            timestamp = try? container.decodeIfPresent(String.self, forKey: .timestamp)
            uuid = try? container.decodeIfPresent(String.self, forKey: .uuid)
            sessionID = try? container.decodeIfPresent(String.self, forKey: .sessionId)
            isSidechain = (try? container.decodeIfPresent(Bool.self, forKey: .isSidechain)) ?? false
            isMeta = (try? container.decodeIfPresent(Bool.self, forKey: .isMeta)) ?? false
            isCompactSummary = (try? container.decodeIfPresent(Bool.self, forKey: .isCompactSummary)) ?? false
            guard type == "user" || type == "assistant",
                  let message = try? container.nestedContainer(keyedBy: MessageKeys.self, forKey: .message)
            else {
                isPersonPrompt = false
                toolUses = 0
                return
            }
            let blocks = (try? message.decode([Block].self, forKey: .content)) ?? []
            if blocks.isEmpty {
                // Not an array: a user line with plain string content is a typed prompt.
                let text = type == "user" ? try? message.decode(String.self, forKey: .content) : nil
                isPersonPrompt = text.map(TranscriptActivity.isPersonPrompt) ?? false
                toolUses = 0
                return
            }
            isPersonPrompt =
                type == "user" && blocks.contains { $0.type == "text" || $0.type == "image" }
                && !blocks.contains { $0.type == "tool_result" }
            toolUses = type == "assistant" ? blocks.count(where: { $0.type == "tool_use" }) : 0
        }
    }
}
