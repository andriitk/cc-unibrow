import AppKit
import Foundation
import UnibrowCore

/// What the `unibrow` command may ask of the running app. ``AppModel`` is the one in the product; a test passes
/// its own.
@MainActor
protocol AppControlActions: AnyObject {
    var controlStatus: AppControl.Status { get }
    /// The system login item; what it is afterwards is read from ``controlStatus``.
    func setStartsAtLogin(_ enabled: Bool)
    /// Claude Code's settings changed under the app.
    func refreshConnection()
    func uninstall(_ request: UninstallRequest) async -> ExtensionRemoval
    /// Quits the way the menu does: everything the app runs is stopped first.
    func quitFromCommand()
}

/// One request of the `unibrow` command, answered with the app's own actions: the same ones the menu calls, so
/// the terminal and the menu cannot do different things.
enum AppControlHandler {
    @MainActor
    static func reply(to request: AppControl.Request, actions: (any AppControlActions)?) async -> AppControlServer.Reply {
        guard let actions else {
            return .init(AppControl.Response(status: nil, problems: ["Unibrow is quitting."]))
        }
        switch request.command {
        case .status:
            return .init(AppControl.Response(status: actions.controlStatus))
        case .refresh:
            actions.refreshConnection()
            return .init(AppControl.Response(status: actions.controlStatus))
        case .autostart:
            if let enabled = request.enabled { actions.setStartsAtLogin(enabled) }
            return .init(AppControl.Response(status: actions.controlStatus))
        case .quit:
            return .init(AppControl.Response(status: actions.controlStatus)) { [weak actions] in actions?.quitFromCommand() }
        case .uninstall:
            // Nobody may be at a screen: the extension is told not to ask.
            let outcome = await actions.uninstall(UninstallRequest(mayAsk: false, flags: Set(request.flags ?? [])))
            switch outcome {
            case .removed:
                return .init(AppControl.Response(status: actions.controlStatus)) { [weak actions] in actions?.quitFromCommand() }
            case .cancelled:
                return .init(AppControl.Response(status: nil, problems: ["Nothing was removed."]))
            case .failed(let problems):
                let sentences = problems.map { $0.hasSuffix(".") ? $0 : $0 + "." }
                return .init(
                    AppControl.Response(
                        status: nil, problems: sentences.isEmpty ? ["Unibrow could not be removed."] : sentences))
            }
        }
    }
}

extension AppModel: AppControlActions {
    var controlStatus: AppControl.Status {
        AppControl.Status(
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            processID: ProcessInfo.processInfo.processIdentifier,
            bundlePath: Bundle.main.bundleURL.pathExtension == "app"
                ? Bundle.main.bundleURL.path(percentEncoded: false) : nil,
            startsAtLogin: LoginItem.isEnabled,
            hooksConnected: hooksConnected,
            availableUpdate: availableUpdate?.version,
            lastUpdateCheck: lastUpdateCheck,
            installsUpdates: appExtension?.installsUpdates ?? true,
            screens: NSScreen.screens.map(\.localizedName))
    }

    func setStartsAtLogin(_ enabled: Bool) {
        LoginItem.setEnabled(enabled)
    }

    func quitFromCommand() {
        Task { await quit() }
    }
}
