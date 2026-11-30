import Darwin
import Foundation
import Testing
@testable import UnibrowApp
import UnibrowCore
import UnibrowNotchUI

/// A mirror sees every request and notice, its answer counts only when it is first, and what it shows on the notch
/// ends the way the mirror is told. Through the real socket, as in ``NotchInboxTests``.
@MainActor
@Suite("Notch mirror", .serialized)
struct NotchMirrorTests {
    @MainActor
    final class FakeMirror: NotchMirror {
        var notch: (any NotchMirrorEndpoint)?
        var opened: [(request: PendingRequest, deliver: @MainActor (Decision) -> Bool)] = []
        var closed: [(UUID, MirrorClose)] = []
        var notices: [FinishedSession] = []
        var alerts: [SessionAlert] = []
        var retired: [(String, Set<NoticeKind>)] = []
        var retiredAllCount = 0
        var answers: [(UUID, MirrorAnswer)] = []

        func connect(_ notch: any NotchMirrorEndpoint) { self.notch = notch }
        func opened(_ request: PendingRequest, deliver: @escaping @MainActor (Decision) -> Bool) {
            opened.append((request, deliver))
        }
        func closed(_ id: UUID, _ how: MirrorClose) { closed.append((id, how)) }
        func recorded(_ notice: FinishedSession) { notices.append(notice) }
        func recorded(_ alert: SessionAlert) { alerts.append(alert) }
        func retired(sessionID: String, kinds: Set<NoticeKind>) { retired.append((sessionID, kinds)) }
        func retiredAll() { retiredAllCount += 1 }
        func answered(_ id: UUID, _ answer: MirrorAnswer) { answers.append((id, answer)) }
    }

    typealias Rig = NotchInboxTests.Rig

    private static func rig() throws -> (Rig, FakeMirror) {
        let rig = try Rig()
        let mirror = FakeMirror()
        rig.inbox.connect(mirror)
        return (rig, mirror)
    }

    private static func shown(_ session: String = "m1") -> PendingRequest {
        PendingRequest(
            id: UUID(), sessionID: session, cwd: "/tmp/repo", toolName: "Bash",
            toolInput: .object(["command": .string("ls")]), receivedAt: .now)
    }

    @Test("Connecting hands the mirror the notch, with Pause and the finished setting")
    func connect() throws {
        let (rig, mirror) = try Self.rig()
        defer { rig.tearDown() }
        var accepting = true
        rig.inbox.acceptsRequests = { accepting }
        rig.inbox.showsFinishedSetting = { false }
        let notch = try #require(mirror.notch)
        #expect(notch.isAccepting && !notch.showsFinished)
        accepting = false
        #expect(!notch.isAccepting)
    }

    @Test("The mirror's answer reaches the hook when it is first")
    func mirrorWins() async throws {
        let (rig, mirror) = try Self.rig()
        defer { rig.tearDown() }
        let (hook, request) = try await rig.request(NotchInboxTests.bash())
        let opened = try #require(mirror.opened.first)
        #expect(opened.request.id == request.id)

        #expect(opened.deliver(.allow))
        #expect(try await NotchInboxTests.reply(hook) == .allow)
        #expect(rig.inbox.queue.isEmpty)
        // Its own answer is not reported back to it.
        #expect(mirror.closed.isEmpty)
        #expect(!opened.deliver(.deny(message: "late", interrupt: true)))
        close(hook)
    }

    @Test("An answer on the notch wins over the mirror and tells it how the request ended")
    func notchWins() async throws {
        let (rig, mirror) = try Self.rig()
        defer { rig.tearDown() }
        let (hook, request) = try await rig.request(NotchInboxTests.bash())
        rig.inbox.decide(request, .deny)
        #expect(try await NotchInboxTests.reply(hook) == .deny(message: "Denied from Unibrow.", interrupt: true))
        #expect(mirror.closed.map(\.0) == [request.id] && mirror.closed.map(\.1) == [.denied])
        #expect(try #require(mirror.opened.first).deliver(.allow) == false)
        close(hook)
    }

    @Test("Every other way a request ends is reported with its reason")
    func reasons() async throws {
        let (rig, mirror) = try Self.rig()
        defer { rig.tearDown() }
        let (gone, _) = try await rig.request(NotchInboxTests.bash())
        close(gone)
        #expect(await NotchInboxTests.eventually { mirror.closed.last?.1 == .hookGone })

        let (back, sent) = try await rig.request(NotchInboxTests.bash())
        rig.inbox.sendToTerminal(sent)
        #expect(try await NotchInboxTests.reply(back) == .passthrough)
        #expect(mirror.closed.last?.1 == .withdrawn)
        close(back)

        let (asked, question) = try await rig.request(NotchInboxTests.bash())
        rig.inbox.decide(question, .allow)
        #expect(try await NotchInboxTests.reply(asked) == .allow)
        #expect(mirror.closed.last?.1 == .approved)
        close(asked)
    }

    @Test("Notices go to the mirror, and so does what retires them")
    func notices() async throws {
        let (rig, mirror) = try Self.rig()
        defer { rig.tearDown() }
        let notice = try #require(
            FinishedSession(stopPayload: HookPayload(raw: NotchInboxTests.event(.stop).payload)))
        rig.inbox.record(notice)
        #expect(mirror.notices == [notice])

        try await rig.post(NotchInboxTests.event(.userPromptSubmit))
        let retired = try #require(mirror.retired.last)
        #expect(retired.0 == "s1" && retired.1.contains(.finished))

        rig.inbox.record(notice)
        rig.inbox.dismiss(notice)
        #expect(mirror.retired.last.map { $0.0 == "s1" && $0.1 == [.finished] } == true)

        rig.inbox.stepAside()
        #expect(mirror.retiredAllCount == 1)
    }

    @Test("A dismissal in the mirror removes only the generation it saw")
    func dismissedElsewhere() throws {
        let (rig, mirror) = try Self.rig()
        defer { rig.tearDown() }
        var dismissedCalls = 0
        rig.inbox.onNoticeDismissedElsewhere = { dismissedCalls += 1 }
        let notice = try #require(
            FinishedSession(stopPayload: HookPayload(raw: NotchInboxTests.event(.stop).payload)))
        rig.inbox.record(notice)
        let notch = try #require(mirror.notch)

        notch.dismissed(sessionID: "s1", generation: NoticeKind.generation(of: notice.finishedAt) - 1)
        #expect(rig.inbox.finished.items.count == 1)
        notch.dismissed(sessionID: "s1", generation: NoticeKind.generation(of: notice.finishedAt))
        #expect(rig.inbox.finished.isEmpty)
        #expect(dismissedCalls == 2)
    }

    @Test("A request the mirror shows is answered back to the mirror, never to a hook")
    func shownRequests() throws {
        let (rig, mirror) = try Self.rig()
        defer { rig.tearDown() }
        var shown: [UUID] = []
        rig.inbox.onShownRequest = { shown.append($0.id) }
        let notch = try #require(mirror.notch)
        let request = Self.shown()

        notch.show(request)
        notch.show(request)  // the same id twice shows once
        #expect(rig.inbox.queue.count == 1 && shown == [request.id])
        // It has no terminal to go back to.
        #expect(!rig.inbox.sendToTerminal(request))

        rig.inbox.decide(request, .allow)
        #expect(rig.inbox.queue.isEmpty)
        #expect(mirror.answers.map(\.0) == [request.id] && mirror.answers.map(\.1) == [.approve])
        #expect(mirror.closed.isEmpty)

        let other = Self.shown()
        notch.show(other)
        notch.withdraw(other.id)
        #expect(rig.inbox.queue.isEmpty && mirror.answers.count == 1)
    }

    @Test("While paused, the mirror cannot show a request")
    func shownWhilePaused() throws {
        let (rig, mirror) = try Self.rig()
        defer { rig.tearDown() }
        rig.inbox.acceptsRequests = { false }
        try #require(mirror.notch).show(Self.shown())
        #expect(rig.inbox.queue.isEmpty)
    }

    @Test("Answered in the terminal closes the one request of the session, unanswered")
    func answeredInTerminal() async throws {
        let (rig, mirror) = try Self.rig()
        defer { rig.tearDown() }
        let (hook, _) = try await rig.request(NotchInboxTests.bash("s9"))
        let notch = try #require(mirror.notch)

        // Seen waiting before the request arrived: not this request's answer.
        notch.answeredInTerminal(sessionID: "s9", since: .distantPast)
        #expect(rig.inbox.queue.count == 1)

        notch.answeredInTerminal(sessionID: "S9", since: .now)
        #expect(rig.inbox.queue.isEmpty)
        #expect(try await NotchInboxTests.reply(hook) == nil)
        #expect(mirror.closed.last?.1 == .withdrawn)
        close(hook)
    }
}
