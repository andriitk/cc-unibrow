import SwiftUI

/// The sound choice under "Play Sound": one line, a note and a capsule per sound; the chosen one is
/// filled and checked. A click picks and plays the sound; the menu stays open so the next one can be tried.
struct SoundPickerRow: View {
    let selected: NotchSound
    let onPick: (NotchSound) -> Void

    /// Starts in the menu's title column, like the activity grid (measured on macOS 27: 31 pt).
    private static let leading: CGFloat = {
        if #available(macOS 27, *) { return 31 }
        return 14
    }()

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "music.note")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.trailing, 2)
                .accessibilityHidden(true)
            ForEach(NotchSound.allCases) { sound in
                capsule(sound)
            }
        }
        .padding(.leading, Self.leading)
        .padding(.trailing, 14)
        .padding(.vertical, 4)
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sound")
    }

    private func capsule(_ sound: NotchSound) -> some View {
        let isSelected = sound == selected
        return Button {
            onPick(sound)
        } label: {
            HStack(spacing: 3) {
                if isSelected {
                    Image(systemName: "checkmark").font(.system(size: 8, weight: .heavy))
                }
                Text(sound.title)
                    .lineLimit(1)
            }
            // Never shortened: the menu takes the width the row needs.
            .fixedSize()
            .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
            .padding(.horizontal, 8)
            .frame(height: 20)
            .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .background(
                Capsule().fill(isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary))
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(sound.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
