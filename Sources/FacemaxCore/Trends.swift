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
    ///   - previous: earlier records, oldest first, not including today.
    public static func slipNotes(today: DailyReport, previous: [DayRecord]) -> [SlipNote] {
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

            // Category-level: this week's average versus the few weeks before.
            let olderReports = previous.dropLast(recentWindow - 1).suffix(28).compactMap(\.report)
            let recentScores = recent.compactMap { $0.score(category) }.map(Double.init)
            let olderScores = olderReports.compactMap { $0.score(category) }.map(Double.init)
            guard recentScores.count >= slipDaysNeeded, olderScores.count >= 5 else { continue }
            if Stats.mean(olderScores) - Stats.mean(recentScores) >= categoryDrop {
                notes.append(SlipNote(category: category, text: TipLibrary.categorySlipText(for: category)))
            }
        }
        return notes
    }

    public struct Point: Equatable, Sendable, Identifiable {
        public var id: String { "\(category.rawValue)-\(day)" }
        public var day: String
        public var date: Date
        public var category: ScoreCategory
        public var score: Double
    }

    /// Daily scores per category, oldest first.
    public static func daily(_ records: [DayRecord], calendar: Calendar = .current) -> [Point] {
        records.flatMap { record -> [Point] in
            guard let report = record.report, let date = DayKey.date(from: record.day, calendar: calendar) else { return [] }
            return ScoreCategory.allCases.compactMap { category in
                report.score(category).map { Point(day: record.day, date: date, category: category, score: Double($0)) }
            }
        }
    }

    /// Rolling average over the last `window` photos, per category. This is the line to watch:
    /// single days bounce around with light and sleep.
    public static func rolling(_ records: [DayRecord], window: Int = 7, calendar: Calendar = .current) -> [Point] {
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

    /// This week versus last week, per category. Nil when there isn't enough data.
    public static func weekOverWeek(_ records: [DayRecord], category: ScoreCategory) -> Double? {
        let scores = records.compactMap { $0.report?.score(category) }.map(Double.init)
        guard scores.count >= 10 else { return nil }
        let thisWeek = scores.suffix(7)
        let lastWeek = scores.dropLast(7).suffix(7)
        guard lastWeek.count >= 3 else { return nil }
        return Stats.mean(Array(thisWeek)) - Stats.mean(Array(lastWeek))
    }
}
