import AppKit
import Observation
import SwiftUI

/// The menu bar item and its menu, in AppKit: SwiftUI's `MenuBarExtra` menu
/// cannot hold a custom view, and the sound row is one.
///
/// The menu is described as a list of ``Item`` values and rebuilt only when
/// that list changes; it is watched with Observation while it is open, so a
/// status change shows at once.
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    /// One menu entry, as plain data (two builds compare equal when nothing changed).
    enum Item: Equatable {
        case header(String)
        case text(String)
        case toggle(Action, title: String, isOn: Bool, help: String? = nil)
        case button(Action, title: String, help: String? = nil, isEnabled: Bool = true, key: String = "")
        /// The sound choice under Play Sound (``SoundPickerRow``).
        case sounds(NotchSound)
        case separator
    }

    /// What a clicked item does.
    enum Action: Hashable {
        case pause, playSound, showFinished, windowFocus, launchAtLogin
        case connectClaude, disconnectClaude
        case connectPhone
        case checkForUpdates, about, copyInstallCommand, quit
    }

    private let model: AppModel
    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private var built: [Item] = []
    private var isOpen = false
    /// Counts menu openings: a watch started for an earlier opening stops instead of running beside the new one.
    private var opening = 0
    /// The sound row: one long-lived hosting view, given the current choice at each rebuild.
    private let soundItem = NSMenuItem()
    private let soundView = NSHostingView(rootView: SoundPickerRow(selected: .system, onPick: { _ in }))
    /// The glyph winks for a moment when the menu opens; this ends it.
    private var winkTask: Task<Void, Never>?
    private var isWinking = false
    static let winkDuration: Duration = .milliseconds(350)

    init(model: AppModel) {
        self.model = model
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        soundItem.view = soundView
        updateButton()
    }

    // MARK: Status item

    /// The glyph only: eyes closed while paused. No number beside it, the
    /// notch already shows pending requests; VoiceOver still hears the count.
    private func updateButton() {
        withObservationTracking {
            guard let button = statusItem.button else { return }
            applyGlyph(to: button)
            button.imagePosition = .imageOnly
            button.title = ""
            let pending = model.queue.count
            let name = model.isPaused ? "Unibrow, paused" : "Unibrow"
            button.setAccessibilityLabel(pending == 0 ? name : "\(name), \(pending) pending")
        } onChange: { [weak self] in
            Task { @MainActor in self?.updateButton() }
        }
    }

    private func applyGlyph(to button: NSStatusBarButton) {
        let mood: MenuBarIcon.Mood = model.isPaused ? .paused : (isWinking ? .winking : .watching)
        button.image = MenuBarIcon.image(mood)
    }

    /// One wink: the left eye closes for ``winkDuration``, then opens. Skipped
    /// while paused (the eyes are closed) and with Reduce Motion on.
    private func wink() {
        guard !model.isPaused, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let button = statusItem.button
        else { return }
        winkTask?.cancel()
        isWinking = true
        applyGlyph(to: button)
        winkTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.winkDuration)
            guard let self, !Task.isCancelled, let button = self.statusItem.button else { return }
            self.isWinking = false
            self.applyGlyph(to: button)
        }
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildIfChanged()
    }

    func menuWillOpen(_ menu: NSMenu) {
        wink()
        isOpen = true
        opening += 1
        watchWhileOpen(opening)
    }

    func menuDidClose(_ menu: NSMenu) {
        isOpen = false
    }

    /// Re-reads the state the menu shows whenever it changes, while this opening of the menu lasts.
    private func watchWhileOpen(_ current: Int) {
        guard isOpen, current == opening else { return }
        withObservationTracking {
            _ = items()
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.isOpen, current == self.opening else { return }
                self.rebuildIfChanged()
                self.watchWhileOpen(current)
            }
        }
    }

    private func rebuildIfChanged() {
        let items = items()
        guard items != built else { return }
        built = items
        menu.removeAllItems()
        for item in items { menu.addItem(makeItem(item)) }
    }

    // MARK: Items

    private func items() -> [Item] {
        Self.items(for: MenuState(model: model, launchAtLogin: LoginItem.isEnabled, version: Self.appVersion))
    }

    /// Everything the menu shows, read once.
    struct MenuState: Equatable {
        var isPaused: Bool
        var pending: Int
        var problems: [String]
        var claude: Claude
        var playsSound: Bool
        var sound: NotchSound
        var showsFinishedSessions: Bool
        var windowFocusEnabled: Bool
        var launchAtLogin: Bool
        var version: String?
        var update: Update

        /// How the app is connected to Claude Code, as far as the menu cares.
        enum Claude: Equatable {
            /// Connected by the plugin, or not known yet: nothing to offer.
            case nothingToOffer
            /// The app's own hooks are in Claude Code's settings.
            case connectedByApp
            case notConnected
        }

        enum Update: Equatable {
            case idle, checking, updating
        }
    }

    /// The menu for `state`, top to bottom.
    static func items(for state: MenuState) -> [Item] {
        var items: [Item] = [
            .header("Remote"),
            .button(.connectPhone, title: "Connect iPhone (Coming Soon)", isEnabled: false),
            .separator,
            .header("Notch"),
            .text(notchStatus(state)),
        ]
        items += state.problems.map { .text("⚠︎ \($0)") }
        switch state.claude {
        case .nothingToOffer: break
        case .connectedByApp:
            items.append(.button(.disconnectClaude, title: "Disconnect from Claude Code"))
        case .notConnected:
            items.append(.text("⚠︎ Not connected to Claude Code"))
            items.append(.button(.connectClaude, title: "Connect Claude Code"))
        }
        items += [
            .toggle(.pause, title: "Pause (ask in Terminal)", isOn: state.isPaused),
            .toggle(.playSound, title: "Play Sound", isOn: state.playsSound),
        ]
        if state.playsSound { items.append(.sounds(state.sound)) }
        items += [
            .toggle(
                .showFinished, title: "Show Finished Sessions", isOn: state.showsFinishedSessions,
                help: "A quiet notice when Claude ends a turn: green when the session is done, blue (Update) while background agents or tasks still run. Nothing to approve."),
            // The permission lives in System Settings, so both directions open it; the checkmark follows the system.
            .toggle(
                .windowFocus, title: "Exact Window Focus", isOn: state.windowFocusEnabled,
                help: "Raise the session's own window, not just its app. Needs Accessibility access."),
            .separator,
            .toggle(.launchAtLogin, title: "Launch at Login", isOn: state.launchAtLogin),
            .separator,
        ]
        // Which build is running, so you can tell whether an update arrived.
        if let version = state.version { items.append(.text("Unibrow \(version)")) }
        let updateTitle = switch state.update {
        case .idle: "Check for Updates…"
        case .checking: "Checking for Updates…"
        case .updating: "Updating…"
        }
        items += [
            .button(.checkForUpdates, title: updateTitle, isEnabled: state.update == .idle && state.version != nil),
            .button(.about, title: "About Unibrow"),
            .button(.copyInstallCommand, title: "Copy Install Command"),
            .button(.quit, title: "Quit Unibrow", key: "q"),
        ]
        return items
    }

    private static func notchStatus(_ state: MenuState) -> String {
        if state.isPaused { return "Paused" }
        switch state.pending {
        case 0: return "No pending approvals"
        case 1: return "1 pending approval"
        case let count: return "\(count) pending approvals"
        }
    }

    private func makeItem(_ item: Item) -> NSMenuItem {
        switch item {
        case .header(let title):
            return NSMenuItem.sectionHeader(title: title)
        case .text(let title):
            let entry = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            entry.isEnabled = false
            return entry
        case .toggle(let action, let title, let isOn, let help):
            let entry = actionItem(action, title: title)
            entry.state = isOn ? .on : .off
            entry.toolTip = help
            return entry
        case .button(let action, let title, let help, let isEnabled, let key):
            let entry = actionItem(action, title: title, key: key)
            entry.toolTip = help
            entry.isEnabled = isEnabled
            return entry
        case .sounds(let selected):
            soundView.rootView = SoundPickerRow(selected: selected) { [weak self] in self?.model.pick($0) }
            soundView.frame = NSRect(origin: .zero, size: soundView.fittingSize)
            return soundItem
        case .separator:
            return .separator()
        }
    }

    private func actionItem(_ action: Action, title: String, key: String = "") -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: #selector(runAction(_:)), keyEquivalent: key)
        entry.target = self
        entry.representedObject = ActionBox(action)
        if !key.isEmpty { entry.keyEquivalentModifierMask = .command }
        return entry
    }

    @objc private func runAction(_ sender: NSMenuItem) {
        guard let action = (sender.representedObject as? ActionBox)?.action else { return }
        switch action {
        case .pause: model.isPaused.toggle()
        case .playSound: model.playsSound.toggle()
        case .showFinished: model.showsFinishedSessions.toggle()
        case .windowFocus: model.toggleWindowFocus()
        case .launchAtLogin:
            LoginItem.setEnabled(!LoginItem.isEnabled)
            built = [] // the checkmark follows the system's answer at the next open
        case .connectClaude: model.connectClaude()
        case .disconnectClaude: model.disconnectClaude()
        case .connectPhone: break // announced, not here yet: the item is disabled
        case .checkForUpdates: model.checkForUpdates()
        case .about: NSWorkspace.shared.open(Self.website)
        case .copyInstallCommand:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(Self.installCommand, forType: .string)
        case .quit: NSApp.terminate(nil)
        }
    }

    /// Nil when running unbundled (`swift run`), which has no Info.plist version.
    static let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

    static let website = URL(string: "https://andriitk.github.io/unibrow/")!

    static let installCommand = "brew install --cask andriitk/unibrow/unibrow"
}

extension StatusMenu.MenuState {
    @MainActor
    init(model: AppModel, launchAtLogin: Bool, version: String?) {
        var problems: [String] = []
        if let error = model.serverError { problems.append(error) }
        switch model.hookStatus {
        case .linked: break
        case .relayMissing: problems.append("Hook relay not found next to the app")
        case .failed(let reason): problems.append("Cannot link hook relay: \(reason)")
        }
        if let problem = model.connectionProblem { problems.append(problem) }
        let claude: Claude =
            if model.hooksConnected {
                .connectedByApp
            } else if model.pluginStatus != .installed, model.pluginStatus != .unknown {
                .notConnected
            } else {
                .nothingToOffer
            }
        self.init(
            isPaused: model.isPaused, pending: model.queue.count, problems: problems, claude: claude,
            playsSound: model.playsSound, sound: model.sound,
            showsFinishedSessions: model.showsFinishedSessions, windowFocusEnabled: model.windowFocusEnabled,
            launchAtLogin: launchAtLogin, version: version,
            update: model.isUpdating ? .updating : (model.isCheckingForUpdates ? .checking : .idle))
    }
}

/// An `Action` in a menu item's `representedObject` (an Objective-C object).
private final class ActionBox: NSObject {
    let action: StatusMenu.Action
    init(_ action: StatusMenu.Action) { self.action = action }
}
