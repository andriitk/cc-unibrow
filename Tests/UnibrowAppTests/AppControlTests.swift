import Darwin
import Foundation
import Testing
@testable import UnibrowApp
import UnibrowCore

/// The socket between the `unibrow` command and the running app: a real server and a real client on a throwaway
/// path, and the app's side of each request with a fake app.
@Suite("unibrow: control socket", .serialized)
struct AppControlTests {
    private static func socketPath() -> String {
        "/tmp/unibrow-control-\(getpid())-\(UInt32.random(in: 0...UInt32.max)).sock"
    }

    @Test func aRequestTravelsToTheAppAndItsStatusComesBack() async throws {
        let path = Self.socketPath()
        let server = AppControlServer(path: path) { request in
            var status = AppControl.Status.running(pid: 9)
            status.startsAtLogin = request.enabled ?? false
            return .init(AppControl.Response(status: status))
        }
        try server.start()
        defer { server.stop() }
        let client = AppControlClient(path: path)
        let answer = try await Task.detached { try client.send(AppControl.Request(.autostart, enabled: true)) }.value
        #expect(answer.processID == 9)
        #expect(answer.startsAtLogin)
    }

    @Test func nothingListeningIsNotRunningAndStoppedRemovesTheSocket() async throws {
        let path = Self.socketPath()
        let client = AppControlClient(path: path)
        #expect(try client.statusIfRunning() == nil)

        let server = AppControlServer(path: path) { _ in .init(AppControl.Response(status: .running())) }
        try server.start()
        #expect(try await Task.detached { try client.statusIfRunning() }.value != nil)
        server.stop()
        #expect(!FileManager.default.fileExists(atPath: path))
        #expect(try client.statusIfRunning() == nil)
        server.stop() // idempotent
    }

    @Test func aSecondCopyDoesNotTakeALiveSocket() throws {
        let path = Self.socketPath()
        let first = AppControlServer(path: path) { _ in .init(AppControl.Response(status: .running())) }
        try first.start()
        defer { first.stop() }
        let second = AppControlServer(path: path) { _ in .init(AppControl.Response(status: .running())) }
        #expect(throws: AppControlServer.StartError.alreadyOwned) { try second.start() }
    }

    @Test func theAppsRefusalArrivesAsItsSentences() async throws {
        let path = Self.socketPath()
        let server = AppControlServer(path: path) { _ in
            .init(AppControl.Response(status: nil, problems: ["iCloud did not confirm the deletion."]))
        }
        try server.start()
        defer { server.stop() }
        let client = AppControlClient(path: path)
        let result = await Task.detached { () -> AppControlError? in
            do throws(AppControlError) {
                _ = try client.send(AppControl.Request(.uninstall))
                return nil
            } catch {
                return error
            }
        }.value
        #expect(result == .refused(["iCloud did not confirm the deletion."]))
    }

    @Test func anAnswerOfAnotherVersionIsNamedAsSuch() async throws {
        let path = Self.socketPath()
        let server = AppControlServer(path: path) { _ in .init(AppControl.Response(status: .running(), version: 99)) }
        try server.start()
        defer { server.stop() }
        let client = AppControlClient(path: path)
        let result = await Task.detached { () -> AppControlError? in
            do throws(AppControlError) {
                _ = try client.send(AppControl.Request(.status))
                return nil
            } catch {
                return error
            }
        }.value
        #expect(result == .versionMismatch(app: 99))
    }

    @Test func theSocketPathIsTheOverrideElseInTheAppsFolder() {
        let folder = URL(filePath: "/Users/someone/Library/Application Support/Unibrow", directoryHint: .isDirectory)
        #expect(
            AppControl.socketPath(environment: [:], supportDirectory: folder)
                == "/Users/someone/Library/Application Support/Unibrow/control.sock")
        #expect(
            AppControl.socketPath(environment: ["UNIBROW_CONTROL_SOCKET": "/tmp/x.sock"], supportDirectory: folder)
                == "/tmp/x.sock")
    }

    // MARK: - The app's side

    @MainActor
    final class FakeApp: AppControlActions {
        var controlStatus = AppControl.Status.running()
        var calls: [String] = []
        var uninstallAnswer = ExtensionRemoval.removed
        var requests: [UninstallRequest] = []

        func setStartsAtLogin(_ enabled: Bool) {
            calls.append("login \(enabled)")
            controlStatus.startsAtLogin = enabled
        }
        func refreshConnection() { calls.append("refresh") }
        func uninstall(_ request: UninstallRequest) async -> ExtensionRemoval {
            requests.append(request)
            calls.append("uninstall")
            return uninstallAnswer
        }
        func quitFromCommand() { calls.append("quit") }
    }

    @MainActor
    @Test func theAppAnswersFirstAndQuitsAfterTheAnswer() async {
        let app = FakeApp()
        let reply = await AppControlHandler.reply(to: AppControl.Request(.quit), actions: app)
        #expect(reply.response.status == app.controlStatus)
        #expect(app.calls.isEmpty)
        reply.afterReply?()
        #expect(app.calls == ["quit"])
    }

    @MainActor
    @Test func uninstallFromTheCommandMayNotAskAndPassesTheFlags() async {
        let app = FakeApp()
        let reply = await AppControlHandler.reply(to: AppControl.Request(.uninstall, flags: ["--leave-it"]), actions: app)
        #expect(app.requests == [UninstallRequest(mayAsk: false, flags: ["--leave-it"])])
        #expect(reply.response.problems == nil)
        reply.afterReply?()
        #expect(app.calls == ["uninstall", "quit"])
    }

    @MainActor
    @Test func aFailedOrCancelledUninstallIsRefusedAndTheAppKeepsRunning() async {
        let app = FakeApp()
        app.uninstallAnswer = .failed(["iCloud did not confirm the deletion"])
        let failed = await AppControlHandler.reply(to: AppControl.Request(.uninstall), actions: app)
        #expect(failed.response.problems == ["iCloud did not confirm the deletion."])
        #expect(failed.afterReply == nil)

        app.uninstallAnswer = .cancelled
        let cancelled = await AppControlHandler.reply(to: AppControl.Request(.uninstall), actions: app)
        #expect(cancelled.response.problems == ["Nothing was removed."])
        #expect(!app.calls.contains("quit"))
    }

    @MainActor
    @Test func autostartAndRefreshUseTheMenusActions() async {
        let app = FakeApp()
        let reply = await AppControlHandler.reply(to: AppControl.Request(.autostart, enabled: true), actions: app)
        #expect(reply.response.status?.startsAtLogin == true)
        _ = await AppControlHandler.reply(to: AppControl.Request(.autostart), actions: app)
        _ = await AppControlHandler.reply(to: AppControl.Request(.refresh), actions: app)
        #expect(app.calls == ["login true", "refresh"])
    }
}
