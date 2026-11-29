public import Foundation

/// The Mac menu's activity grid as data: GitHub-style weeks of days, the newest week on the right, one row
/// per weekday in the user's calendar order; a cell's level follows the day's prompts. The view only draws it.
public struct ActivityGrid: Equatable, Sendable {
    /// One day.
    public struct Cell: Equatable, Sendable {
        /// The day.
        public let day: ActivityDay
        /// Its counts (zero when nothing happened).
        public let totals: ActivityTotals
        /// 0 (nothing) … 4 (the busiest day of the span): ``ActivityGrid/level(_:busiest:)`` of the prompts.
        public let level: Int
        /// "Thu, Nov 19: 47 prompts · 405 tool calls · 15 sessions".
        public let detail: String
        /// Today's cell.
        public let isToday: Bool
    }

    /// A month name over the week it starts in.
    public struct MonthLabel: Equatable, Sendable {
        /// The column (week) it stands over.
        public let column: Int
        /// "Nov".
        public let title: String
    }

    /// The highest level.
    public static let maxLevel = 4

    /// Weeks, oldest first; each has seven slots in weekday order, `nil` for the days after today.
    public let weeks: [[Cell?]]
    /// Month names, at least three columns apart.
    public let months: [MonthLabel]
    /// One label per row: the short names of Monday, Wednesday and Friday, empty for the other rows.
    public let weekdays: [String]
    /// "312 prompts in the last 26 weeks" (or "No prompts in the last 26 weeks").
    public let headline: String
    /// The whole grid in one sentence, for VoiceOver.
    public let accessibilitySummary: String

    /// The grid of the `weeks` weeks that end with the week of `now`.
    public init(
        snapshot: ActivitySnapshot, now: Date, calendar: Calendar, weeks: Int, locale: Locale = .autoupdatingCurrent
    ) {
        let weeks = max(1, min(weeks, ActivitySnapshot.maxDays / 7))
        var calendar = calendar
        calendar.locale = locale
        let today = ActivityDay(now, calendar: calendar)
        let startOfWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        let first = calendar.date(byAdding: .day, value: -7 * (weeks - 1), to: startOfWeek) ?? startOfWeek

        var days: [[(ActivityDay, ActivityTotals)?]] = []
        for column in 0..<weeks {
            var week: [(ActivityDay, ActivityTotals)?] = []
            for row in 0..<7 {
                guard let date = calendar.date(byAdding: .day, value: column * 7 + row, to: first),
                    let day = ActivityDay(date, calendar: calendar), today.map({ day <= $0 }) ?? true
                else {
                    week.append(nil)
                    continue
                }
                week.append((day, snapshot.days[day] ?? ActivityTotals()))
            }
            days.append(week)
        }
        let shown = days.flatMap { $0.compactMap { $0 } }
        let busiest = shown.map(\.1.prompts).max() ?? 0
        let format = Self.dayFormat(calendar: calendar, locale: locale)
        self.weeks = days.map { week in
            week.map { slot in
                slot.map { day, totals in
                    Cell(
                        day: day, totals: totals, level: Self.level(totals.prompts, busiest: busiest),
                        detail: Self.detail(day, totals, format: format, calendar: calendar), isToday: day == today)
                }
            }
        }
        months = Self.monthLabels(days.map { $0.compactMap { $0?.0 } }, calendar: calendar, locale: locale)
        weekdays = (0..<7).map { row in
            let weekday = (calendar.firstWeekday - 1 + row) % 7 + 1 // 1 = Sunday
            return [2, 4, 6].contains(weekday) ? calendar.shortWeekdaySymbols[weekday - 1] : ""
        }

        let prompts = shown.reduce(0) { $0 + $1.1.prompts }
        let active = shown.count { $0.1.prompts > 0 }
        let span = weeks == 1 ? "the last week" : "the last \(weeks) weeks"
        headline = prompts == 0 ? "No prompts in \(span)" : "\(Self.count(prompts, "prompt")) in \(span)"
        var summary = "Activity, \(span): "
        if prompts == 0 {
            summary += "no prompts."
        } else {
            summary += "\(Self.count(prompts, "prompt")) on \(Self.count(active, "day"))."
            if let top = shown.max(by: { $0.1.prompts < $1.1.prompts || ($0.1.prompts == $1.1.prompts && $0.0 > $1.0) }
            ),
                let date = top.0.date(in: calendar)
            {
                summary += " Busiest: \(date.formatted(format)), \(Self.count(top.1.prompts, "prompt"))."
            }
        }
        if let today, let totals = shown.first(where: { $0.0 == today })?.1 {
            summary += " Today: \(Self.count(totals.prompts, "prompt"))."
        }
        accessibilitySummary = summary
    }

    /// 0 for no prompts; otherwise 1…4 in equal steps up to the busiest day of the span (which is 4).
    public static func level(_ prompts: Int, busiest: Int) -> Int {
        guard prompts > 0, busiest > 0 else { return 0 }
        let scaled = (prompts * maxLevel + busiest - 1) / busiest // ceil(4 × prompts / busiest)
        return min(maxLevel, max(1, scaled))
    }

    /// One day in words: "Thu, Nov 19: 47 prompts · 405 tool calls · 15 sessions", "… : No activity".
    public static func detail(_ day: ActivityDay, _ totals: ActivityTotals, calendar: Calendar, locale: Locale)
        -> String
    {
        detail(day, totals, format: dayFormat(calendar: calendar, locale: locale), calendar: calendar)
    }

    private static func detail(
        _ day: ActivityDay, _ totals: ActivityTotals, format: Date.FormatStyle, calendar: Calendar
    ) -> String {
        let name = day.date(in: calendar)?.formatted(format) ?? day.description
        guard totals != ActivityTotals() else { return "\(name): No activity" }
        let parts = [
            count(totals.prompts, "prompt"), count(totals.toolCalls, "tool call"), count(totals.sessions, "session"),
        ]
        return "\(name): " + parts.joined(separator: " · ")
    }

    private static func dayFormat(calendar: Calendar, locale: Locale) -> Date.FormatStyle {
        var format = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
        format.calendar = calendar
        format.timeZone = calendar.timeZone
        format.locale = locale
        return format
    }

    private static func count(_ value: Int, _ noun: String) -> String {
        "\(value.formatted()) \(noun)\(value == 1 ? "" : "s")"
    }

    /// A label over each week that holds a month's first day, when it is at least three columns from the previous one
    /// (the first column's month too, if the next label is far enough).
    private static func monthLabels(_ weeks: [[ActivityDay]], calendar: Calendar, locale: Locale) -> [MonthLabel] {
        var symbols = calendar.shortMonthSymbols
        if symbols.count != 12 { symbols = (1...12).map { String($0) } }
        var labels: [MonthLabel] = []
        for (column, week) in weeks.enumerated() {
            let starts = week.first { $0.day == 1 } ?? (column == 0 ? week.first : nil)
            guard let starts else { continue }
            if let last = labels.last, column - last.column < 3 {
                // The first column's month gives way to a real month start right after it.
                if last.column == 0, week.contains(where: { $0.day == 1 }) {
                    labels[labels.count - 1] = .init(
                        column: column, title: symbols[starts.month - 1])
                }
                continue
            }
            labels.append(MonthLabel(column: column, title: symbols[starts.month - 1]))
        }
        return labels
    }
}
