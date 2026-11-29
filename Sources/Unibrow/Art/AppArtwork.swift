import UnibrowNotchUI

#if !UNIBROW_ART
/// The drawings the app's notch shows. The source in this repository draws
/// the Claude Code glyph everywhere. The released app shows a set of licensed
/// drawings instead: they may be shown in the app but not redistributed, so
/// they are not in this repository. `scripts/fetch-art.sh` puts them in
/// `Art/Private`, and `scripts/build-app.sh` then builds with `UNIBROW_ART`,
/// which switches this definition for theirs. A plain `swift build` never
/// uses them.
enum AppArtwork {
    @MainActor static let notch: NotchArtwork = .claudeCodeGlyph
}
#endif
