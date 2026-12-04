import AppKit
import os
import SwiftUI
public import UnibrowCore
public import UnibrowNotchUI

/// Starts the app, or runs one command of `unibrow` and exits without starting it (docs/CLI.md). No argument, or
/// one the system added (it starts with a dash), starts the app; a word that is no command prints how to get the
/// usage and exits with 64.
public enum UnibrowLaunch {
    /// `artwork`: the drawings the notch shows. `commandLine`: what another build adds to the `unibrow` command.
    /// `extension`: what it adds to the app (``AppExtension``), made only when the app starts, never for a command.
    /// This repository's build passes neither. Never returns.
    @MainActor
    public static func main(
        artwork: NotchArtwork, commandLine: CommandLineExtension = .none,
        extension makeExtension: @MainActor () -> (any AppExtension)? = { nil }
    ) -> Never {
        switch CommandLineArguments.request(CommandLine.arguments, extension: commandLine) {
        case .startApp:
            break
        case .help:
            print(CommandLineArguments.usage(extension: commandLine))
            exit(ExitCode.success)
        case .version:
            print(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown")
            exit(ExitCode.success)
        case .mistake(let sentence):
            FileHandle.standardError.write(Data("✗ \(sentence)\n  Run `unibrow help` for the commands.\n".utf8))
            exit(ExitCode.usage)
        case .run(let command, let quiet):
            let context = CommandContext.standard(quiet: quiet, added: commandLine)
            // Ctrl-C is how following the log ends: `log` gets the signal with this process.
            if case .logs = command {} else { CommandSignals.install(context.console, context.interrupts) }
            Task.detached { exit(await Commands.run(command, in: context)) }
            dispatchMain()
        case .extra(let name, let arguments, let quiet):
            let context = CommandContext.standard(quiet: quiet, added: commandLine)
            CommandSignals.install(context.console, context.interrupts)
            guard let extra = commandLine.commands.first(where: { $0.name == name }) else { exit(ExitCode.usage) }
            let run = ExtraCommand.Context(
                arguments: arguments, console: context.console, interrupts: context.interrupts,
                environment: context.environment, appBundle: context.bundle.url)
            // Off the main thread: an added command may block while it waits.
            Task.detached { exit(extra.run(run)) }
            dispatchMain()
        }
        AppDelegate.artwork = artwork
        AppDelegate.appExtension = makeExtension()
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

/// Ctrl-C, a closed terminal or `kill` while a command runs: the command leaves a consistent state
/// (``CommandInterrupts``), says what was not done, and exits with 130. Dispatch signal sources are the API for
/// handling a signal outside a signal handler's restrictions.
enum CommandSignals {
    nonisolated(unsafe) private static var sources: [any DispatchSourceSignal] = []
    private static let queue = DispatchQueue(label: "dev.andriitk.unibrow.signals")

    static func install(_ console: Console, _ interrupts: CommandInterrupts) {
        sources = [SIGINT, SIGTERM, SIGHUP].map { number in
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: queue)
            source.setEventHandler {
                console.problem(interrupted(interrupts.fire()))
                exit(ExitCode.interrupted)
            }
            source.resume()
            return source
        }
    }

    /// The line Ctrl-C prints: what the command says was not done, or that it had not finished.
    static func interrupted(_ note: String?) -> String {
        "Interrupted. " + (note ?? "The command did not finish.")
    }
}

/// What the notch is drawn around on each screen (`unibrow screen`).
enum ScreenReport {
    @MainActor
    static func lines() -> [String] {
        NSScreen.screens.map { screen in
            "\(screen.localizedName): \(NotchGeometry(screen: screen).summary), "
                + "safe area top \(String(format: "%g", Double(screen.safeAreaInsets.top))) pt, "
                + "menu bar \(String(format: "%g", Double(screen.frame.maxY - screen.visibleFrame.maxY))) pt"
        }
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
    /// Set by ``UnibrowLaunch/main(artwork:commandLine:extension:)`` before the app starts.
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
