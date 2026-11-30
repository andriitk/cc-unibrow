import Darwin
import Foundation
@testable import UnibrowApp
import Testing
import UnibrowCore
import UnibrowNotchUI

/// Every way a request or notice leaves the notch, through the real plugin socket and a fake hook client.
@MainActor
@Suite("Notch inbox", .serialized)
struct NotchInboxTests {
    /// A real server on a temp socket, its events fed to an inbox the way `NotchModel` feeds them.
    @MainActor
    final class Rig {
        let path = "/tmp/ubi-\(getpid())-\(UInt32.random(in: 0...UInt32.max))/s.sock"
        let server: ApprovalServer
        let inbox: NotchInbox
        var accepting = true
        var closed: [UUID] = []
        var arrivals: [NotchInbox.Arrival] = []
        private var pump: Task<Void, Never>?

        init(arrivalTime: @escaping () -> Date = Date.init) throws {
            server = ApprovalServer(path: path)
            inbox = NotchInbox(server: server, arrivalTime: arrivalTime)
            try server.start()
            inbox.onRequestClosed = { [weak self] in self?.closed.append($0.id) }
            pump = Task { [weak self, events = server.events] in
                for await event in events {
                    guard let self else { return }
                    if let arrival = self.inbox.receive(event, accepting: self.accepting) {
                        self.arrivals.append(arrival)
                    }
                }
            }
        }

        func tearDown() {
            pump?.cancel()
            server.stop()
            unlink(path)
            rmdir((path as NSString).deletingLastPathComponent)
        }

        /// Connects like a hook and sends `message`.
        func send(_ message: HookMessage) throws -> Int32 {
            let client = try UnixSocket.connect(path: path)
            try UnixSocket.writeAll(try WireProtocol.frame(message), to: client)
            return client
        }

        /// Sends an event that waits for no answer.
        func post(_ message: HookMessage) async throws {
            let before = arrivals.count
            close(try send(message))
            #expect(await NotchInboxTests.eventually { self.arrivals.count == before + 1 })
        }

        /// Sends a decision request and waits until it is on the list.
        func request(_ message: HookMessage) async throws -> (hook: Int32, request: PendingRequest) {
            let count = inbox.queue.count
            let hook = try send(message)
            #expect(await NotchInboxTests.eventually { self.inbox.queue.count == count + 1 })
            return (hook, try #require(inbox.queue.requests.last))
        }
    }

    static func eventually(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<500 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    struct NoReply: Error {}

    /// The hook's answer; `nil` when its connection was closed without one. Throws if neither happens in 5 s, so a
    /// broken inbox fails the test instead of hanging it.
    static func reply(_ hook: Int32) async throws -> Decision? {
        try await Task.detached {
            var ready = pollfd(fd: hook, events: Int16(POLLIN), revents: 0)
            guard poll(&ready, 1, 5_000) > 0 else { throw NoReply() }
            guard let line = try UnixSocket.readLine(from: hook) else { return nil as Decision? }
            return try WireProtocol.unframe(DecisionMessage.self, from: line).decision
        }.value
    }

    static func bash(_ session: String = "s1", command: String = "touch x") -> HookMessage {
        HookMessage(
            event: .permissionRequest,
            payload: .object([
                "session_id": .string(session), "tool_name": .string("Bash"), "cwd": .string("/tmp/repo"),
                "tool_input": .object(["command": .string(command)]),
            ]))
    }

    static let elicitation = HookMessage(
        event: .elicitation,
        payload: .object([
            "session_id": .string("s1"), "cwd": .string("/tmp/repo"), "mcp_server_name": .string("github"),
            "message": .string("Sign in"), "mode": .string("url"), "url": .string("https://example.com/auth"),
        ]))

    /// An MCP server's form: a required title of at most 10 characters and an optional switch.
    static func form(_ session: String = "s1") -> HookMessage {
        HookMessage(
            event: .elicitation,
            payload: .object([
                "session_id": .string(session), "cwd": .string("/tmp/repo"), "mcp_server_name": .string("linear"),
                "message": .string("Create the issue?"), "mode": .string("form"),
                "requested_schema": .object([
                    "type": .string("object"),
                    "properties": .object([
                        "title": .object([
                            "type": .string("string"), "title": .string("Title"), "maxLength": .number(10),
                        ]),
                        "notify": .object(["type": .string("boolean")]),
                    ]),
                    "required": .array([.string("title")]),
                ]),
            ]), propertyOrder: ["title", "notify"])
    }

    static func event(_ event: HookEvent, session: String = "s1", extra: [String: JSONValue] = [:]) -> HookMessage {
        HookMessage(
            event: event,
            payload: .object(
                ["session_id": .string(session), "cwd": .string("/tmp/repo")].merging(extra) { a, _ in a }))
    }

    static let toolEnded = event(
        .postToolUse,
        extra: ["tool_name": .string("Bash"), "tool_input": .object(["command": .string("touch x")])])

    @Test("A button sends its decision and only the first answer counts")
    func firstAnswerWins() async throws {
        let rig = try Rig()
        defer { rig.tearDown() }
        let (hook, request) = try await rig.request(Self.bash())
        defer { close(hook) }
        rig.inbox.decide(request, .deny)
        rig.inbox.decide(request, .allow)
        #expect(!rig.inbox.sendToTerminal(request))
        #expect(rig.inbox.queue.isEmpty)
        #expect(rig.closed == [request.id])
        #expect(try await Self.reply(hook) == .deny(message: "Denied from Unibrow.", interrupt: true))
        #expect(try await Self.reply(hook) == nil)
    }

    @Test("A question's answers go back as the tool's input")
    func question() async throws {
        let rig = try Rig()
        defer { rig.tearDown() }
        let (hook, request) = try await rig.request(Self.bash())
        defer { close(hook) }
        rig.inbox.answer(request, with: ["Which?": ["A", "B"]])
        #expect(rig.closed == [request.id])
        let input = UserQuestion.answeredInput(request.toolInput, answers: ["Which?": ["A", "B"]])
        #expect(try await Self.reply(hook) == .allowWithInput(updatedInput: input))
    }

    @Test("An elicitation answer needs an elicitation card")
    func elicitationAnswer() async throws {
        let rig = try Rig()
        defer { rig.tearDown() }
        let plain = try await rig.request(Self.bash())
        defer { close(plain.hook) }
        rig.inbox.answerElicitation(plain.request, .decline)
        #expect(rig.inbox.queue.count == 1 && rig.closed.isEmpty)

        let form = try await rig.request(Self.elicitation)
        defer { close(form.hook) }
        rig.inbox.answerElicitation(form.request, .decline)
        #expect(rig.closed == [form.request.id])
        #expect(try await Self.reply(form.hook) == .answerElicitation(.decline))
    }

    @Test("Send to Terminal hands the request back")
    func sendToTerminal() async throws {
        let rig = try Rig()
        defer { rig.tearDown() }
        let (hook, request) = try await rig.request(Self.bash())
        defer { close(hook) }
        #expect(rig.inbox.sendToTerminal(request))
        #expect(rig.closed == [request.id])
        #expect(try await Self.reply(hook) == .passthrough)
    }

    @Test("A hook that goes away takes its card with it")
    func hookGone() async throws {
        let rig = try Rig()
        defer { rig.tearDown() }
        let (hook, request) = try await rig.request(Self.bash())
        close(hook)
        #expect(await Self.eventually { rig.inbox.queue.isEmpty })
        #expect(rig.closed == [request.id])
    }

    @Test("A tool that ended closes its request's hook unanswered")
    func toolEnded() async throws {
        let rig = try Rig()
        defer { rig.tearDown() }
        let (hook, request) = try await rig.request(Self.bash())
        defer { close(hook) }
        try await rig.post(Self.toolEnded)
        #expect(rig.inbox.queue.isEmpty)
        #expect(rig.closed == [request.id])
        #expect(try await Self.reply(hook) == nil)
    }

    @Test("Stepping aside sends every request to the terminal and clears the notices")
    func stepAside() async throws {
        let rig = try Rig()
        defer { rig.tearDown() }
        let first = try await rig.request(Self.bash("s1"))
        defer { close(first.hook) }
        let second = try await rig.request(Self.bash("s2"))
        defer { close(second.hook) }
        rig.inbox.record(try Self.finished("s3"))
        rig.inbox.record(try #require(Self.alert("s4")))
        rig.inbox.stepAside()
        #expect(rig.inbox.queue.isEmpty && rig.inbox.finished.items.isEmpty && rig.inbox.alerts.items.isEmpty)
        #expect(Set(rig.closed) == [first.request.id, second.request.id])
        #expect(try await Self.reply(first.hook) == .passthrough)
        #expect(try await Self.reply(second.hook) == .passthrough)
    }

    @Test("While not accepting, a request goes straight to the terminal")
    func notAccepting() async throws {
        let rig = try Rig()
        defer { rig.tearDown() }
        rig.accepting = false
        let hook = try rig.send(Self.bash())
        defer { close(hook) }
        #expect(try await Self.reply(hook) == .passthrough)
        #expect(rig.inbox.queue.isEmpty && rig.arrivals.first?.request == nil && rig.closed.isEmpty)
    }

    @Test("Beyond the cap a request goes to the terminal")
    func cap() async throws {
        let rig = try Rig()
        defer { rig.tearDown() }
        var hooks: [Int32] = []
        defer { for hook in hooks { close(hook) } }
        for index in 0..<NotchInbox.maxPendingRequests {
            hooks.append(try await rig.request(Self.bash("s\(index)", command: "c\(index)")).hook)
        }
        let over = try rig.send(Self.bash("over"))
        defer { close(over) }
        #expect(try await Self.reply(over) == .passthrough)
        #expect(rig.inbox.queue.count == NotchInbox.maxPendingRequests)
    }

    @Test("A sweep drops requests past their age, hook unanswered")
    func sweep() async throws {
        let rig = try Rig()
        defer { rig.tearDown() }
        let (hook, request) = try await rig.request(Self.bash())
        defer { close(hook) }
        rig.inbox.sweep(now: request.receivedAt.addingTimeInterval(NotchInbox.maxRequestAge - 1))
        #expect(rig.inbox.queue.count == 1 && rig.closed.isEmpty)
        rig.inbox.sweep(now: request.receivedAt.addingTimeInterval(NotchInbox.maxRequestAge + 1))
        #expect(rig.inbox.queue.isEmpty)
        #expect(rig.closed == [request.id])
        #expect(try await Self.reply(hook) == nil)
    }

    @Test("A card past its answer deadline is dropped if the relay did not close it")
    func answerDeadline() async throws {
        let rig = try Rig(arrivalTime: { Date.now.addingTimeInterval(-3600) })
        defer { rig.tearDown() }
        let (hook, request) = try await rig.request(Self.elicitation)
        defer { close(hook) }
        #expect(await Self.eventually { rig.inbox.queue.isEmpty })
        #expect(rig.closed == [request.id])
        #expect(try await Self.reply(hook) == nil)
    }

    private static func alert(_ session: String) -> SessionAlert? {
        SessionAlert(event: .stopFailure, payload: HookPayload(raw: event(.stopFailure, session: session).payload))
    }

    private static func finished(_ session: String = "s1") throws -> FinishedSession {
        try #require(FinishedSession(stopPayload: HookPayload(raw: event(.stop, session: session).payload)))
    }

    @Test("Activity in a session retires its notices and says which")
    func activityRetiresNotices() async throws {
        let rig = try Rig()
        defer { rig.tearDown() }
        let notice = try Self.finished()
        rig.inbox.record(notice)
        rig.inbox.record(try #require(Self.alert("s1")))

        try await rig.post(Self.event(.subagentStart))
        #expect(rig.inbox.finished.items.count == 1 && rig.inbox.alerts.items.count == 1)
        #expect(rig.arrivals.last?.retiredFinished == nil && rig.arrivals.last?.retiredAlert == nil)

        try await rig.post(Self.event(.userPromptSubmit))
        #expect(rig.inbox.finished.items.isEmpty && rig.inbox.alerts.items.isEmpty)
        #expect(rig.arrivals.last?.retiredFinished == notice)
        #expect(rig.arrivals.last?.retiredAlert?.sessionID == "s1")
    }

    @Test("Notices go away when dismissed, cleared or expired")
    func noticesEnd() throws {
        let rig = try Rig()
        defer { rig.tearDown() }
        let notice = try Self.finished()
        let alert = try #require(Self.alert("s1"))
        rig.inbox.record(notice)
        rig.inbox.record(alert)
        rig.inbox.dismiss(notice)
        rig.inbox.dismiss(alert)
        #expect(rig.inbox.finished.items.isEmpty && rig.inbox.alerts.items.isEmpty)

        rig.inbox.record(notice)
        rig.inbox.clearFinished()
        #expect(rig.inbox.finished.items.isEmpty)

        rig.inbox.record(notice)
        rig.inbox.record(alert)
        rig.inbox.sweep(now: .now.addingTimeInterval(FinishedSessions.maxAge - 60))
        #expect(rig.inbox.finished.items.count == 1 && rig.inbox.alerts.items.count == 1)
        rig.inbox.sweep(now: .now.addingTimeInterval(FinishedSessions.maxAge + 60))
        #expect(rig.inbox.finished.items.isEmpty && rig.inbox.alerts.items.isEmpty)
    }

    @Test("The session's app is recorded on its request")
    func hostPID() async throws {
        let rig = try Rig()
        defer { rig.tearDown() }
        let (hook, request) = try await rig.request(Self.bash())
        defer { close(hook) }
        rig.inbox.setHostPID(42, of: request.id)
        #expect(rig.inbox.queue.request(id: request.id)?.hostPID == 42)
    }
}
