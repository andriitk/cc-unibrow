import AppKit
import os
import SwiftUI
import UnibrowCore
public import UnibrowNotchUI

/// Starts the app. `Unibrow connect | disconnect | status | update | screen | version | help` do that one thing and
/// exit, without starting the app (scripts, Homebrew's uninstall). Another word prints the usage and exits with 64;
/// no argument, or one the system added (it starts with a dash), starts the app.
public enum UnibrowLaunch {
    /// `artwork`: the drawings the notch shows. `extension`: what another build adds (``AppExtension``); this
    /// repository's build has none. Never returns.
    @MainActor
    public static func main(artwork: NotchArtwork, extension: (any AppExtension)? = nil) -> Never {
        AppDelegate.artwork = artwork
        AppDelegate.appExtension = `extension`
        switch LaunchArguments.request(CommandLine.arguments) {
        case .proceed:
            break
        case .usage(let code):
            // Help that was asked for goes to the output, a mistake to the error stream.
            let text = Data((LaunchArguments.usage + "\n").utf8)
            (code == 0 ? FileHandle.standardOutput : FileHandle.standardError).write(text)
            exit(code)
        case .version:
            print(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown")
            exit(0)
        }
        if ClaudeCommand.isVerb(CommandLine.arguments) {
            Task {
                let result = await ClaudeCommand.run(CommandLine.arguments, file: AppModel.claudeSettings) {
                    await ClaudePlugin.isClaudeFound(home: FileManager.default.homeDirectoryForCurrentUser)
                }
                FileHandle.standardError.write(Data(((result?.message ?? "") + "\n").utf8))
                exit(result?.code ?? 1)
            }
            dispatchMain()
        }
        if CommandLine.arguments.count == 2, CommandLine.arguments[1] == "screen" {
            // What the notch is drawn around on this Mac, for checking a model it was never tried on.
            let lines = NSScreen.screens.map { screen in
                "\(screen.localizedName): \(NotchGeometry(screen: screen).summary), "
                    + "safe area top \(String(format: "%g", Double(screen.safeAreaInsets.top))) pt, "
                    + "menu bar \(String(format: "%g", Double(screen.frame.maxY - screen.visibleFrame.maxY))) pt"
            }
            print(lines.isEmpty ? "No screen" : lines.joined(separator: "\n"))
            exit(0)
        }
        if CommandLine.arguments.count == 2, CommandLine.arguments[1] == "update" {
            Task { exit(await AppUpdater.runFromCommandLine()) }
            dispatchMain()
        }
        // Before the app's model touches its folder (the activity file, the relay link, the socket).
        let folderLog = Logger(subsystem: "dev.andriitk.unibrow", category: "folder")
        let move = SupportFolderMove.run()
        if move != .nothing && move != .alreadyMoved {
            folderLog.notice("Support folder move: \(String(describing: move), privacy: .public)")
        }
        let tidy = SupportFolderMove.tidy(settingsFile: AppModel.claudeSettings)
        if tidy != .nothing { folderLog.notice("Old folder name: \(String(describing: tidy), privacy: .public)") }
        UnibrowApp.main()
        exit(0)
    }
}

struct UnibrowApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // An accessory app with no windows at launch; Settings is never shown
        // (no app menu in the menu bar). The menu bar item is `StatusMenu`.
        Settings { EmptyView() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Set by ``UnibrowLaunch/main(artwork:extension:)`` before the app starts.
    static var artwork: NotchArtwork = .claudeCodeGlyph
    static var appExtension: (any AppExtension)?

    // Every argument is spelled out: Swift 6.1 (Xcode 16.4) crashes on a main-actor default argument in a stored
    // property's initial value.
    let model = AppModel(
        server: ApprovalServer(), defaults: .standard, extension: AppDelegate.appExtension, dialogs: .shared)
    private var notch: NotchPanelController?
    private var statusMenu: StatusMenu?
    private var isTerminating = false
    private var hasStopped = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A menu-bar utility: no Dock icon, no app switcher entry.
        NSApp.setActivationPolicy(.accessory)
        model.start()

        let notch = NotchPanelController(model: model, artwork: Self.artwork)
        notch.show()
        self.notch = notch
        statusMenu = StatusMenu(model: model)
    }

    /// Without an extension the app stops at once. An extension may need time to stop (work it runs must not outlive
    /// the app), so quitting waits for ``AppModel/stopAll()``.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Already stopped (Uninstall stops everything before it quits): nothing to wait for. Answering
        // `.terminateLater` then would wait for a reply from a task that a nested run loop may never run.
        if hasStopped || model.hasStoppedEverything || model.appExtension == nil {
            if !hasStopped { model.stop() }
            return .terminateNow
        }
        guard !isTerminating else { return .terminateLater }
        isTerminating = true
        Task {
            await model.stopAll()
            hasStopped = true
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
