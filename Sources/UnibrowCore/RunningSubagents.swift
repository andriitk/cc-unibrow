public import Foundation

/// Subagents running in each session, from `SubagentStart` and `SubagentStop`.
///
/// When entries go away:
/// - `SubagentStop` with the same `agent_id`;
/// - `SessionEnd`: the session is gone;
/// - `Stop` or `StopFailure` whose `background_tasks` lists fewer subagents
///   than are tracked: the oldest extra entries are dropped (none listed:
///   all of them). Without `background_tasks` nothing changes;
/// - after `maxAge` without any event from that agent, for a stop that never
///   arrived.
///
/// Not on `UserPromptSubmit` or a plain `Stop`: Claude Code starts subagents
/// in the background by default, and they keep running while the main
/// conversation ends its turn or takes the next prompt.
///
/// Bounded: at most `maxPerSession` agents per session (the oldest go first)
/// and `maxSessions` sessions (the least recently active go first).
///
/// It also remembers the order subagents started in, per session and type,
/// so a request card can say which one asks (``label(for:)``). A number is
/// given once, at the first `SubagentStart`, and kept after the subagent
/// stops; only `SessionEnd` forgets it. Bounded too: `maxNumberedPerSession`
/// agents (the oldest lose their number, the others keep theirs),
/// `maxNumberedTypes` types and `maxSessions` sessions.
public struct RunningSubagents: Sendable, Equatable {
    public struct Agent: Sendable, Hashable {
        public let id: String
        /// `agent_type`, e.g. `Explore`; escaped for display.
        public let type: String?
        public let startedAt: Date
        /// The last hook event from this agent.
        public var lastSeen: Date
    }

    /// What a card shows: `2 agents`, with the types as help text.
    public struct Badge: Sendable, Equatable {
        public let text: String
        public let help: String
    }

    /// Who asks, for a request card: the subagent's type and, when more than
    /// one subagent of that type has started in the session, which of them.
    public struct Label: Sendable, Equatable {
        /// `agent_type`, escaped for display.
        public let type: String
        /// The subagent's place in start order among those of its type, from 1.
        public let number: Int?

        public init(type: String, number: Int? = nil) {
            self.type = type
            self.number = number
        }

        /// `#2`, or nothing for the only one of its type.
        public var numberSuffix: String { number.map { " #\($0)" } ?? "" }
        /// `general-purpose #2`.
        public var name: String { type + numberSuffix }
    }

    /// Agents per session, oldest first.
    public private(set) var sessions: [String: [Agent]] = [:]

    /// Start order of one session's subagents.
    private struct Started: Sendable, Equatable {
        struct Entry: Sendable, Equatable {
            let type: String
            let number: Int
        }
        var entries: [String: Entry] = [:]
        /// Agent IDs in `entries`, oldest first.
        var order: [String] = []
        /// How many subagents of each type have started.
        var perType: [String: Int] = [:]
    }

    private var started: [String: Started] = [:]
    /// Session IDs in `started`, least recently used first.
    private var startedSessions: [String] = []

    public static let maxPerSession = 64
    public static let maxNumberedPerSession = 256
    public static let maxNumberedTypes = 64
    public static let maxSessions = 100
    /// Longer than any real subagent run; only a net for a missed stop.
    public static let maxAge: TimeInterval = 6 * 60 * 60

    public init() {}

    public func count(sessionID: String) -> Int { sessions[sessionID]?.count ?? 0 }

    public func agents(sessionID: String) -> [Agent] { sessions[sessionID] ?? [] }

    /// `nil` when nothing runs in the session.
    public func badge(sessionID: String) -> Badge? {
        let agents = agents(sessionID: sessionID)
        guard !agents.isEmpty else { return nil }
        var types: [String: Int] = [:]
        for agent in agents { types[agent.type ?? "agent", default: 0] += 1 }
        let summary = types.keys.sorted().map { type in
            types[type] == 1 ? type : "\(type) ×\(types[type] ?? 0)"
        }.joined(separator: ", ")
        let noun = agents.count == 1 ? "subagent" : "subagents"
        return Badge(
            text: agents.count == 1 ? "1 agent" : "\(agents.count) agents",
            help: "\(agents.count) \(noun) running: \(summary)"
        )
    }

    /// The label of the subagent that sent `request`; `nil` when the main
    /// agent asks. A subagent this value never saw start (the app started
    /// later, or the entry was dropped) gets its type alone.
    public func label(for request: PendingRequest) -> Label? {
        label(sessionID: request.sessionID, agentID: request.agentID, agentType: request.agentType)
    }

    public func label(sessionID: String, agentID: String?, agentType: String?) -> Label? {
        guard let type = Self.displayType(agentType) else { return nil }
        guard let agentID, let session = started[sessionID], let entry = session.entries[agentID],
              entry.type == type, session.perType[type, default: 0] > 1
        else { return Label(type: type) }
        return Label(type: type, number: entry.number)
    }

    /// `agent_type` as shown: one line, control characters made visible; `nil` when there is nothing to show.
    private static func displayType(_ type: String?) -> String? {
        type.map(ElicitationRequest.label).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Applies a hook event. Returns whether anything changed.
    @discardableResult
    public mutating func handle(_ event: HookEvent, payload: HookPayload, now: Date = .now) -> Bool {
        guard let sessionID = payload.sessionID else { return false }
        switch event {
        case .subagentStart:
            guard let id = payload.agentID, !id.isEmpty else { return false }
            start(id: id, type: payload.agentType, sessionID: sessionID, now: now)
            return true
        case .subagentStop:
            guard let id = payload.agentID, var agents = sessions[sessionID],
                  let index = agents.firstIndex(where: { $0.id == id })
            else { return false }
            agents.remove(at: index)
            sessions[sessionID] = agents.isEmpty ? nil : agents
            return true
        case .sessionEnd:
            started[sessionID] = nil
            startedSessions.removeAll { $0 == sessionID }
            return sessions.removeValue(forKey: sessionID) != nil
        case .stop, .stopFailure:
            guard let tasks = payload.raw["background_tasks"]?.arrayValue, let agents = sessions[sessionID] else { return false }
            let stillRunning = tasks.filter {
                let type = $0["type"]?.stringValue
                return type == "subagent" || type == "teammate"
            }.count
            guard agents.count > stillRunning else { return false }
            let kept = Array(agents.suffix(stillRunning))
            sessions[sessionID] = kept.isEmpty ? nil : kept
            return true
        default:
            // Any other event from inside a subagent shows it is alive.
            guard let id = payload.agentID, var agents = sessions[sessionID],
                  let index = agents.firstIndex(where: { $0.id == id })
            else { return false }
            agents[index].lastSeen = now
            sessions[sessionID] = agents
            return false
        }
    }

    /// Drops agents not heard from for `maxAge`.
    public mutating func removeExpired(now: Date, maxAge: TimeInterval = Self.maxAge) {
        for (sessionID, agents) in sessions {
            let kept = agents.filter { now.timeIntervalSince($0.lastSeen) <= maxAge }
            if kept.count != agents.count { sessions[sessionID] = kept.isEmpty ? nil : kept }
        }
    }

    public mutating func removeAll() {
        sessions.removeAll()
        started.removeAll()
        startedSessions.removeAll()
    }

    /// Gives a subagent its number, once.
    private mutating func number(id: String, type: String?, sessionID: String) {
        startedSessions.removeAll { $0 == sessionID }
        startedSessions.append(sessionID)
        if startedSessions.count > Self.maxSessions {
            for dropped in startedSessions.prefix(startedSessions.count - Self.maxSessions) { started[dropped] = nil }
            startedSessions.removeFirst(startedSessions.count - Self.maxSessions)
        }
        var session = started[sessionID] ?? Started()
        defer { started[sessionID] = session }
        guard let type, session.entries[id] == nil,
              session.perType[type] != nil || session.perType.count < Self.maxNumberedTypes
        else { return }
        let number = session.perType[type, default: 0] + 1
        session.perType[type] = number
        session.entries[id] = Started.Entry(type: type, number: number)
        session.order.append(id)
        if session.order.count > Self.maxNumberedPerSession {
            for dropped in session.order.prefix(session.order.count - Self.maxNumberedPerSession) {
                session.entries[dropped] = nil
            }
            session.order.removeFirst(session.order.count - Self.maxNumberedPerSession)
        }
    }

    private mutating func start(id: String, type: String?, sessionID: String, now: Date) {
        number(id: id, type: Self.displayType(type), sessionID: sessionID)
        var agents = sessions[sessionID] ?? []
        if let index = agents.firstIndex(where: { $0.id == id }) {
            // Resumed, or a teammate taking its next message: same agent.
            agents[index].lastSeen = now
        } else {
            agents.append(Agent(id: id, type: Self.displayType(type), startedAt: now, lastSeen: now))
            if agents.count > Self.maxPerSession { agents.removeFirst(agents.count - Self.maxPerSession) }
        }
        sessions[sessionID] = agents
        if sessions.count > Self.maxSessions {
            let quietest = sessions
                .filter { $0.key != sessionID }
                .min { ($0.value.map(\.lastSeen).max() ?? .distantPast) < ($1.value.map(\.lastSeen).max() ?? .distantPast) }
            if let quietest { sessions[quietest.key] = nil }
        }
    }
}
