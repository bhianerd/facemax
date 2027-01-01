import Foundation

/// Made-up histories for tests and preview images. Never used for real scoring.
public enum Simulation {
    struct RNG {
        var state: UInt64
        mutating func next() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double((state >> 11) & ((1 << 53) - 1)) / Double(1 << 53)
        }
        /// Roughly normal, mean 0, sd 1.
        mutating func gaussian() -> Double { (0..<6).map { _ in next() }.reduce(0, +) - 3 }
    }

    /// A steady person's typical readings.
    public static let typical: [Metric: (mean: Double, sd: Double)] = [
        .redness: (12, 0.8), .texture: (2.0, 0.15), .spotFraction: (0.010, 0.003), .underEyeShadow: (0.10, 0.015),
        .beardDensity: (0.20, 0.02), .cheekStubble: (1.1, 0.06), .browGap: (0.06, 0.012),
        .hairHeight: (0.30, 0.015), .hairRoughness: (0.012, 0.003),
        .shoulderTilt: (0.5, 1.0), .neckRatio: (0.55, 0.02), .faceToShoulder: (0.42, 0.012), .headRoll: (0.0, 1.5),
    ]

    /// Builds records day by day, scoring each against the days before it.
    /// - Parameters:
    ///   - drift: per-metric change added linearly from `driftStart` to the last day.
    public static func history(days: Int, start: Date = Date(timeIntervalSince1970: 1_798_761_600),
                               seed: UInt64 = 7, driftStart: Int? = nil,
                               drift: [Metric: Double] = [:], calendar: Calendar = DayKey.calendar) -> [DayRecord] {
        var rng = RNG(state: seed)
        var records: [DayRecord] = []
        for i in 0..<days {
            let date = calendar.date(byAdding: .day, value: i, to: start) ?? start
            let day = DayKey.string(for: date, calendar: calendar)
            var m = FaceReading(quality: 0.7 + 0.1 * rng.next(), brightness: 0.5 + 0.1 * rng.next(),
                                leftEye: Point2(x: 0.45, y: 0.4), rightEye: Point2(x: 0.55, y: 0.4))
            for metric in Metric.allCases {
                guard let t = typical[metric] else { continue }
                var v = t.mean + t.sd * rng.gaussian()
                if let start = driftStart, i >= start, let total = drift[metric] {
                    v += total * Double(i - start + 1) / Double(max(days - start, 1))
                }
                m[metric] = v
            }
            let report = Scorer.report(day: day, today: m, previous: records)
            records.append(DayRecord(day: day, capturedAt: date, photoFile: "\(day).jpg", measurement: m, report: report))
        }
        return records
    }
}
