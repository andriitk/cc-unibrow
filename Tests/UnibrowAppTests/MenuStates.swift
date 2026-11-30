@testable import UnibrowApp

/// Menu states for tests.
@MainActor
enum MenuStates {
    static let plain = StatusMenu.MenuState(
        isPaused: false, pending: 0, problems: [], claude: .nothingToOffer, playsSound: false, sound: .system,
        showsFinishedSessions: true, windowFocusEnabled: false, launchAtLogin: false, version: "0.4.8",
        update: .idle)
}
