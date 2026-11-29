import AppKit

/// The sound a new notch request plays when "Play Sound" is on: the system's Tink, as before, or one
/// of Unibrow's own short sounds (`Sounds/*.caf`, made by `scripts/make_sounds.py`). The stored raw values never
/// change (`system` is shown as "Tink").
enum NotchSound: String, CaseIterable, Identifiable, Sendable {
    case system, pop, chime, drop, hud, powerUp

    var id: String { rawValue }

    /// The name in the menu.
    var title: String {
        switch self {
        case .system: "Tink"
        case .pop: "Pop"
        case .chime: "Chime"
        case .drop: "Drop"
        case .hud: "HUD"
        case .powerUp: "Power Up"
        }
    }

    /// The file in `Sounds/` for Unibrow's own; `nil` for the system's.
    var fileName: String? {
        switch self {
        case .system: nil
        case .pop: "Pop"
        case .chime: "Chime"
        case .drop: "Drop"
        case .hud: "HUD"
        case .powerUp: "PowerUp"
        }
    }
}

/// Plays notch sounds. Each sound is loaded once, on first use, and reused; a sound that is still playing restarts.
@MainActor
final class NotchSoundPlayer {
    private var loaded: [NotchSound: NSSound] = [:]

    func play(_ sound: NotchSound) {
        guard let player = loaded[sound] ?? load(sound) else { return }
        loaded[sound] = player
        if player.isPlaying { player.stop() }
        player.play()
    }

    private func load(_ sound: NotchSound) -> NSSound? {
        guard let fileName = sound.fileName else { return NSSound(named: "Tink") }
        return Bundle.main.url(forResource: fileName, withExtension: "caf")
            .flatMap { NSSound(contentsOf: $0, byReference: true) }
    }
}
