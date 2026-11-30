import AppKit
import SwiftUI
import UnibrowCore

/// `Unibrow connect | disconnect | status | update | screen` do that one thing and exit, without
/// starting the app (scripts, Homebrew's uninstall). Anything else starts it.
@main
enum Launch {
    static func main() {
        if let result = ClaudeHooks.command(CommandLine.arguments, file: AppModel.claudeSettings) {
            FileHandle.standardError.write(Data((result.message + "\n").utf8))
            exit(result.code)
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
        UnibrowApp.main()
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
    let model = AppModel()
    private var notch: NotchPanelController?
    private var statusMenu: StatusMenu?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A menu-bar utility: no Dock icon, no app switcher entry.
        NSApp.setActivationPolicy(.accessory)
        model.start()

        let notch = NotchPanelController(model: model)
        notch.show()
        self.notch = notch
        statusMenu = StatusMenu(model: model)
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.stop()
    }
}
