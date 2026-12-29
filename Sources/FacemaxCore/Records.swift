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
    public static func string(for date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    public static func date(from key: String, calendar: Calendar = .current) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}
