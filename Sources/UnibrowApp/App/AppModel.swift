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
    /// What another build adds (``AppExtension``); `nil` in this repository's build.
    @ObservationIgnored let appExtension: (any AppExtension)?
    /// The requests and notices, and the one way each of them ends.
    private let inbox: NotchInbox
    var queue: ApprovalQueue { inbox.queue }
    private(set) var serverError: String?
    private(set) var hookStatus: HookLinker.Status = .relayMissing
    private(set) var pluginStatus: ClaudePlugin.Status = .unknown
    private(set) var isCheckingForUpdates = false
    /// A newer release found by the daily check or by Check for Updates: the
    /// menu bar glyph shows an orange dot and the menu offers it.
    private(set) var availableUpdate: UpdateCheck.Release?
    /// A new version is being downloaded and put in place.
    private(set) var isUpdating = false
    /// Where the update's dialogs are (``UpdateFlow``): the offer, the progress, a failure.
    @ObservationIgnored private var updateFlow = UpdateFlow.State.idle
    /// The app's dialogs; an extension shows its own through the same instance.
    @ObservationIgnored let dialogs: UnibrowDialogs
    /// The running look for Claude Code (``checkClaude()``): one at a time.
    @ObservationIgnored private var claudeCheck: Task<Void, Never>?
    /// The app's own hooks are in Claude Code's settings (Connect).
    private(set) var hooksConnected = false
    /// Why the last connect or disconnect did not work; shown in the menu.
    private(set) var connectionProblem: String?

    /// Claude Code's user settings on this Mac: the only place in the app
    /// that names the real file.
    static var claudeSettings: URL {
        ClaudeHooks.settingsFile(
            home: FileManager.default.homeDirectoryForCurrentUser, environment: ProcessInfo.processInfo.environment)
    }

    /// Hooks reach the app: its own, or those of a copy of the retired plugin that is still installed.
    var isConnectedToClaude: Bool { hooksConnected || pluginStatus == .installed }

    /// Sessions that finished their turn: an FYI, nothing waits for the user.
    var finished: FinishedSessions { inbox.finished }

    /// Sessions that need the user without a request to answer: the turn
    /// failed on an API error, or a background agent waits for input.
    var alerts: SessionAlerts { inbox.alerts }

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
    /// login item and the app (to the Trash). The caller quits on ``ExtensionRemoval/removed``.
    func uninstall(_ request: UninstallRequest) async -> ExtensionRemoval {
        if let appExtension {
            let outcome = await Self.removing(appExtension, request)
            guard outcome == .removed else { return outcome }
        }
        stop(savingActivity: false)
        let bundle = Bundle.main.bundleURL
        let removal = AppRemoval(
            settingsFile: Self.claudeSettings, supportDirectory: Paths.supportDirectory(),
            legacyLink: Paths.legacySupportDirectory(),
            appBundle: bundle.pathExtension == "app" ? bundle : nil
        ) { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
        let problems = removal.run()
        guard problems.isEmpty else { return .failed(problems) }
        LoginItem.setEnabled(false)
        if let domain = Bundle.main.bundleIdentifier { defaults.removePersistentDomain(forName: domain) }
        // Quitting calls `stop()` once more: nothing may be written after this.
        isUninstalled = true
        hasStoppedEverything = true
        return .removed
    }

    /// The extension's part of Uninstall. Its uninstall comes first and with its services still running: it may
    /// have to delete what it keeps on a server, and a stopped extension cannot (stopping it first made that
    /// deletion time out every time). It is stopped afterwards; when it refuses, it keeps running.
    static func removing(_ appExtension: any AppExtension, _ request: UninstallRequest) async -> ExtensionRemoval {
        let outcome = await appExtension.uninstall(request)
        guard outcome == .removed else { return outcome }
        await appExtension.stop()
        return .removed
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
        /// The one-time offer to connect Claude Code was shown (the stored name is older than the offer's wording).
        static let offeredConnect = "offeredPlugin"
        /// The one-time note that Claude Code was not found was shown.
        static let toldClaudeNotFound = "toldClaudeNotFound"
        /// The other copies of the app the user was last asked about.
        static let otherCopiesAsked = "otherCopiesAsked"
        /// When GitHub last answered an update check (daily or from the menu).
        static let lastUpdateCheck = "lastUpdateCheck"
        /// Off: only Check for Updates asks GitHub (no menu item; `defaults write`).
        static let checksForUpdatesAutomatically = "checksForUpdatesAutomatically"
    }

    init(
        server: ApprovalServer = ApprovalServer(), defaults: UserDefaults = .standard,
        extension: (any AppExtension)? = nil, dialogs: UnibrowDialogs = .shared
    ) {
        self.server = server
        self.defaults = defaults
        self.dialogs = dialogs
        appExtension = `extension`
        inbox = NotchInbox(server: server)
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
        inbox.acceptsRequests = { [weak self] in self?.isPaused == false }
        inbox.showsFinishedSetting = { [weak self] in self?.showsFinishedSessions ?? true }
        inbox.onRequestClosed = { [weak self] in self?.clearPeek(ifShowing: $0) }
        inbox.onNoticeDismissedElsewhere = { [weak self] in self?.dropStaleNoticePeek() }
        // A request the mirror shows arrives like a hook's: same sound, same peek.
        inbox.onShownRequest = { [weak self] request in
            guard let self else { return }
            if playsSound { soundPlayer.play(sound) }
            showPeek(.request(request))
        }
    }

    // MARK: - Lifecycle

    func start() {
        defer { appExtension?.start() }
        if let mirror = appExtension?.mirror { inbox.connect(mirror) }
        hookStatus = HookLinker.link()
        hooksConnected = ClaudeHooks.isConnected(file: Self.claudeSettings)
        refreshActivity()
        checkClaude(atLaunch: true)
        // One dialog after the other; neither holds up the notch, which starts below.
        Task {
            await adviseAboutOtherCopies()
            await claudeCheck?.value
            await offerSetupIfDue()
        }
        do {
            try server.start()
        } catch {
            serverError = error.description
            logger.error("Server failed to start: \(error.description, privacy: .public)")
            return
        }
        startControl()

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

    /// Stops the app and then the extension, which may take a moment (quitting waits for it).
    func stopAll() async {
        stop()
        await appExtension?.stop()
    }

    /// Everything, the extension included, is stopped: quitting has nothing left to wait for.
    @ObservationIgnored private(set) var hasStoppedEverything = false

    /// Quits from asynchronous code (after a dialog's answer, an update, Uninstall). Everything is stopped first,
    /// so that the app can answer "quit now": asked to wait for an extension, AppKit runs a nested event loop, and
    /// a task started from inside another task never gets to run under it. The app then hung with its menu bar
    /// icon left behind (seen after Uninstall, 2026-12-01).
    /// `beforeQuitting` runs after everything stopped and right before the quit (the update starts the new copy).
    func quit(beforeQuitting: @MainActor () -> Void = {}) async {
        if !hasStoppedEverything {
            await stopAll()
            hasStoppedEverything = true
        }
        beforeQuitting()
        NSApp.terminate(nil)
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
        control?.stop()
        control = nil
    }

    // MARK: - The unibrow command

    /// When the app last heard from GitHub about releases.
    var lastUpdateCheck: Date? { defaults.object(forKey: Keys.lastUpdateCheck) as? Date }

    /// Claude Code's settings were changed by `unibrow connect` or `disconnect`: the menu follows.
    func refreshConnection() {
        hooksConnected = ClaudeHooks.isConnected(file: Self.claudeSettings)
        connectionProblem = nil
        if hooksConnected { dialogs.dismiss(id: AppDialogs.ID.setup) }
    }

    /// The socket the `unibrow` command reaches the app through (``AppControl``). Opened only by the copy that
    /// owns the hook socket: a second copy that could not start must not answer for the first.
    @ObservationIgnored private var control: AppControlServer?

    private func startControl() {
        let path = AppControl.socketPath(
            environment: ProcessInfo.processInfo.environment, supportDirectory: Paths.supportDirectory())
        let server = AppControlServer(path: path) { [weak self] request in
            await AppControlHandler.reply(to: request, actions: self)
        }
        do {
            try server.start()
            control = server
        } catch {
            logger.error("The unibrow command cannot reach the app: \(error.description, privacy: .public)")
        }
    }

    // MARK: - User actions

    private static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    /// Looks for Claude Code, off the main thread: at launch, and again when the menu opens while it was not found
    /// or the check could not tell (``ClaudeSetup/shouldCheckAgain(status:hooksConnected:)``). No timer: a Mac
    /// that gets Claude Code later is noticed the next time the menu is opened.
    func checkClaude(atLaunch: Bool = false) {
        guard claudeCheck == nil else { return }
        guard atLaunch || ClaudeSetup.shouldCheckAgain(status: pluginStatus, hooksConnected: hooksConnected)
        else { return }
        claudeCheck = Task {
            defer { claudeCheck = nil }
            // Still missing: the cheap look says so without starting Claude Code.
            if pluginStatus == .claudeMissing, await !ClaudePlugin.isClaudeFound(home: Self.home) { return }
            let status = await ClaudePlugin.status(home: Self.home)
            // A hook event may have settled it while the CLI ran (``notePluginWorks()``).
            guard atLaunch || ClaudeSetup.shouldCheckAgain(status: pluginStatus, hooksConnected: hooksConnected)
            else { return }
            pluginStatus = status
            // Both would send every request twice: a copy of the retired plugin that is still installed wins.
            if status == .installed, hooksConnected { disconnectClaude(announcingProblem: false) }
        }
    }

    /// The menu closed: what a check started at its opening found is offered now, not under the open menu.
    func offerSetupAfterMenu() {
        Task {
            await claudeCheck?.value
            await offerSetupIfDue()
        }
    }

    /// A Mac that got only the app (Homebrew, a download) has no hooks yet, so the notch would stay empty: the offer
    /// to connect opens by itself, once; "Not Now" leaves the menu's Connect item. A Mac without Claude Code gets a
    /// note instead, once, and nothing is written (``ClaudeSetup``).
    private func offerSetupIfDue() async {
        let shown = ClaudeSetup.Shown(
            connectOffer: defaults.bool(forKey: Keys.offeredConnect),
            claudeNotFound: defaults.bool(forKey: Keys.toldClaudeNotFound))
        switch ClaudeSetup.offer(status: pluginStatus, hooksConnected: hooksConnected, shown: shown) {
        case .none:
            return
        case .connect:
            defaults.set(true, forKey: Keys.offeredConnect)
            let file = (Self.claudeSettings.path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath
            let choice = await dialogs.present(AppDialogs.connectOffer(settingsFile: file), id: AppDialogs.ID.setup)
            if choice == .primary { connectClaude() }
        case .claudeNotFound:
            defaults.set(true, forKey: Keys.toldClaudeNotFound)
            _ = await dialogs.present(AppDialogs.claudeNotFound, id: AppDialogs.ID.setup)
        }
    }

    /// Two folders an installer may use: `~/Applications` and `/Applications`. With a copy in both, the user is
    /// asked once (per set of copies) to keep one. Nothing is removed without the click, and only to the Trash.
    private func adviseAboutOtherCopies() async {
        let running = OtherCopies.Copy(
            path: Bundle.main.bundleURL.path(percentEncoded: false),
            version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
        // Only an installed copy speaks up: a build folder is nobody's duplicate.
        let places = OtherCopies.standardLocations(home: Self.home.path(percentEncoded: false))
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
        guard !others.isEmpty, let dialog = AppDialogs.otherCopies(advice, running: running) else { return }
        let signature = OtherCopies.signature(of: [running] + others)
        guard defaults.string(forKey: Keys.otherCopiesAsked) != signature else { return }
        defaults.set(signature, forKey: Keys.otherCopiesAsked)

        let choice = await dialogs.present(dialog, id: AppDialogs.ID.copies)
        guard choice == .primary else { return }
        if case .useNewer = advice {
            // Quit This Copy. The newer copy is not opened from here: this copy has not checked who signed it.
            await quit()
            return
        }
        guard case .offerToTrash(let copies) = advice else { return }
        for copy in copies {
            do {
                try FileManager.default.trashItem(at: URL(filePath: copy.path), resultingItemURL: nil)
            } catch {
                logger.error("Cannot move \(copy.path, privacy: .public) to the Trash: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Writes the hooks into Claude Code's settings. Sessions started after this show their prompts in the notch.
    /// Does nothing on a Mac without Claude Code: no file, no folder (``ClaudeSetup/mayConnect(status:)``).
    func connectClaude() {
        guard ClaudeSetup.mayConnect(status: pluginStatus) else { return }
        let problem = ClaudeHooks.connect(file: Self.claudeSettings)
        connectionProblem = problem?.text
        hooksConnected = ClaudeHooks.isConnected(file: Self.claudeSettings)
        // Connected from the menu while the offer was still open: the offer has nothing left to ask.
        if hooksConnected { dialogs.dismiss(id: AppDialogs.ID.setup) }
        if let problem {
            dialogs.show(AppDialogs.couldNotConnect(problem.text), id: AppDialogs.ID.connection, replacing: true)
        }
    }

    /// `announcingProblem: false` when the app disconnects on its own: a failure then shows in the menu only.
    func disconnectClaude(announcingProblem: Bool = true) {
        let problem = ClaudeHooks.disconnect(file: Self.claudeSettings)
        connectionProblem = problem?.text
        hooksConnected = ClaudeHooks.isConnected(file: Self.claudeSettings)
        if let problem, announcingProblem {
            dialogs.show(AppDialogs.couldNotDisconnect(problem.text), id: AppDialogs.ID.connection, replacing: true)
        }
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

    /// The menu's "Check for Updates…": asks GitHub for the latest release now and says what it found in a dialog.
    /// A newer one can be installed right there.
    func checkForUpdates() {
        guard !isCheckingForUpdates, Self.currentVersion != nil else { return }
        send(.checkRequested)
    }

    /// The menu's "Update to …", shown once a newer release is known: the click is the consent, so the update
    /// installs without asking again, with its progress in a dialog. Only a copy that cannot replace itself is
    /// pointed at the releases page.
    func installAvailableUpdate() {
        guard let release = availableUpdate, let current = Self.currentVersion else { return }
        send(.installRequested(UpdateFlow.Update(release: release, current: current), updateAbility))
    }

    /// A signed release that no extension holds back installs updates itself.
    private var updateAbility: UpdateFlow.Ability {
        if appExtension?.installsUpdates == false { return .leftToBuild }
        return AppUpdater.ownTeam() != nil ? .installs : .builtFromSource
    }

    /// One step of the update flow: the next state, its dialog, and what it asks the app to do.
    private func send(_ event: UpdateFlow.Event) {
        let (state, effect) = UpdateFlow.reduce(updateFlow, event)
        guard state != updateFlow || effect != nil else { return }
        updateFlow = state
        isUpdating = state.isInstalling
        if let dialog = AppDialogs.update(state) {
            if dialogs.openIDs.contains(AppDialogs.ID.update) {
                // The same window goes on: progress does not take the keyboard from another app again.
                dialogs.update(dialog, id: AppDialogs.ID.update)
            } else {
                dialogs.show(dialog, id: AppDialogs.ID.update) { [weak self] in self?.send(.chose($0)) }
            }
        } else {
            dialogs.dismiss(id: AppDialogs.ID.update)
        }
        if let effect { perform(effect) }
    }

    private func perform(_ effect: UpdateFlow.Effect) {
        switch effect {
        case .check:
            Task {
                guard let current = Self.currentVersion else { return send(.checked(nil, current: "", updateAbility)) }
                let outcome = await fetchLatestRelease().map { UpdateCheck.outcome(current: current, latest: $0) }
                send(.checked(outcome, current: current, updateAbility))
            }
        case .install(let update):
            Task {
                let failure = await AppUpdater.install(version: update.release.version, over: Bundle.main.bundleURL) {
                    [weak self] phase in
                    Task { @MainActor in self?.send(.reached(phase)) }
                }
                send(.installed(failure))
            }
        case .openReleasesPage(let update):
            NSWorkspace.shared.open(update.release.page)
        case .relaunch:
            Task {
                // Long enough to read "restarts now".
                try? await Task.sleep(for: .milliseconds(900))
                await quit { AppUpdater.openAfterQuit(Bundle.main.bundleURL) }
            }
        }
    }

    /// A hook event while the CLI check could not tell: a copy of the retired plugin that is still installed
    /// delivers it (``ClaudePlugin/afterHookEvent``).
    private func notePluginWorks() {
        let status = ClaudePlugin.afterHookEvent(pluginStatus, hooksConnected: hooksConnected)
        if status != pluginStatus { pluginStatus = status }
    }

    func decide(_ request: PendingRequest, _ choice: PermissionChoice) {
        inbox.decide(request, choice)
    }

    /// Answers an `AskUserQuestion` request: chosen labels per question text.
    func answer(_ request: PendingRequest, with answers: [String: [String]]) {
        inbox.answer(request, with: answers)
    }

    /// Answers an MCP elicitation from its card.
    func answerElicitation(_ request: PendingRequest, _ answer: ElicitationAnswer) {
        inbox.answerElicitation(request, answer)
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
        guard inbox.sendToTerminal(request) else { return }
        bringToFront(request)
    }

    /// Opens the session that finished and clears its notice.
    func open(_ notice: FinishedSession) {
        bringToFront(hostPID: notice.hostPID, projectRoot: notice.projectRoot, cwd: notice.cwd)
        dismiss(notice)
    }

    func dismiss(_ notice: FinishedSession) {
        inbox.dismiss(notice)
        clearPeek(ifShowing: notice)
    }

    /// Opens the session an alert is about and clears the alert.
    func open(_ alert: SessionAlert) {
        bringToFront(hostPID: alert.hostPID, projectRoot: alert.projectRoot, cwd: alert.cwd)
        dismiss(alert)
    }

    func dismiss(_ alert: SessionAlert) {
        inbox.dismiss(alert)
        clearPeek(ifShowing: alert)
    }

    /// Hands every waiting request back to the terminal and clears the notch.
    private func stepAside() {
        inbox.stepAside()
        peek = nil
    }

    func clearFinished() {
        inbox.clearFinished()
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
        guard let arrival = inbox.receive(event, accepting: !isPaused) else { return }
        notePluginWorks()
        let message = arrival.message
        subagents.handle(message.event, payload: arrival.payload)
        if let notice = arrival.retiredFinished { clearPeek(ifShowing: notice) }
        if let alert = arrival.retiredAlert { clearPeek(ifShowing: alert) }
        if message.event == .stop {
            recordFinished(arrival.payload, message: message, hookPID: arrival.hookPID)
        }
        if let alert = SessionAlert(event: message.event, payload: arrival.payload) {
            recordAlert(alert, message: message, hookPID: arrival.hookPID)
        }
        if let request = arrival.request {
            if playsSound { soundPlayer.play(sound) }
            showPeek(.request(request))
            Task {
                guard let app = await Self.hostApp(for: message, hookPID: arrival.hookPID) else { return }
                inbox.setHostPID(app.processIdentifier, of: request.id)
            }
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
            inbox.record(notice)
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
            inbox.record(alert)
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
        inbox.sweep(now: .now)
        dropStaleNoticePeek()
    }

    private func dropStaleNoticePeek() {
        if case .finished(let notice) = peek, !finished.items.contains(notice) { peek = nil }
        if case .alert(let alert) = peek, !alerts.items.contains(alert) { peek = nil }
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
