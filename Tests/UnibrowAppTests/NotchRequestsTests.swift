import Foundation
import Testing
@testable import UnibrowApp
import UnibrowCore
import UnibrowNotchUI

/// The notch's AppKit-free parts: the card a hook message becomes, the decision a card's button sends, and the
/// subagent counts the cards show, fed the way `AppModel` feeds them.
@Suite("Notch requests")
struct NotchRequestsTests {
    private static let impact = ImpactNote(lines: ["Deletes 12 files in build/"])

    private static func bash(_ command: String, session: String = "s1", impact: ImpactNote? = nil) -> HookMessage {
        HookMessage(
            event: .permissionRequest,
            payload: .object([
                "session_id": .string(session), "tool_name": .string("Bash"), "cwd": .string("/tmp/repo/sub"),
                "tool_input": .object(["command": .string(command)]),
                "permission_suggestions": .array([.object(["type": .string("addRules")])]),
            ]),
            branch: "main", projectRoot: "/tmp/repo", impact: impact)
    }

    @Test("A permission request keeps the relay's branch, repository root and impact note")
    func permissionRequestCarriesSessionDetailsAndImpact() throws {
        let id = UUID()
        let request = try #require(Self.bash("rm -rf build", impact: Self.impact).pendingRequest(id: id))
        #expect(request.id == id)
        #expect(request.sessionID == "s1")
        #expect(request.toolName == "Bash")
        #expect(request.branch == "main")
        #expect(request.projectRoot == "/tmp/repo")
        #expect(request.impact == Self.impact)
        #expect(request.impact?.lines == ["Deletes 12 files in build/"])
    }

    @Test("A request without an impact note has none")
    func noImpactWithoutNote() throws {
        let request = try #require(Self.bash("ls").pendingRequest(id: UUID()))
        #expect(request.impact == nil)
    }

    @Test("An impact note survives the socket; a malformed one is dropped, never the request")
    func impactOnTheWire() throws {
        let framed = try WireProtocol.frame(Self.bash("rm -rf build", impact: Self.impact))
        let decoded = try WireProtocol.unframe(HookMessage.self, from: framed.dropLast())
        #expect(decoded.pendingRequest(id: UUID())?.impact == Self.impact)

        let malformed = Data(
            #"{"version":2,"event":"PermissionRequest","impact":{"lines":[]},"payload":{"session_id":"s1","tool_name":"Bash","tool_input":{"command":"ls"}}}"#
                .utf8)
        let message = try WireProtocol.unframe(HookMessage.self, from: malformed)
        let request = try #require(message.pendingRequest(id: UUID()))
        #expect(request.impact == nil)
    }

    @Test("An elicitation becomes an elicitation card with the session details")
    func elicitation() throws {
        let message = HookMessage(
            event: .elicitation,
            payload: .object([
                "session_id": .string("s1"), "cwd": .string("/tmp/repo"), "mcp_server_name": .string("github"),
                "message": .string("Pick one"), "mode": .string("url"), "url": .string("https://example.com/auth"),
            ]),
            branch: "dev", projectRoot: "/tmp/repo")
        let request = try #require(message.pendingRequest(id: UUID()))
        #expect(request.elicitation != nil)
        #expect(request.branch == "dev")
        #expect(request.impact == nil)
    }

    @Test(
        "Events that wait for no answer, and unreadable payloads, make no card",
        arguments: [HookEvent.subagentStart, .subagentStop, .postToolUse, .stop, .notification])
    func noCard(event: HookEvent) {
        let message = HookMessage(
            event: event, payload: .object(["session_id": .string("s1"), "tool_name": .string("Bash")]))
        #expect(message.pendingRequest(id: UUID()) == nil)
        let unreadable = HookMessage(event: .permissionRequest, payload: .object(["tool_name": .string("Bash")]))
        #expect(unreadable.pendingRequest(id: UUID()) == nil)
    }

    @Test("Card buttons map to decisions; Deny always stops the turn, rejecting a plan never does")
    func decisions() throws {
        let request = try #require(Self.bash("ls").pendingRequest(id: UUID()))
        #expect(Decision.notch(.allow, for: request) == .allow)
        #expect(
            Decision.notch(.allowAlways, for: request)
                == .allowAlways(updatedPermissions: [.object(["type": .string("addRules")])]))
        #expect(
            Decision.notch(.deny, for: request)
                == .deny(message: "Denied from Unibrow.", interrupt: true))

        let plan = try #require(
            HookMessage(
                event: .permissionRequest,
                payload: .object(["session_id": .string("s1"), "tool_name": .string("ExitPlanMode")])
            ).pendingRequest(id: UUID()))
        #expect(
            Decision.notch(.deny, for: plan)
                == .deny(message: "The user wants to keep planning. Ask what to change in the plan.", interrupt: false))
    }

    @Test("Subagent counts follow SubagentStart / SubagentStop per session, as AppModel feeds them")
    func subagentCounts() {
        func message(_ event: HookEvent, agent: String, type: String = "Explore", session: String = "s1") -> HookMessage
        {
            HookMessage(
                event: event,
                payload: .object([
                    "session_id": .string(session), "agent_id": .string(agent), "agent_type": .string(type),
                ]))
        }
        var subagents = RunningSubagents()
        // AppModel.handle: every message goes through `subagents.handle` first.
        for incoming in [
            message(.subagentStart, agent: "a1"), message(.subagentStart, agent: "a2", type: "Plan"),
            message(.subagentStart, agent: "b1", session: "s2"),
        ] {
            subagents.handle(incoming.event, payload: HookPayload(raw: incoming.payload))
        }
        #expect(subagents.count(sessionID: "s1") == 2)
        #expect(subagents.count(sessionID: "s2") == 1)
        #expect(subagents.badge(sessionID: "s1")?.text == "2 agents")

        let stop = message(.subagentStop, agent: "a1")
        subagents.handle(stop.event, payload: HookPayload(raw: stop.payload))
        #expect(subagents.count(sessionID: "s1") == 1)
        #expect(subagents.badge(sessionID: "s1")?.text == "1 agent")

        let end = HookMessage(event: .sessionEnd, payload: .object(["session_id": .string("s1")]))
        subagents.handle(end.event, payload: HookPayload(raw: end.payload))
        #expect(subagents.count(sessionID: "s1") == 0)
        #expect(subagents.badge(sessionID: "s1") == nil)
        #expect(subagents.count(sessionID: "s2") == 1)
    }
}
