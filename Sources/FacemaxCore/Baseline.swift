import Foundation

/// Your own "well-kept" reference for each metric.
///
/// It is built from your recent good-light photos, and it leans toward your better days
/// (a 35th percentile on the worse-is-higher side) instead of the median. That way, if
/// things slowly slip over a few weeks, the baseline doesn't quietly slip with them and
/// the app can still notice it.
public struct Baseline: Sendable {
    public static let minimumDays = 5
    public static let windowDays = 45
    static let keptPercentile = 0.35

    public let reference: [Metric: Double]
    public let spread: [Metric: Double]
    public let count: Int

    /// `history` is oldest first and should not include the photo being scored.
    public init(history: [FaceReading]) {
        let usable = history.filter { !$0.isLowLight }.suffix(Baseline.windowDays)
        count = usable.count
        var ref: [Metric: Double] = [:]
        var spr: [Metric: Double] = [:]
        for metric in Metric.allCases {
            guard case .personal(let minSpread) = metric.reference else { continue }
            let values = usable.compactMap { $0[metric] }
            guard !values.isEmpty else { continue }
            let p = metric.higherIsWorse ? Baseline.keptPercentile : 1 - Baseline.keptPercentile
            ref[metric] = Stats.percentile(values, p)
            spr[metric] = max(Stats.mad(values) * 1.4826, minSpread)
        }
        reference = ref
        spread = spr
    }

    /// How far a value has moved from the baseline, in spreads. Positive means slipped,
    /// negative means better than usual. Nil when there's nothing to compare against yet.
    public func deviation(_ metric: Metric, value: Double) -> Double? {
        switch metric.reference {
        case .absolute(let tolerance, let scale):
            return (abs(value) - tolerance) / scale
        case .personal:
            guard let ref = reference[metric], let s = spread[metric] else { return nil }
            let raw = (value - ref) / s
            return metric.higherIsWorse ? raw : -raw
        }
    }
}

enum Stats {
    static func percentile(_ values: [Double], _ p: Double) -> Double {
        precondition(!values.isEmpty)
        let sorted = values.sorted()
        if sorted.count == 1 { return sorted[0] }
        let pos = p * Double(sorted.count - 1)
        let lo = Int(pos.rounded(.down))
        let hi = min(lo + 1, sorted.count - 1)
        let frac = pos - Double(lo)
        return sorted[lo] + (sorted[hi] - sorted[lo]) * frac
    }

    static func median(_ values: [Double]) -> Double { percentile(values, 0.5) }

    static func mad(_ values: [Double]) -> Double {
        let m = median(values)
        return median(values.map { abs($0 - m) })
    }

    static func mean(_ values: [Double]) -> Double {
        values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }
}
