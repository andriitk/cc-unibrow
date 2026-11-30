import SwiftUI

/// The steps of work in progress: one segment per step, the running one lit and breathing, its name under it.
struct DialogProgressBar: View {
    let progress: UnibrowDialog.Progress

    @State private var isDim = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            ForEach(Array(progress.steps.enumerated()), id: \.offset) { index, step in
                VStack(alignment: .leading, spacing: 8) {
                    Capsule()
                        .fill(index <= progress.current ? DialogTheme.amber.color : DialogTheme.ghost.color)
                        .frame(height: 4)
                        .opacity(index == progress.current && isDim ? 0.5 : 1)
                    Text(step)
                        .font(.callout.weight(index == progress.current ? .semibold : .regular))
                        .foregroundStyle(
                            index == progress.current ? DialogTheme.title.color : DialogTheme.quiet.color)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onAppear(perform: startBreathing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Progress")
        .accessibilityValue(spokenValue)
    }

    private var spokenValue: String {
        guard progress.steps.indices.contains(progress.current) else { return "" }
        return "Step \(progress.current + 1) of \(progress.steps.count): \(progress.steps[progress.current])"
    }

    /// The running segment fades in and out; with Reduce Motion it stays lit.
    private func startBreathing() {
        guard !reduceMotion else { return }
        withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { isDim = true }
    }
}
