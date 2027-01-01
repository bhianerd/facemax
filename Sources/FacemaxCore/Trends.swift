import Foundation

public enum Trends {
    /// Days looked at for "letting things go".
    public static let recentWindow = 7
    /// A metric counts as slipping when it was well past your usual on this many recent days.
    static let slipDaysNeeded = 4
    static let slipDeviation = 1.0
    /// A category counts as slipping when its weekly average drops this far below the weeks before.
    static let categoryDrop = 6.0

    /// Gentle notes for things that have drifted over the last week, at most one per category.
    /// - Parameters:
    ///   - today: today's report (its own slip notes are ignored).
    ///   - day: today's day key. The category check uses calendar days from it.
    ///   - previous: earlier records, oldest first, not including today.
    public static func slipNotes(today: DailyReport, day: String, previous: [DayRecord]) -> [SlipNote] {
        let recentPrevious = previous.suffix(recentWindow - 1).compactMap(\.report)
        let recent = recentPrevious + [today]
        guard recent.count >= slipDaysNeeded else { return [] }

        var notes: [SlipNote] = []
        for category in ScoreCategory.allCases {
            // Metric-level: the same thing past your usual on most recent days, including today.
            var worst: (Metric, Int, Double)?
            for metric in Metric.allCases where metric.category == category {
                guard let todayD = today.deviation(metric), todayD >= TipLibrary.tipThreshold else { continue }
                let days = recent.filter { ($0.deviation(metric) ?? 0) >= slipDeviation }.count
                guard days >= slipDaysNeeded else { continue }
                if worst == nil || days > worst!.1 || (days == worst!.1 && todayD > worst!.2) {
                    worst = (metric, days, todayD)
                }
            }
            if let worst {
                notes.append(SlipNote(category: category, text: TipLibrary.slipText(for: worst.0)))
                continue
            }

            // Category-level: the last 7 calendar days versus the 4 weeks before them,
            // so skipped days can't stretch either group across months.
            let windows = categoryWindows(day: day, previous: previous)
            let recentScores = (windows.recent + [today]).compactMap { $0.score(category) }.map(Double.init)
            let olderScores = windows.older.compactMap { $0.score(category) }.map(Double.init)
            guard recentScores.count >= slipDaysNeeded, olderScores.count >= 5 else { continue }
            if Stats.mean(olderScores) - Stats.mean(recentScores) >= categoryDrop {
                notes.append(SlipNote(category: category, text: TipLibrary.categorySlipText(for: category)))
            }
        }
        return notes
    }

    /// Earlier reports from the 6 days before `day`, and from the 28 days before those.
    /// Falls back to photo counts when the day key can't be read.
    static func categoryWindows(day: String, previous: [DayRecord]) -> (recent: [DailyReport], older: [DailyReport]) {
        guard DayKey.date(from: day) != nil else {
            return (previous.suffix(recentWindow - 1).compactMap(\.report),
                    previous.dropLast(recentWindow - 1).suffix(28).compactMap(\.report))
        }
        var recent: [DailyReport] = []
        var older: [DailyReport] = []
        for record in previous {
            guard let report = record.report, let ago = DayKey.daysBetween(record.day, day) else { continue }
            if (1..<recentWindow).contains(ago) {
                recent.append(report)
            } else if (recentWindow..<(recentWindow + 28)).contains(ago) {
                older.append(report)
            }
        }
        return (recent, older)
    }

    public struct Point: Equatable, Sendable, Identifiable {
        public var id: String { "\(category.rawValue)-\(day)" }
        public var day: String
        public var date: Date
        public var category: ScoreCategory
        public var score: Double
    }

    /// Daily scores per category, oldest first.
    public static func daily(_ records: [DayRecord], calendar: Calendar = DayKey.calendar) -> [Point] {
        records.flatMap { record -> [Point] in
            guard let report = record.report, let date = DayKey.date(from: record.day, calendar: calendar) else { return [] }
            return ScoreCategory.allCases.compactMap { category in
                report.score(category).map { Point(day: record.day, date: date, category: category, score: Double($0)) }
            }
        }
    }

    /// Rolling average over the last `window` photos, per category. This is the line to watch:
    /// single days bounce around with light and sleep.
    public static func rolling(_ records: [DayRecord], window: Int = 7, calendar: Calendar = DayKey.calendar) -> [Point] {
        let points = daily(records, calendar: calendar)
        var out: [Point] = []
        for category in ScoreCategory.allCases {
            let series = points.filter { $0.category == category }
            for i in series.indices {
                let slice = series[max(0, i - window + 1)...i].map(\.score)
                var p = series[i]
                p.score = Stats.mean(Array(slice))
                out.append(p)
            }
        }
        return out
    }

    /// The 7 calendar days ending on the latest photo versus the 7 days before them, per category.
    /// Nil unless each week has at least 3 scored photos.
    public static func weekOverWeek(_ records: [DayRecord], category: ScoreCategory) -> Double? {
        guard let latest = records.map(\.day).max() else { return nil }
        var thisWeek: [Double] = []
        var lastWeek: [Double] = []
        for record in records {
            guard let score = record.report?.score(category), let ago = DayKey.daysBetween(record.day, latest) else { continue }
            if (0..<7).contains(ago) { thisWeek.append(Double(score)) } else if (7..<14).contains(ago) { lastWeek.append(Double(score)) }
        }
        guard thisWeek.count >= 3, lastWeek.count >= 3 else { return nil }
        return Stats.mean(thisWeek) - Stats.mean(lastWeek)
    }
}
