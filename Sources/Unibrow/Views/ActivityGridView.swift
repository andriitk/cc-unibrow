import UnibrowCore
import SwiftUI

/// The activity grid in the menu: GitHub-style squares, one per day, coloured by the day's prompts; pointing
/// at a day shows its prompts, tool calls and sessions on the line below (and as its tooltip). It draws an
/// `ActivityGrid`; the model is rebuilt only when the totals or the day change, not on hover.
struct ActivityGridView: View {
    let grid: ActivityGrid?

    @State private var hovered: ActivityGrid.Cell?
    @Environment(\.colorScheme) private var colorScheme

    static let cell: CGFloat = 9
    static let gap: CGFloat = 2
    private static let labelWidth: CGFloat = 26
    /// The weekday labels start in the menu's title column (measured on macOS 27: 31 pt, after the checkmark column;
    /// the section headers sit there too), not at the menu's edge.
    private static let leading: CGFloat = {
        if #available(macOS 27, *) { return 31 }
        return 14
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let grid {
                months(grid)
                HStack(alignment: .top, spacing: Self.gap) {
                    weekdays(grid)
                    ForEach(Array(grid.weeks.enumerated()), id: \.offset) { _, week in
                        VStack(spacing: Self.gap) {
                            ForEach(0..<7, id: \.self) { row in square(week[row]) }
                        }
                    }
                }
                HStack(spacing: 6) {
                    Text(hovered?.detail ?? grid.headline)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    legend
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                Text("Counting activity…").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.leading, Self.leading)
        .padding(.trailing, 14)
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(grid?.accessibilitySummary ?? "Counting activity")
    }

    private func months(_ grid: ActivityGrid) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear.frame(height: 11)
            ForEach(grid.months, id: \.column) { label in
                Text(label.title)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    .offset(x: Self.labelWidth + Self.gap + CGFloat(label.column) * (Self.cell + Self.gap))
            }
        }
    }

    private func weekdays(_ grid: ActivityGrid) -> some View {
        VStack(alignment: .leading, spacing: Self.gap) {
            ForEach(Array(grid.weekdays.enumerated()), id: \.offset) { _, name in
                Text(name)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .frame(width: Self.labelWidth, height: Self.cell, alignment: .leading)
            }
        }
    }

    @ViewBuilder private func square(_ cell: ActivityGrid.Cell?) -> some View {
        if let cell {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(color(level: cell.level))
                .overlay {
                    if cell.isToday {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.55), lineWidth: 1)
                    }
                }
                .frame(width: Self.cell, height: Self.cell)
                .help(cell.detail)
                .onHover { inside in
                    if inside {
                        hovered = cell
                    } else if hovered == cell {
                        hovered = nil
                    }
                }
        } else {
            Color.clear.frame(width: Self.cell, height: Self.cell)
        }
    }

    private var legend: some View {
        HStack(spacing: Self.gap) {
            Text("Less")
            ForEach(0...ActivityGrid.maxLevel, id: \.self) { level in
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(color(level: level))
                    .frame(width: Self.cell, height: Self.cell)
            }
            Text("More")
        }
        .fixedSize()
        .accessibilityHidden(true)
    }

    /// Brand amber (`#F89A22`) in four steps; an empty day is a faint square. Solid colours, mixed over
    /// a fixed grey: translucent squares took the colour of the real menu's material,
    /// which on macOS 27 is darker (#202020) than the render's #303030, so every level looked muted (owner
    /// 2026-11-23; measured in a real NSMenu: level 1 rgb 102,71,38 translucent vs 112,82,44 designed).
    private func color(level: Int) -> Color {
        let dark = colorScheme == .dark
        let base: Double = dark ? 48 : 239
        guard level > 0 else {
            let grey = dark ? Self.mix(base, 255, 0.14) : Self.mix(base, 0, 0.09)
            return Color(red: grey / 255, green: grey / 255, blue: grey / 255)
        }
        let steps: [Double] = [0.32, 0.55, 0.78, 1.0]
        let step = steps[min(level, steps.count) - 1]
        return Color(
            red: Self.mix(base, 0xF8, step) / 255, green: Self.mix(base, 0x9A, step) / 255,
            blue: Self.mix(base, 0x22, step) / 255)
    }

    private static func mix(_ from: Double, _ to: Double, _ amount: Double) -> Double { from + (to - from) * amount }
}
