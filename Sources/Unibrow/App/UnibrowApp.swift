import AppKit
import SwiftUI
import UnibrowCore

/// `Unibrow connect | disconnect | status` do that one thing and exit, without
/// starting the app (scripts, Homebrew's uninstall). Anything else starts it.
@main
enum Launch {
    static func main() {
        if let result = ClaudeHooks.command(CommandLine.arguments, file: AppModel.claudeSettings) {
            FileHandle.standardError.write(Data((result.message + "\n").utf8))
            exit(result.code)
        }
        if CommandLine.arguments.count == 2, CommandLine.arguments[1] == "update" {
            Task { exit(await AppUpdater.runFromCommandLine()) }
            dispatchMain()
        }
        UnibrowApp.main()
    }
}

struct UnibrowApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent(model: delegate.model)
        } label: {
            MenuBarLabel(model: delegate.model)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var notch: NotchPanelController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A menu-bar utility: no Dock icon, no app switcher entry.
        NSApp.setActivationPolicy(.accessory)
        model.start()

        let notch = NotchPanelController(model: model)
        notch.show()
        self.notch = notch
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.stop()
    }
}
