import AppKit
import Observation
import SwiftUI
import UnibrowCore

/// The menu bar item and its menu, in AppKit: SwiftUI's `MenuBarExtra` menu
/// cannot hold a custom view, and the sound row and the activity grid are.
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
        /// The activity grid (``ActivityGridView``).
        case activity
        /// "Update to <version>" with an orange dot: a newer release is known.
        case update(version: String, isEnabled: Bool)
        /// An entry of the first section (``MenuSection``).
        case entry(MenuEntry)
        case separator
    }

    /// What a clicked item does.
    enum Action: Hashable {
        case pause, playSound, showFinished, windowFocus, launchAtLogin
        case connectClaude, disconnectClaude
        case section(String)
        case uninstall, checkForUpdates, installUpdate, about, quit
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
    /// The grid: one long-lived hosting view that redraws when the totals or the day change.
    private let activityItem = NSMenuItem()
    private let activityView = NSHostingView(rootView: ActivityGridView(grid: nil))
    /// The day the grid was built for (a new day shifts it even without new activity).
    private var gridDay: ActivityDay?
    private var gridSnapshot: ActivitySnapshot?
    /// Half a year: it fits the menu's width at 9 pt squares.
    static let weeks = 26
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
        activityItem.view = activityView
        updateButton()
        observeActivity()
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
            var name = model.isPaused ? "Unibrow, paused" : "Unibrow"
            if model.availableUpdate != nil { name += ", update available" }
            button.setAccessibilityLabel(pending == 0 ? name : "\(name), \(pending) pending")
        } onChange: { [weak self] in
            Task { @MainActor in self?.updateButton() }
        }
    }

    private func applyGlyph(to button: NSStatusBarButton) {
        let mood: MenuBarIcon.Mood = model.isPaused ? .paused : (isWinking ? .winking : .watching)
        let glyph = MenuBarIcon.image(mood, updateAvailable: model.availableUpdate != nil)
        button.image = model.appExtension?.decorate(glyph: glyph) ?? glyph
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
        // What was typed since the last look is counted now; the grid redraws when the count ends.
        model.refreshActivity()
        // A Mac that got Claude Code since the last look: the menu offers Connect as soon as the check ends.
        model.checkClaude()
        renderGrid()
        watchWhileOpen(opening)
    }

    func menuDidClose(_ menu: NSMenu) {
        isOpen = false
        model.offerSetupAfterMenu()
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

    /// One watch for the whole app run: every new snapshot redraws the grid, open or not.
    private func observeActivity() {
        withObservationTracking {
            renderGrid()
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeActivity() }
        }
    }

    /// The grid follows the totals and the day (opening the menu checks the day); rebuilt only when one changed.
    private func renderGrid() {
        let snapshot = model.activity
        let calendar = Calendar.autoupdatingCurrent
        let now = Date()
        let today = ActivityDay(now, calendar: calendar)
        guard snapshot != gridSnapshot || today != gridDay || activityView.frame.isEmpty else { return }
        gridSnapshot = snapshot
        gridDay = today
        let grid = snapshot.map { ActivityGrid(snapshot: $0, now: now, calendar: calendar, weeks: Self.weeks) }
        activityView.rootView = ActivityGridView(grid: grid)
        activityView.frame = NSRect(origin: .zero, size: activityView.fittingSize)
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
        /// The newer release's version, once the daily check or the menu found one.
        var availableVersion: String? = nil
        /// The first section: an extension's, or "Coming Soon".
        var section: MenuSection = .comingSoon
        /// The extension's line under the version.
        var buildNote: String? = nil

        /// How the app is connected to Claude Code, as far as the menu cares.
        enum Claude: Equatable {
            /// Hooks already arrive another way, or it is not known yet: nothing to offer.
            case nothingToOffer
            /// The app's own hooks are in Claude Code's settings.
            case connectedByApp
            case notConnected
            /// The `claude` command is not on this Mac: nothing to connect to.
            case claudeNotFound
        }

        enum Update: Equatable {
            case idle, checking, updating
        }
    }

    /// The menu for `state`, top to bottom.
    static func items(for state: MenuState) -> [Item] {
        var items: [Item] = [.header(state.section.title)]
        items += state.section.entries.map(Item.entry)
        items += [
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
        case .claudeNotFound:
            items.append(.text("⚠︎ Claude Code was not found on this Mac"))
            items.append(.text("Unibrow needs Claude Code to work"))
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
            .header("Activity"),
            .activity,
            .separator,
            .button(
                .uninstall, title: "Uninstall Unibrow…",
                help: "Disconnects from Claude Code, removes Unibrow's data and moves the app to the Trash."),
            .separator,
        ]
        // Which build is running, so you can tell whether an update arrived.
        if let version = state.version { items.append(.text("Unibrow \(version)")) }
        if let note = state.buildNote { items.append(.text(note)) }
        if let available = state.availableVersion, state.update != .updating {
            // Replaces Check for Updates: there is nothing left to check.
            items.append(.update(version: available, isEnabled: state.update == .idle))
        } else {
            let updateTitle = switch state.update {
            case .idle: "Check for Updates…"
            case .checking: "Checking for Updates…"
            case .updating: "Updating…"
            }
            items.append(
                .button(.checkForUpdates, title: updateTitle, isEnabled: state.update == .idle && state.version != nil))
        }
        items += [
            .button(.about, title: "About Unibrow"),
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
        case .activity:
            return activityItem
        case .update(let version, let isEnabled):
            let entry = actionItem(.installUpdate, title: "Update to \(version)")
            entry.attributedTitle = Self.updateTitle(version)
            entry.toolTip = "Unibrow \(version) is out. Downloads it, checks its signature and restarts Unibrow."
            entry.isEnabled = isEnabled
            return entry
        case .entry(let entry):
            return makeEntry(entry)
        case .separator:
            return .separator()
        }
    }

    private func makeEntry(_ entry: MenuEntry) -> NSMenuItem {
        switch entry {
        case .text(let title):
            return makeItem(.text(title))
        case .note(let title, let symbol, let badge):
            let item = NSMenuItem(title: "\(title) (\(badge))", action: nil, keyEquivalent: "")
            item.isEnabled = false
            let view = NSHostingView(rootView: MenuNoteRow(title: title, symbol: symbol, badge: badge))
            view.frame = NSRect(origin: .zero, size: view.fittingSize)
            view.autoresizingMask = [.width]
            item.view = view
            return item
        case .status(let title, let symbol, let isOn):
            return Self.statusItem(title: title, symbol: symbol, isOn: isOn)
        case .button(let id, let title, let help, let isEnabled):
            return makeItem(.button(.section(id), title: title, help: help, isEnabled: isEnabled))
        case .toggle(let id, let title, let isOn, let help):
            return makeItem(.toggle(.section(id), title: title, isOn: isOn, help: help))
        case .submenu(let title, let entries):
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let submenu = NSMenu(title: title)
            submenu.autoenablesItems = false
            for entry in entries { submenu.addItem(makeEntry(entry)) }
            item.submenu = submenu
            return item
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
        case .section(let id): model.appExtension?.perform(id)
        case .uninstall: confirmUninstall()
        case .checkForUpdates: model.checkForUpdates()
        case .installUpdate: model.installAvailableUpdate()
        case .about: NSWorkspace.shared.open(Self.website)
        case .quit: NSApp.terminate(nil)
        }
    }

    private func confirmUninstall() {
        let dialog = AppDialogs.confirmUninstall(
            oldPlugin: model.pluginStatus == .installed, homebrew: Self.isInstalledByHomebrew)
        model.dialogs.show(dialog, id: AppDialogs.ID.uninstall) { [model] choice in
            guard choice == .primary else { return }
            Task {
                switch await model.uninstall() {
                case .removed:
                    await model.quit()
                case .cancelled:
                    // The person said no in a question of the extension: nothing to report.
                    break
                case .failed(let problems):
                    model.dialogs.show(AppDialogs.uninstallProblems(problems), id: AppDialogs.ID.uninstall)
                }
            }
        }
    }

    /// "Update to <version> ●": the menu's own font and colour, the dot in the menu bar glyph's orange.
    static func updateTitle(_ version: String) -> NSAttributedString {
        let font = NSFont.menuFont(ofSize: 0)
        let title = NSMutableAttributedString(string: "Update to \(version) ", attributes: [.font: font])
        title.append(
            NSAttributedString(
                string: "●",
                attributes: [
                    .font: NSFont.systemFont(ofSize: font.pointSize * 0.7),
                    .foregroundColor: MenuBarIcon.updateDotColor,
                    .baselineOffset: font.pointSize * 0.12,
                ]))
        return title
    }

    /// The item of ``MenuEntry/status(title:symbol:isOn:)``: a line that is not a command, with its symbol always
    /// shown and, while on, a green dot after the title.
    static func statusItem(title: String, symbol: String, isOn: Bool) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        // macOS 27 hides a menu item's image unless asked (`.automatic` typically hides): the symbol is the line's
        // point, so it always shows. The property is in the macOS 27 SDK, which comes with Swift 6.4; an older
        // toolchain (CI) builds without it.
        #if compiler(>=6.4)
            if #available(macOS 27, *) { item.preferredImageVisibility = .visible }
        #endif
        guard isOn else { return item }
        let font = NSFont.menuFont(ofSize: 0)
        let dotted = NSMutableAttributedString(
            string: "\(title) ", attributes: [.font: font, .foregroundColor: NSColor.disabledControlTextColor])
        dotted.append(
            NSAttributedString(
                string: "●",
                attributes: [
                    .font: NSFont.systemFont(ofSize: font.pointSize * 0.7),
                    .foregroundColor: statusDotColor,
                    .baselineOffset: font.pointSize * 0.12,
                ]))
        item.attributedTitle = dotted
        return item
    }

    /// The green of a status line's dot.
    static let statusDotColor = NSColor.systemGreen

    /// Homebrew keeps a cask's record in its Caskroom (Apple silicon and Intel prefixes).
    private static var isInstalledByHomebrew: Bool {
        ["/opt/homebrew/Caskroom/unibrow", "/usr/local/Caskroom/unibrow"]
            .contains { FileManager.default.fileExists(atPath: $0) }
    }

    /// Nil when running unbundled (`swift run`), which has no Info.plist version.
    static let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

    static let website = URL(string: "https://getunibrow.app/")!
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
        let claude = ClaudeSetup.menu(status: model.pluginStatus, hooksConnected: model.hooksConnected)
        self.init(
            isPaused: model.isPaused, pending: model.queue.count, problems: problems, claude: claude,
            playsSound: model.playsSound, sound: model.sound,
            showsFinishedSessions: model.showsFinishedSessions, windowFocusEnabled: model.windowFocusEnabled,
            launchAtLogin: launchAtLogin, version: version,
            update: model.isUpdating ? .updating : (model.isCheckingForUpdates ? .checking : .idle),
            availableVersion: model.availableUpdate?.version,
            section: model.appExtension.section, buildNote: model.appExtension?.buildNote)
    }
}

/// An `Action` in a menu item's `representedObject` (an Objective-C object).
private final class ActionBox: NSObject {
    let action: StatusMenu.Action
    init(_ action: StatusMenu.Action) { self.action = action }
}
