import AppKit
import Observation
import os
import UnibrowCore
import UnibrowNotchUI

/// The app's single source of truth: pending requests, user settings and the
/// bridge between the socket server and the UI.
@MainActor
@Observable
final class AppModel: NotchHost {
    private(set) var queue = ApprovalQueue()
    private(set) var serverError: String?
    private(set) var hookStatus: HookLinker.Status = .relayMissing
    private(set) var pluginStatus: ClaudePlugin.Status = .unknown
    private(set) var isCheckingForUpdates = false
    /// A newer release found by the daily check or by Check for Updates: the
    /// menu bar glyph shows an orange dot and the menu offers it.
    private(set) var availableUpdate: UpdateCheck.Release?
    /// A new version is being downloaded and put in place.
    private(set) var isUpdating = false
    /// The app's own hooks are in Claude Code's settings (connected without the plugin).
    private(set) var hooksConnected = false
    /// Why the last connect or disconnect did not work; shown in the menu.
    private(set) var connectionProblem: String?

    /// Claude Code's user settings on this Mac: the only place in the app
    /// that names the real file.
    static var claudeSettings: URL {
        ClaudeHooks.settingsFile(
            home: FileManager.default.homeDirectoryForCurrentUser, environment: ProcessInfo.processInfo.environment)
    }

    /// Hooks reach the app one way or the other.
    var isConnectedToClaude: Bool { hooksConnected || pluginStatus == .installed }

    /// Sessions that finished their turn: an FYI, nothing waits for the user.
    private(set) var finished = FinishedSessions()

    /// Sessions that need the user without a request to answer: the turn
    /// failed on an API error, or a background agent waits for input.
    private(set) var alerts = SessionAlerts()

    /// Subagents running per session. Shown as a count next to the session;
    /// never a reason to peek, sound or expand.
    private(set) var subagents = RunningSubagents()

    /// What briefly peeks out of the notch: a new request, an alert, or a
    /// session that just finished.
    private(set) var peek: NotchPeek?

    /// While paused, Unibrow steps aside: every request and elicitation goes
    /// straight to the terminal prompt and nothing shows in the notch, alerts
    /// and finished notices included.
    var isPaused: Bool {
        didSet {
            defaults.set(isPaused, forKey: Keys.paused)
            if isPaused { stepAside() }
        }
    }

    var playsSound: Bool {
        didSet { defaults.set(playsSound, forKey: Keys.playsSound) }
    }

    /// Which sound "Play Sound" plays; Tink (the system's) unless the user picked another.
    var sound: NotchSound {
        didSet { defaults.set(sound.rawValue, forKey: Keys.sound) }
    }

    @ObservationIgnored private let soundPlayer = NotchSoundPlayer()

    /// Day totals for the menu's activity grid; `nil` until the first count ends.
    private(set) var activity: ActivitySnapshot?

    /// Counts Claude Code's activity from its transcripts (`ActivityCounter`): the projects folder next to the
    /// settings file, the totals in the app's own folder.
    @ObservationIgnored private let activityCounter = ActivityCounter(
        projects: AppModel.claudeSettings.deletingLastPathComponent().appending(path: "projects"),
        configuration: ActivityConfiguration(file: Paths.supportDirectory().appending(path: "activity.json")))
    @ObservationIgnored private var activityTask: Task<Void, Never>?

    /// Counts what is new, off the main thread and at low priority; a count already running covers the request.
    func refreshActivity() {
        guard activityTask == nil else { return }
        activityTask = Task(priority: .utility) { [activityCounter] in
            let snapshot = await activityCounter.refresh()
            if let snapshot, snapshot != activity { activity = snapshot }
            activityTask = nil
        }
    }

    @ObservationIgnored private var isUninstalled = false

    /// **Uninstall Unibrow…**: stops serving requests, then removes the hooks, the app's folder and settings, the
    /// login item and the app (to the Trash). Returns what could not be removed; the caller quits when it is empty.
    func uninstall() -> [String] {
        stop(savingActivity: false)
        let bundle = Bundle.main.bundleURL
        let removal = AppRemoval(
            settingsFile: Self.claudeSettings, supportDirectory: Paths.supportDirectory(),
            appBundle: bundle.pathExtension == "app" ? bundle : nil
        ) { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
        let problems = removal.run()
        guard problems.isEmpty else { return problems }
        LoginItem.setEnabled(false)
        if let domain = Bundle.main.bundleIdentifier { defaults.removePersistentDomain(forName: domain) }
        // Quitting calls `stop()` once more: nothing may be written after this.
        isUninstalled = true
        return []
    }

    /// Picks the sound from the menu and plays it once, so the choice is heard.
    func pick(_ sound: NotchSound) {
        self.sound = sound
        soundPlayer.play(sound)
    }

    /// Show a quiet "done" notice when a session finishes its turn, and an
    /// "update" when it ends a turn while background work goes on. Alerts (a
    /// failed turn, an agent waiting for input) are not "done" notices and
    /// show either way: they need the user.
    var showsFinishedSessions: Bool {
        didSet {
            defaults.set(showsFinishedSessions, forKey: Keys.showsFinishedSessions)
            if !showsFinishedSessions { clearFinished() }
        }
    }

    /// Requests older than this are dropped from the notch. Matches the hook
    /// timeout in the plugin, after which Claude Code stops waiting anyway.
    static let maxRequestAge: TimeInterval = 60 * 60

    /// Hard cap on the list. Beyond it requests go to the terminal, so a
    /// runaway agent can never make the app grow without bound.
    static let maxPendingRequests = 100

    private let server: ApprovalServer
    private let defaults: UserDefaults
    private let logger = Logger(subsystem: "dev.andriitk.unibrow", category: "model")
    private var eventsTask: Task<Void, Never>?
    private var sweepTask: Task<Void, Never>?
    private var peekTask: Task<Void, Never>?
    private var accessibilityObserver: (any NSObjectProtocol)?
    private var accessibilityPollTask: Task<Void, Never>?
    private var updateCheckTask: Task<Void, Never>?

    private enum Keys {
        static let paused = "paused"
        /// The removed "Deny Stops the Turn" setting (until 0.2.15): deleted
        /// at launch. Deny now always stops the turn, as in the terminal.
        static let removedDenyStopsTurn = "denyStopsTurn"
        static let playsSound = "playsSound"
        static let sound = "notchSound"
        static let windowFocusHintDismissed = "windowFocusHintDismissed"
        static let showsFinishedSessions = "showsFinishedSessions"
        /// The one-time offer to connect Claude Code was shown.
        static let offeredPlugin = "offeredPlugin"
        /// The other copies of the app the user was last asked about.
        static let otherCopiesAsked = "otherCopiesAsked"
        /// When GitHub last answered an update check (daily or from the menu).
        static let lastUpdateCheck = "lastUpdateCheck"
        /// Off: only Check for Updates asks GitHub (no menu item; `defaults write`).
        static let checksForUpdatesAutomatically = "checksForUpdatesAutomatically"
    }

    init(server: ApprovalServer = ApprovalServer(), defaults: UserDefaults = .standard) {
        self.server = server
        self.defaults = defaults
        defaults.register(defaults: [
            Keys.playsSound: true,
            Keys.showsFinishedSessions: true,
            Keys.checksForUpdatesAutomatically: true,
        ])
        isPaused = defaults.bool(forKey: Keys.paused)
        defaults.removeObject(forKey: Keys.removedDenyStopsTurn)
        playsSound = defaults.bool(forKey: Keys.playsSound)
        sound = defaults.string(forKey: Keys.sound).flatMap(NotchSound.init(rawValue:)) ?? .system
        showsFinishedSessions = defaults.bool(forKey: Keys.showsFinishedSessions)
    }

    // MARK: - Lifecycle

    func start() {
        hookStatus = HookLinker.link()
        hooksConnected = ClaudeHooks.isConnected(file: Self.claudeSettings)
        adviseAboutOtherCopies()
        refreshActivity()
        Task {
            pluginStatus = await ClaudePlugin.status()
            // Both would send every request twice: the plugin, already there, wins.
            if pluginStatus == .installed, hooksConnected { disconnectClaude() }
            offerConnectionOnce()
        }
        do {
            try server.start()
        } catch {
            serverError = error.description
            logger.error("Server failed to start: \(error.description, privacy: .public)")
            return
        }

        eventsTask = Task { [weak self, events = server.events] in
            for await event in events {
                self?.handle(event)
            }
        }
        sweepTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                self?.sweepExpired()
            }
        }
        // Safety net in case the system notification below never arrives:
        // the check is a single cheap syscall.
        startDailyUpdateCheck()
        accessibilityPollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                self?.refreshWindowFocus()
            }
        }
        // The system posts this when any app's Accessibility access changes;
        // the notification can arrive slightly before the new state is
        // readable, so re-check shortly after as well.
        accessibilityObserver = DistributedNotificationCenter.default().addObserver(
            forName: WindowFocus.changedNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshWindowFocus()
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(1))
                    self?.refreshWindowFocus()
                }
            }
        }
    }

    /// `savingActivity: false` for Uninstall: a save after the app's folder went to the Trash would create it again.
    func stop(savingActivity: Bool = true) {
        activityTask?.cancel()
        if savingActivity, !isUninstalled { Task { [activityCounter] in await activityCounter.flush() } }
        if let accessibilityObserver {
            DistributedNotificationCenter.default().removeObserver(accessibilityObserver)
        }
        eventsTask?.cancel()
        sweepTask?.cancel()
        accessibilityPollTask?.cancel()
        updateCheckTask?.cancel()
        server.stop()
    }

    // MARK: - User actions

    /// A Mac that got only the app (Homebrew, a download) has no hooks yet, so
    /// the notch would stay empty. Asked once, with what it does and how to
    /// undo it; "Not Now" leaves the menu's Connect item.
    private func offerConnectionOnce() {
        guard !isConnectedToClaude, pluginStatus != .unknown, !defaults.bool(forKey: Keys.offeredPlugin) else { return }
        defaults.set(true, forKey: Keys.offeredPlugin)
        let alert = NSAlert()
        alert.messageText = "Show Claude Code's prompts in the notch?"
        alert.informativeText = """
            Connect Unibrow to Claude Code once. After that, when Claude asks for your permission, you \
            answer right from the notch.

            Connecting adds a few lines to Claude Code's settings file. Nothing else changes, and a copy \
            of the file is saved first. You can disconnect any time from Unibrow's menu.
            """
        alert.addButton(withTitle: "Connect")
        alert.addButton(withTitle: "Not Now")
        // A menu-bar app is not the active app when it starts: bring the alert
        // to the front so it is not lost behind other windows.
        NSApp.activate(ignoringOtherApps: true)
        alert.window.level = .floating
        if alert.runModal() == .alertFirstButtonReturn { connectClaude() }
    }

    /// Two installers, two folders: the plugin puts the app in
    /// `~/Applications`, Homebrew in `/Applications`. With both on one Mac the
    /// user is asked once (per set of copies) to keep one. Nothing is removed
    /// without the click, and only to the Trash.
    private func adviseAboutOtherCopies() {
        let running = OtherCopies.Copy(
            path: Bundle.main.bundleURL.path(percentEncoded: false),
            version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
        // Only an installed copy speaks up: a build folder is nobody's duplicate.
        let places = OtherCopies.standardLocations(
            home: FileManager.default.homeDirectoryForCurrentUser.path(percentEncoded: false))
        guard places.contains(running.path) else { return }
        let found: [OtherCopies.Copy] = places.compactMap { path in
            guard let bundle = Bundle(path: path), bundle.bundleIdentifier == AppUpdater.bundleID else { return nil }
            return OtherCopies.Copy(
                path: path, version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
        }
        let advice = OtherCopies.advice(running: running, others: found)
        let others: [OtherCopies.Copy] =
            switch advice {
            case .none: []
            case .offerToTrash(let copies): copies
            case .useNewer(let copy): [copy]
            }
        guard !others.isEmpty else { return }
        let signature = OtherCopies.signature(of: [running] + others)
        guard defaults.string(forKey: Keys.otherCopiesAsked) != signature else { return }
        defaults.set(signature, forKey: Keys.otherCopiesAsked)

        func label(_ copy: OtherCopies.Copy) -> String {
            let path = (copy.path as NSString).abbreviatingWithTildeInPath
            return copy.version.map { "\(path) (\($0))" } ?? path
        }
        let alert = NSAlert()
        switch advice {
        case .none:
            return
        case .useNewer(let newer):
            alert.messageText = "A newer copy of Unibrow is installed"
            alert.informativeText = "You opened \(label(running)). A newer one is at \(label(newer)). "
                + "Quit this one and open that, so only one copy answers Claude Code."
            alert.addButton(withTitle: "OK")
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        case .offerToTrash(let copies):
            alert.messageText = "Unibrow is installed twice"
            alert.informativeText = "You are running \(label(running)). There is another copy at "
                + copies.map(label).joined(separator: ", ")
                + ". One is enough: keep this one and move the other to the Trash?"
            alert.addButton(withTitle: "Move to Trash")
            alert.addButton(withTitle: "Keep Both")
            NSApp.activate(ignoringOtherApps: true)
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            for copy in copies {
                do {
                    try FileManager.default.trashItem(at: URL(filePath: copy.path), resultingItemURL: nil)
                } catch {
                    logger.error("Cannot move \(copy.path, privacy: .public) to the Trash: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }

    /// Writes the hooks into Claude Code's settings. Sessions started after
    /// this show their prompts in the notch.
    func connectClaude() {
        connectionProblem = ClaudeHooks.connect(file: Self.claudeSettings)?.text
        hooksConnected = ClaudeHooks.isConnected(file: Self.claudeSettings)
    }

    func disconnectClaude() {
        connectionProblem = ClaudeHooks.disconnect(file: Self.claudeSettings)?.text
        hooksConnected = ClaudeHooks.isConnected(file: Self.claudeSettings)
    }

    private static var currentVersion: String? {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }

    /// Once a day, quietly: asks GitHub for the latest release and keeps a
    /// newer one in `availableUpdate`. No alert, no download; an answer that
    /// does not come is tried again within the hour. Only a bundled app
    /// checks (`swift run` has no version).
    private func startDailyUpdateCheck() {
        guard Self.currentVersion != nil else { return }
        updateCheckTask = Task { [weak self] in
            // Let the launch settle first; a check is never urgent.
            try? await Task.sleep(for: .seconds(15))
            while !Task.isCancelled {
                await self?.checkQuietlyIfDue()
                try? await Task.sleep(for: .seconds(60 * 60))
            }
        }
    }

    private func checkQuietlyIfDue() async {
        guard defaults.bool(forKey: Keys.checksForUpdatesAutomatically), !isCheckingForUpdates, !isUpdating,
              UpdateCheck.isAutomaticCheckDue(
                  lastCheck: defaults.object(forKey: Keys.lastUpdateCheck) as? Date, now: Date())
        else { return }
        _ = await fetchLatestRelease()
    }

    /// One request to GitHub. Records the answer: when it came and whether it is newer than this copy.
    private func fetchLatestRelease() async -> UpdateCheck.Release? {
        guard let current = Self.currentVersion else { return nil }
        isCheckingForUpdates = true
        defer { isCheckingForUpdates = false }
        let release = await AppUpdater.fetch(
            UpdateCheck.latestReleaseURL, limit: 1_000_000, accept: "application/vnd.github+json"
        ).flatMap(UpdateCheck.release(fromLatestJSON:))
        guard let release else { return nil }
        defaults.set(Date(), forKey: Keys.lastUpdateCheck)
        if case .newer = UpdateCheck.outcome(current: current, latest: release) {
            availableUpdate = release
        } else {
            availableUpdate = nil
        }
        return release
    }

    /// The menu's "Check for Updates…": asks GitHub for the latest release
    /// now. A newer one can be installed right there: see `AppUpdater`.
    func checkForUpdates() {
        guard !isCheckingForUpdates, let current = Self.currentVersion else { return }
        Task {
            guard await fetchLatestRelease() != nil else {
                show("Could not check for updates", "GitHub did not answer. Check your connection and try again.")
                return
            }
            guard let release = availableUpdate else {
                show("Unibrow is up to date", "Version \(current) is the latest release.")
                return
            }
            await offer(release, current: current)
        }
    }

    /// The menu's "Update to …", shown once a newer release is known: the
    /// click is the consent, so it updates without asking again (a copy built
    /// from source opens the release page instead).
    func installAvailableUpdate() {
        guard let release = availableUpdate, !isUpdating else { return }
        Task { await install(release) }
    }

    private func offer(_ release: UpdateCheck.Release, current: String) async {
        let canUpdateItself = AppUpdater.ownTeam() != nil
        let alert = NSAlert()
        alert.messageText = "Unibrow \(release.version) is available"
        alert.informativeText = canUpdateItself
            ? "You have \(current). Unibrow downloads the new version, checks it and restarts."
            : "You have \(current). This copy was built from source, so get the new version from its page."
        alert.addButton(withTitle: canUpdateItself ? "Update Now" : "Show Release")
        alert.addButton(withTitle: "Later")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        await install(release)
    }

    private func install(_ release: UpdateCheck.Release) async {
        guard AppUpdater.ownTeam() != nil else {
            NSWorkspace.shared.open(release.page)
            return
        }
        isUpdating = true
        let failure = await AppUpdater.install(version: release.version, over: Bundle.main.bundleURL)
        isUpdating = false
        if let failure {
            let problem = NSAlert()
            problem.messageText = "Unibrow was not updated"
            problem.informativeText = failure.text
            problem.addButton(withTitle: "Show Release")
            problem.addButton(withTitle: "OK")
            NSApp.activate(ignoringOtherApps: true)
            if problem.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(release.page) }
        } else {
            AppUpdater.relaunch(Bundle.main.bundleURL)
        }
    }

    private func show(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    /// Any hook event proves the plugin works, even if the CLI check could not tell.
    private func notePluginWorks() {
        if !hooksConnected, pluginStatus != .installed { pluginStatus = .installed }
    }

    func decide(_ request: PendingRequest, _ choice: PermissionChoice) {
        guard queue.remove(id: request.id) != nil else { return }
        clearPeek(ifShowing: request)

        let decision: Decision = switch choice {
        case .allow: .allow
        case .allowAlways: .allowAlways(updatedPermissions: request.suggestions)
        case .deny: .deny(request)
        }
        server.respond(to: request.id, with: decision)
    }

    /// Answers an `AskUserQuestion` request: chosen labels per question text.
    func answer(_ request: PendingRequest, with answers: [String: [String]]) {
        guard queue.remove(id: request.id) != nil else { return }
        clearPeek(ifShowing: request)
        let input = UserQuestion.answeredInput(request.toolInput, answers: answers)
        server.respond(to: request.id, with: .allowWithInput(updatedInput: input))
    }

    /// Answers an MCP elicitation from its card.
    func answerElicitation(_ request: PendingRequest, _ answer: ElicitationAnswer) {
        guard request.elicitation != nil, queue.remove(id: request.id) != nil else { return }
        clearPeek(ifShowing: request)
        server.respond(to: request.id, with: .answerElicitation(answer))
    }

    /// URL mode: opens the link in the browser, then accepts. Claude Code
    /// does not open it itself once a hook accepted.
    func openElicitationLink(_ request: PendingRequest) {
        guard case .url(let link)? = request.elicitation?.content, let url = link.openableURL else { return }
        guard NSWorkspace.shared.open(url) else {
            // Could not open it: let the terminal dialog handle it.
            sendToTerminal(request)
            return
        }
        answerElicitation(request, .accept(content: [:]))
    }

    /// Hands the request back to the terminal prompt.
    func sendToTerminal(_ request: PendingRequest) {
        guard queue.remove(id: request.id) != nil else { return }
        clearPeek(ifShowing: request)
        server.respond(to: request.id, with: .passthrough)
        bringToFront(request)
    }

    /// Opens the session that finished and clears its notice.
    func open(_ notice: FinishedSession) {
        bringToFront(hostPID: notice.hostPID, projectRoot: notice.projectRoot, cwd: notice.cwd)
        dismiss(notice)
    }

    func dismiss(_ notice: FinishedSession) {
        finished.remove(sessionID: notice.sessionID)
        clearPeek(ifShowing: notice)
    }

    /// Opens the session an alert is about and clears the alert.
    func open(_ alert: SessionAlert) {
        bringToFront(hostPID: alert.hostPID, projectRoot: alert.projectRoot, cwd: alert.cwd)
        dismiss(alert)
    }

    func dismiss(_ alert: SessionAlert) {
        alerts.remove(sessionID: alert.sessionID)
        clearPeek(ifShowing: alert)
    }

    /// Hands every waiting request back to the terminal and clears the notch.
    private func stepAside() {
        for request in queue.requests {
            server.respond(to: request.id, with: .passthrough)
            _ = queue.remove(id: request.id)
        }
        clearFinished()
        alerts.removeAll()
        peek = nil
    }

    func clearFinished() {
        finished.removeAll()
        if case .finished = peek { peek = nil }
    }

    func bringToFront(_ request: PendingRequest) {
        bringToFront(hostPID: request.hostPID, projectRoot: request.projectRoot, cwd: request.cwd)
    }

    /// Brings the terminal or IDE that runs the session to the front, trying
    /// the most precise way first:
    /// 1. Accessibility (if granted): the exact window, in any app.
    /// 2. Editors (Cursor, VS Code, JetBrains…): open the repository root,
    ///    which makes the editor switch to that project's window. No
    ///    permission needed; also covers windows on another Space.
    /// 3. Otherwise the app with its last-used window.
    private func bringToFront(hostPID: Int32?, projectRoot: String?, cwd: String) {
        guard let pid = hostPID, let app = NSRunningApplication(processIdentifier: pid) else { return }
        if WindowFocus.raiseWindow(of: app, projectPath: projectRoot ?? cwd) { return }
        if let projectRoot, EditorFocus.focus(folder: projectRoot, in: app) { return }

        app.activate()
        // Only the least precise path got here: offer the precise one, once.
        if !windowFocusEnabled, !windowFocusHintDismissed {
            showsWindowFocusHint = true
        }
    }

    /// Whether Accessibility access is granted, kept current: the permission
    /// is changed in System Settings, outside the app.
    private(set) var windowFocusEnabled = WindowFocus.isEnabled

    /// Turns exact window focus on (system prompt) or sends the user to
    /// System Settings to turn it off.
    func toggleWindowFocus() {
        if windowFocusEnabled {
            WindowFocus.openSettings()
        } else {
            WindowFocus.requestAccess()
            WindowFocus.openSettings()
        }
    }

    private func refreshWindowFocus() {
        let enabled = WindowFocus.isEnabled
        if enabled != windowFocusEnabled { windowFocusEnabled = enabled }
        if enabled { showsWindowFocusHint = false }
    }

    /// One-time tip in the notch: with Accessibility access, the app chip
    /// raises the exact window instead of the app's last-used one.
    private(set) var showsWindowFocusHint = false

    private var windowFocusHintDismissed: Bool {
        get { defaults.bool(forKey: Keys.windowFocusHintDismissed) }
        set { defaults.set(newValue, forKey: Keys.windowFocusHintDismissed) }
    }

    func dismissWindowFocusHint(enable: Bool) {
        showsWindowFocusHint = false
        windowFocusHintDismissed = true
        if enable { WindowFocus.requestAccess() }
    }

    // MARK: - Server events

    private func handle(_ event: ApprovalServer.Event) {
        switch event {
        case .message(let id, let message, let peerPID):
            notePluginWorks()
            let payload = HookPayload(raw: message.payload)
            subagents.handle(message.event, payload: payload)
            if let sessionID = payload.sessionID {
                // Any sign of life in a session retires its "finished" notice.
                if let notice = finished.items.first(where: { $0.sessionID == sessionID }) {
                    finished.handle(message.event, sessionID: sessionID)
                    if finished.items.first(where: { $0.sessionID == sessionID }) == nil {
                        clearPeek(ifShowing: notice)
                    }
                }
                // The session moved on: its alert is stale.
                if let alert = alerts.handle(message.event, sessionID: sessionID) {
                    clearPeek(ifShowing: alert)
                }
            }
            if message.event == .stop {
                recordFinished(payload, message: message, hookPID: peerPID)
            }
            if let alert = SessionAlert(event: message.event, payload: payload) {
                recordAlert(alert, message: message, hookPID: peerPID)
            }
            if message.event.expectsDecision {
                enqueue(payload, message: message, connection: id, hookPID: peerPID)
            } else {
                for request in queue.resolve(after: message.event, payload: payload) {
                    server.drop(request.id)
                    clearPeek(ifShowing: request)
                }
            }

        case .closed(let id):
            if let request = queue.remove(id: id) {
                clearPeek(ifShowing: request)
            }
        }
    }

    private func enqueue(
        _ payload: HookPayload,
        message: HookMessage,
        connection id: ApprovalServer.ConnectionID,
        hookPID: pid_t?
    ) {
        let parsed = message.event == .elicitation
            ? PendingRequest(elicitationPayload: payload, propertyOrder: message.propertyOrder, id: id)
            : PendingRequest(payload: payload, id: id)
        guard !isPaused,
              queue.count < Self.maxPendingRequests,
              var request = parsed
        else {
            server.respond(to: id, with: .passthrough)
            return
        }
        request.branch = message.branch
        request.projectRoot = message.projectRoot
        request.impact = message.impact
        queue.append(request)
        if playsSound { soundPlayer.play(sound) }
        showPeek(.request(request))
        if let deadline = request.answerDeadline {
            // The relay gives up at the deadline and closes the socket, which
            // drops the card; this catches a relay that did not.
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow) + 2))
                guard let self, self.queue.remove(id: request.id) != nil else { return }
                self.server.drop(request.id)
                self.clearPeek(ifShowing: request)
            }
        }
        Task {
            guard let app = await Self.hostApp(for: message, hookPID: hookPID) else { return }
            queue.update(id: request.id) { $0.hostPID = app.processIdentifier }
        }
    }

    private func recordFinished(_ payload: HookPayload, message: HookMessage, hookPID: pid_t?) {
        guard !isPaused, showsFinishedSessions, var notice = FinishedSession(stopPayload: payload) else { return }
        notice.branch = message.branch
        notice.projectRoot = message.projectRoot
        Task {
            let app = await Self.hostApp(for: message, hookPID: hookPID)
            notice.hostPID = app?.processIdentifier
            // Paused while the host app was being looked up.
            guard !isPaused else { return }
            finished.record(notice)
            // No peek if you are already looking at that session's app: you
            // can see it is done. No sound either way; this is just an FYI.
            if app?.isActive != true {
                showPeek(.finished(notice))
            }
        }
    }

    private func recordAlert(_ alert: SessionAlert, message: HookMessage, hookPID: pid_t?) {
        guard !isPaused else { return }
        var alert = alert
        alert.branch = message.branch
        alert.projectRoot = message.projectRoot
        Task {
            let app = await Self.hostApp(for: message, hookPID: hookPID)
            alert.hostPID = app?.processIdentifier
            // Paused, or the session moved on, while the host app was looked up.
            guard !isPaused, !queue.requests.contains(where: { $0.sessionID == alert.sessionID }) else { return }
            alerts.record(alert)
            if playsSound { soundPlayer.play(sound) }
            showPeek(.alert(alert))
        }
    }

    /// The terminal or IDE a hook runs in. Prefers the ancestor chain the
    /// hook sent; otherwise walks from the hook process, off the main thread
    /// because it may ask tmux.
    private static func hostApp(for message: HookMessage, hookPID: pid_t?) async -> NSRunningApplication? {
        if let ancestors = message.ancestorPIDs, !ancestors.isEmpty {
            return HostApp.firstRegularApp(in: ancestors)
        }
        guard let hookPID else { return nil }
        let candidates = await Task.detached(priority: .utility) {
            ProcessAncestry.candidates(of: hookPID)
        }.value
        return HostApp.firstRegularApp(in: candidates)
    }

    private func sweepExpired() {
        subagents.removeExpired(now: .now)
        finished.removeExpired(now: .now)
        if case .finished(let notice) = peek, !finished.items.contains(notice) { peek = nil }
        alerts.removeExpired(now: .now)
        if case .alert(let alert) = peek, !alerts.items.contains(alert) { peek = nil }
        for request in queue.removeExpired(now: .now, maxAge: Self.maxRequestAge) {
            server.drop(request.id)
            clearPeek(ifShowing: request)
        }
    }

    // MARK: - Peek

    private func showPeek(_ newPeek: NotchPeek) {
        // A finished notice never covers a request or an alert that is still
        // peeking, and an alert never covers a request.
        switch (newPeek, peek) {
        case (.finished, .request?), (.finished, .alert?), (.alert, .request?): return
        default: break
        }
        peek = newPeek
        peekTask?.cancel()
        peekTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.peek = nil
        }
    }

    private func clearPeek(ifShowing request: PendingRequest) {
        if case .request(let shown) = peek, shown.id == request.id { peek = nil }
    }

    private func clearPeek(ifShowing alert: SessionAlert) {
        if case .alert(let shown) = peek, shown.sessionID == alert.sessionID { peek = nil }
    }

    private func clearPeek(ifShowing notice: FinishedSession) {
        if case .finished(let shown) = peek, shown.sessionID == notice.sessionID { peek = nil }
    }
}
