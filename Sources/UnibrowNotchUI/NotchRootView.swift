public import SwiftUI
import UnibrowCore

/// Coordinate space of the panel canvas, used to report the island frame.
private let canvasSpace = "unibrow.canvas"

/// The whole island: grows out of the notch, shows a pending count, peeks at
/// new requests and expands into the request list on hover.
///
/// The host puts it in a panel at the top of the screen, keeps `island`
/// current (notch size, hover) and sets `\.beginTyping` so text fields can
/// take the keyboard.
public struct NotchRootView: View {
    let model: any NotchHost
    let island: IslandState

    public init(model: any NotchHost, island: IslandState) {
        self.model = model
        self.island = island
    }

    private enum Mode: Equatable {
        case hidden, compact, peek, expanded
    }

    private enum Metrics {
        static let shoulder: CGFloat = 6
        static let peekWidth: CGFloat = 380
        static let expandedWidth: CGFloat = 500
    }

    private var mode: Mode {
        if !model.hasContent { return .hidden }
        if island.isExpanded { return .expanded }
        if model.peek != nil { return .peek }
        return .compact
    }

    @Environment(\.notchArtwork) private var artwork

    /// A wing's width, set by the artwork.
    private var wing: CGFloat { artwork.wingWidth }

    private var width: CGFloat {
        let notch = island.notchSize.width
        switch mode {
        case .hidden: return notch
        case .compact: return notch + 2 * wing
        case .peek: return max(notch + 2 * wing, Metrics.peekWidth)
        case .expanded: return max(notch + 2 * wing, Metrics.expandedWidth)
        }
    }

    public var body: some View {
        island(content)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .coordinateSpace(.named(canvasSpace))
            .environment(\.colorScheme, .dark)
            .animation(.spring(response: 0.38, dampingFraction: 0.8), value: mode)
            .animation(.spring(response: 0.32, dampingFraction: 0.85), value: model.queue.count)
            .animation(.spring(response: 0.32, dampingFraction: 0.85), value: model.finished.count)
            .animation(.spring(response: 0.32, dampingFraction: 0.85), value: model.alerts.count)
    }


    private func island(_ content: some View) -> some View {
        // On a Mac with a Dynamic Island the island is a pill under the top edge, rounded all round;
        // under a notch it hangs from the edge, with shoulders where it meets the menu bar.
        let floats = island.cutout == .island
        let shoulder = floats ? 0 : Metrics.shoulder
        let radius: CGFloat =
            mode == .expanded ? 22 : (mode == .peek ? 18 : (floats ? island.bandHeight / 2 : island.notchSize.height / 2.4))
        let shape = floats
            ? AnyShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            : AnyShape(IslandShape(shoulderRadius: shoulder, bottomRadius: radius))

        return content
            .frame(width: width - 2 * shoulder)
            .padding(.horizontal, shoulder)
            .background(.black, in: shape)
            .clipShape(shape)
            .shadow(color: .black.opacity(mode == .expanded ? 0.45 : 0), radius: 18, y: 8)
            .opacity(mode == .hidden ? 0 : 1)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .named(canvasSpace))
            } action: { frame in
                island.islandFrame = frame
            }
            .onChange(of: mode == .hidden) { _, hidden in
                if hidden { island.isExpanded = false }
            }
            .padding(.top, floats ? ScreenCutout.islandTopGap : 0)
    }

    @ViewBuilder
    private var content: some View {
        VStack(spacing: 0) {
            wings
                .frame(height: island.bandHeight)

            switch mode {
            case .peek:
                Group {
                    switch model.peek {
                    case .request(let request):
                        PeekRow(request: request)
                    case .alert(let alert):
                        AlertPeekRow(alert: alert)
                    case .finished(let notice):
                        FinishedPeekRow(notice: notice)
                    case nil:
                        EmptyView()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
                .transition(.opacity.combined(with: .move(edge: .top)))
            case .expanded:
                RequestListView(model: model)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            case .hidden, .compact:
                EmptyView()
            }
        }
    }

    /// The strips left and right of the camera housing: the artwork's
    /// drawing on the left, the indicator on the right.
    private var wings: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                if let indicator = model.indicator {
                    artwork.draw(.wing(indicator, expanded: mode == .expanded))
                        .accessibilityHidden(true)
                }
                if mode == .expanded {
                    Text("Claude Code")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 12)

            Spacer(minLength: island.notchSize.width)

            Group {
                if let indicator = model.indicator {
                    IndicatorBadge(indicator: indicator)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 12)
        }
    }
}

// MARK: - Pieces

private struct ElicitationPeekRow: View {
    let request: PendingRequest
    let elicitation: ElicitationRequest

    var body: some View {
        HStack(spacing: 10) {
            RowMark(slot: .request(request))
            VStack(alignment: .leading, spacing: 2) {
                Text("\(request.projectName) · \(elicitation.serverName)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
                Text(elicitation.message.isEmpty ? "An MCP server asks for input" : elicitation.message)
                    .font(.system(size: 12))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 0)
        }
    }
}

private struct FinishedPeekRow: View {
    let notice: FinishedSession

    var body: some View {
        HStack(spacing: 10) {
            RowMark(slot: NotchArtwork.Slot(notice))
            VStack(alignment: .leading, spacing: 2) {
                Text("\(notice.projectName) · \(notice.isUpdate ? "Update" : "Done")")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
                Text(notice.updateLine ?? notice.summary ?? "Claude finished and is waiting for you")
                    .font(.system(size: 12))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 0)
        }
    }
}

private struct AlertPeekRow: View {
    let alert: SessionAlert

    var body: some View {
        HStack(spacing: 10) {
            RowMark(slot: NotchArtwork.Slot(alert))
            VStack(alignment: .leading, spacing: 2) {
                Text(alert.projectName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
                Text(alert.headline)
                    .font(.system(size: 12))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 0)
        }
    }
}

private struct PeekRow: View {
    let request: PendingRequest

    var body: some View {
        if let elicitation = request.elicitation {
            ElicitationPeekRow(request: request, elicitation: elicitation)
        } else {
            toolRow
        }
    }

    @ViewBuilder
    private var toolRow: some View {
        let summary = ToolSummary(toolName: request.toolName, input: request.toolInput, cwd: request.cwd)
        HStack(spacing: 10) {
            RowMark(slot: .request(request))
            VStack(alignment: .leading, spacing: 2) {
                Text("\(request.projectName) · \(summary.title)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
                Text(summary.headline)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
        }
    }
}

/// The right wing: a capsule with the count, ✓, ! or the update mark.
private struct IndicatorBadge: View {
    let indicator: NotchIndicator

    var body: some View {
        label
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.black)
            .padding(.horizontal, 7)
            .frame(minWidth: 20, minHeight: 18)
            .background(tint, in: Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibility)
    }

    @ViewBuilder private var label: some View {
        switch indicator {
        case .waiting(let count): Text("\(count)").contentTransition(.numericText())
        case .failure: Text("!")
        case .done: Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy))
        case .update: Image(systemName: "ellipsis").font(.system(size: 9, weight: .heavy))
        }
    }

    private var tint: Color {
        switch indicator {
        case .waiting: .orange
        // The red of a failed session's card (`AlertSection`).
        case .failure: Color(red: 1, green: 0.35, blue: 0.32)
        case .done: .green
        case .update: NotchIndicator.updateTint
        }
    }

    private var accessibility: String {
        switch indicator {
        case .waiting(let count): count == 1 ? "1 item needs you" : "\(count) items need you"
        case .failure: "A session failed"
        case .done: "A session finished"
        case .update: "Claude Code replied; background work goes on"
        }
    }
}

extension NotchIndicator {
    /// The calm blue of an update: lower than green, nothing to do.
    static let updateTint = Color(red: 0.36, green: 0.62, blue: 1)
}
