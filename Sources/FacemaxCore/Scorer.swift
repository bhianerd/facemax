import Foundation

public enum Scorer {
    /// A typical day at your usual standard scores about this.
    static let usualScore = 88.0
    /// Deviations inside this band are treated as noise.
    static let deadband = 0.3

    /// Scores today's photo against your own history.
    /// - Parameters:
    ///   - day: today's day key, used to vary tip wording.
    ///   - today: today's measurement.
    ///   - previous: earlier records, oldest first, not including today.
    public static func report(day: String, today: FaceReading, previous: [DayRecord]) -> DailyReport {
        let history = previous.map(\.measurement)
        var baseline = Baseline(history: history)
        let usedDays = baseline.count
        if usedDays < Baseline.minimumDays {
            // Still learning: compare with everything so far, including today,
            // so early scores sit near "usual" instead of swinging around.
            baseline = Baseline(history: history + [today])
        }

        var deviations: [String: Double] = [:]
        for metric in Metric.allCases {
            guard let value = today[metric], var d = baseline.deviation(metric, value: value) else { continue }
            d = min(max(d, -3), 4)
            if today.isLowLight && metric.lightingSensitive { d *= 0.5 }
            deviations[metric.rawValue] = d
        }

        var scores: [String: Int] = [:]
        for category in ScoreCategory.allCases {
            var total = 0.0
            var weights = 0.0
            for metric in Metric.allCases where metric.category == category {
                guard let d = deviations[metric.rawValue] else { continue }
                total += metricScore(d) * metric.weight
                weights += metric.weight
            }
            if weights > 0 { scores[category.rawValue] = Int((total / weights).rounded()) }
        }

        let partial = DailyReport(scores: scores, deviations: deviations,
                                  tip: Tip(category: nil, metric: nil, text: ""),
                                  slipping: [], baselineDays: usedDays, lowLight: today.isLowLight)
        let slipping = Trends.slipNotes(today: partial, day: day, previous: previous)
        let tip = TipLibrary.pick(day: day, report: partial)
        return DailyReport(scores: scores, deviations: deviations, tip: tip, slipping: slipping,
                           baselineDays: usedDays, lowLight: today.isLowLight)
    }

    /// 0...100 for one metric. Slipping costs more than improving earns, so the
    /// score doesn't reward chasing tiny gains.
    static func metricScore(_ d: Double) -> Double {
        let worse = max(d - deadband, 0)
        let better = min(max(-d - deadband, 0), 3)
        return min(max(usualScore - 10 * worse + 4 * better, 40), 100)
    }
}
