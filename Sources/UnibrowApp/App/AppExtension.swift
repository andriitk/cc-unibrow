public import AppKit
public import Foundation
public import UnibrowCore

/// What another build of the app adds to it. The build in this repository has none: it passes nothing to
/// ``UnibrowLaunch/main(artwork:commandLine:extension:)`` and behaves exactly as without this file. What such a build
/// adds to the `unibrow` command is separate (``CommandLineExtension``): a command must not build all of this.
///
/// An extension sees the notch only through ``NotchMirror`` and changes the app only through what this protocol
/// lists: the menu's first section, the menu bar glyph, quitting and Uninstall.
@MainActor
public protocol AppExtension: AnyObject {
    /// The menu's first section. Read each time the menu is built; an `@Observable` extension's changes rebuild an
    /// open menu.
    var menuSection: MenuSection { get }

    /// The user clicked the section's item with this `id`.
    func perform(_ id: String)

    /// The menu bar glyph as the extension wants it drawn; `glyph` is the app's own (a template image). Read with
    /// observation, like ``menuSection``.
    func decorate(glyph: NSImage) -> NSImage

    /// A line under the version in the menu (e.g. which build this is); `nil` for none.
    var buildNote: String? { get }

    /// Whether the app may replace itself with a newer release from the update check. `false` keeps the check and
    /// its notice but leaves installing to whoever built this copy.
    var installsUpdates: Bool { get }

    /// Where the notch's requests and notices are mirrored; `nil` for none.
    var mirror: (any NotchMirror)? { get }

    /// The app is up: the notch takes requests and the menu is shown.
    func start()

    /// The app quits, or Uninstall is about to remove its data: stop everything the extension runs. The app waits for
    /// this. May be called more than once.
    func stop() async

    /// Uninstall: removes what the extension keeps outside the app's own folder and settings. Called while the
    /// extension still runs (it may need its services to delete what it keeps elsewhere) and before anything of the
    /// app is removed; the extension stops itself when it is done. Unless it answers ``ExtensionRemoval/removed``,
    /// Uninstall stops there and the extension goes on running, with nothing of its own removed.
    func uninstall(_ request: UninstallRequest) async -> ExtensionRemoval
}

/// Who asked for Uninstall, and how.
public struct UninstallRequest: Sendable, Equatable {
    /// `true` from the menu: the extension may ask the person in a dialog. `false` from `unibrow uninstall`, where
    /// nobody may be at a screen: a question becomes ``ExtensionRemoval/failed(_:)`` with what to do in its words.
    public var mayAsk: Bool
    /// The extension's own flags the person passed (``CommandLineExtension/Uninstall/flags``).
    public var flags: Set<String>

    public init(mayAsk: Bool, flags: Set<String> = []) {
        self.mayAsk = mayAsk
        self.flags = flags
    }

    /// The menu's Uninstall.
    public static let fromMenu = UninstallRequest(mayAsk: true)
}

/// How an extension's part of Uninstall ended.
public enum ExtensionRemoval: Equatable, Sendable {
    /// Everything it keeps is gone.
    case removed
    /// The person changed their mind in a question the extension asked: nothing was removed, nothing is wrong.
    case cancelled
    /// What could not be removed, in sentences the app shows.
    case failed([String])
}

/// The menu's first section, as plain data (two builds compare equal when nothing changed).
public struct MenuSection: Equatable, Sendable {
    public var title: String
    public var entries: [MenuEntry]

    public init(title: String, entries: [MenuEntry]) {
        self.title = title
        self.entries = entries
    }

    /// The section of a build with no extension.
    public static let comingSoon = MenuSection(
        title: "Remote", entries: [.note(title: "Connect iPhone", symbol: "iphone", badge: "Coming Soon")])
}

/// One entry of ``MenuSection``. `id` comes back in ``AppExtension/perform(_:)``.
public indirect enum MenuEntry: Equatable, Sendable {
    case text(String)
    /// A line that is not a command, with a small label after it that is meant to be noticed, and the SF Symbol
    /// `symbol` before the title when one is given.
    case note(title: String, symbol: String? = nil, badge: String)
    /// A line that is not a command and says a state: the SF Symbol `symbol` before the title, and a green dot after
    /// it while `isOn` (the dot stands for the word, e.g. "connected").
    case status(title: String, symbol: String, isOn: Bool)
    case button(id: String, title: String, help: String? = nil, isEnabled: Bool = true)
    case toggle(id: String, title: String, isOn: Bool, help: String? = nil)
    case submenu(title: String, entries: [MenuEntry])
    case separator
}

/// Another place that shows what waits on the notch and may answer it. The notch stays the one owner of every
/// request: the mirror is told, and its answer counts only if nothing else answered first.
@MainActor
public protocol NotchMirror: AnyObject {
    /// The notch is ready; `notch` is how the mirror reaches it.
    func connect(_ notch: any NotchMirrorEndpoint)

    /// A request reached the notch. `deliver` gives the hook the mirror's decision and returns whether it was first.
    func opened(_ request: PendingRequest, deliver: @escaping @MainActor (Decision) -> Bool)

    /// A request the mirror was told about left the notch without the mirror's answer.
    func closed(_ id: UUID, _ how: MirrorClose)

    /// A "finished" or "update" notice appeared; replaces the session's earlier one.
    func recorded(_ notice: FinishedSession)

    /// An alert appeared; replaces the session's earlier one.
    func recorded(_ alert: SessionAlert)

    /// The session's notices of `kinds` are over: dismissed on the notch, or the session moved on.
    func retired(sessionID: String, kinds: Set<NoticeKind>)

    /// The notch was paused: nothing it showed stays.
    func retiredAll()

    /// The notch answered a request the mirror showed it (``NotchMirrorEndpoint/show(_:)``).
    func answered(_ id: UUID, _ answer: MirrorAnswer)
}

/// The notch, as a mirror sees it.
@MainActor
public protocol NotchMirrorEndpoint: AnyObject {
    /// `false` while the notch is paused.
    var isAccepting: Bool { get }

    /// The "Show Finished Sessions" setting.
    var showsFinished: Bool { get }

    /// Shows a request that has no hook behind it; the notch's answer comes back in ``NotchMirror/answered(_:_:)``.
    /// Ignored while paused, when the list is full, or when a request with the same id is there.
    func show(_ request: PendingRequest)

    /// Takes back a request from ``show(_:)``.
    func withdraw(_ id: UUID)

    /// The notice of `generation` (``NoticeKind/generation(of:)``) was dismissed in the mirror; a newer one stays.
    func dismissed(sessionID: String, generation: Int64)

    /// The session's dialog was answered in its terminal: a request of it that waits since before `since` is closed,
    /// if it is the only one.
    func answeredInTerminal(sessionID: String, since: Date)
}

/// How a request left the notch without the mirror's answer.
public enum MirrorClose: Sendable, Equatable {
    case approved, denied, answered
    /// Sent back to the terminal, or the tool ended without it.
    case withdrawn
    /// The hook went away.
    case hookGone
    case expired
}

/// The notch's answer to a request the mirror showed.
public enum MirrorAnswer: Sendable, Equatable {
    case approve
    case deny
    /// A question's answers, as the tool's new input.
    case answer(updatedInput: JSONValue)
}

/// What a notice is about.
public enum NoticeKind: Sendable, Hashable, CaseIterable {
    case finished, update, turnFailed, needsInput

    public init(_ notice: FinishedSession) { self = notice.isUpdate ? .update : .finished }

    public init(_ alert: SessionAlert) { self = alert.isFailure ? .turnFailed : .needsInput }

    /// A notice's generation: milliseconds since 1970 of when it appeared. A dismissal names the generation it saw.
    public static func generation(of date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000).rounded(.down))
    }
}

/// No extension: what the app does on its own.
extension AppExtension? {
    @MainActor var section: MenuSection { self?.menuSection ?? .comingSoon }
}
