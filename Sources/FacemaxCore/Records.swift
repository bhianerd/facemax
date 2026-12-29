import Foundation

public struct Tip: Codable, Equatable, Sendable {
    public var category: ScoreCategory?
    public var metric: Metric?
    public var text: String
    public init(category: ScoreCategory?, metric: Metric?, text: String) {
        self.category = category
        self.metric = metric
        self.text = text
    }
}

/// A gentle note that something has drifted from your usual over the last week.
public struct SlipNote: Codable, Equatable, Sendable {
    public var category: ScoreCategory
    public var text: String
    public init(category: ScoreCategory, text: String) {
        self.category = category
        self.text = text
    }
}

public struct DailyReport: Codable, Equatable, Sendable {
    /// 0...100 per category, keyed by `ScoreCategory.rawValue`. Missing when nothing in the
    /// category could be measured (for example shoulders out of frame).
    public var scores: [String: Int]
    /// Per-metric deviation from your baseline, positive = slipped. Used for tips and slip notes.
    public var deviations: [String: Double]
    public var tip: Tip
    public var slipping: [SlipNote]
    /// How many earlier days the baseline was built from.
    public var baselineDays: Int
    public var lowLight: Bool

    public init(scores: [String: Int], deviations: [String: Double], tip: Tip,
                slipping: [SlipNote], baselineDays: Int, lowLight: Bool) {
        self.scores = scores
        self.deviations = deviations
        self.tip = tip
        self.slipping = slipping
        self.baselineDays = baselineDays
        self.lowLight = lowLight
    }

    public func score(_ category: ScoreCategory) -> Int? { scores[category.rawValue] }
    public func deviation(_ metric: Metric) -> Double? { deviations[metric.rawValue] }
    public var isLearning: Bool { baselineDays < Baseline.minimumDays }
}

public struct DayRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: String { day }
    /// Local calendar day, yyyy-MM-dd.
    public var day: String
    public var capturedAt: Date
    /// File name inside the photos folder.
    public var photoFile: String
    public var measurement: FaceReading
    public var report: DailyReport?

    public init(day: String, capturedAt: Date, photoFile: String,
                measurement: FaceReading, report: DailyReport? = nil) {
        self.day = day
        self.capturedAt = capturedAt
        self.photoFile = photoFile
        self.measurement = measurement
        self.report = report
    }
}

public enum DayKey {
    /// Day keys always use the Gregorian calendar in the Mac's time zone, so they stay unique and
    /// sortable whatever calendar the system is set to (for example one with leap months).
    public static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }

    public static func string(for date: Date, calendar: Calendar = DayKey.calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    public static func date(from key: String, calendar: Calendar = DayKey.calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// Whole days from `from` to `to`, or nil if either key can't be read.
    public static func daysBetween(_ from: String, _ to: String, calendar: Calendar = DayKey.calendar) -> Int? {
        guard let a = date(from: from, calendar: calendar), let b = date(from: to, calendar: calendar) else { return nil }
        return calendar.dateComponents([.day], from: a, to: b).day
    }
}
