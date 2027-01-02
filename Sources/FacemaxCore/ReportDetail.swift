import Foundation

/// Plain-language names and explanations for each reading, for the detailed report.
public extension Metric {
    var title: String {
        switch self {
        case .redness: return "Redness"
        case .texture: return "Texture"
        case .spotFraction: return "Spots"
        case .underEyeShadow: return "Under-eye shadow"
        case .beardDensity: return "Beard length"
        case .cheekStubble: return "Cheek line"
        case .browGap: return "Between the brows"
        case .hairHeight: return "Hair length on top"
        case .hairRoughness: return "Hair styling"
        case .shoulderTilt: return "Shoulder level"
        case .neckRatio: return "Head over shoulders"
        case .faceToShoulder: return "Distance from screen"
        case .headRoll: return "Head tilt"
        }
    }

    /// What the camera looks at for this reading, in one sentence.
    var explanation: String {
        switch self {
        case .redness: return "How red your cheeks are compared with your usual."
        case .texture: return "Fine bumps and dryness on cheeks and forehead."
        case .spotFraction: return "Small red spots on cheeks and forehead."
        case .underEyeShadow: return "How much darker under the eyes is than your cheeks."
        case .beardDensity: return "How dark and full the chin and jaw are versus your cheeks."
        case .cheekStubble: return "Stray hair along the beard line on your cheeks."
        case .browGap: return "Growth in the gap between your brows."
        case .hairHeight: return "How far your hair rises above your forehead."
        case .hairRoughness: return "How even the top outline of your hair is."
        case .shoulderTilt: return "How level your shoulders are, in degrees."
        case .neckRatio: return "Whether your head sits over your shoulders or forward of them."
        case .faceToShoulder: return "How close you're leaning toward the screen."
        case .headRoll: return "How far your head tilts to one side, in degrees."
        }
    }

    /// Why this reading can be less reliable, shown next to it.
    var caveat: String? {
        switch self {
        case .redness, .texture, .spotFraction, .underEyeShadow:
            return "Moves with room light and camera white balance."
        case .beardDensity, .browGap:
            return "Shadows from overhead light can read as growth."
        case .hairHeight, .hairRoughness:
            return "Needs the top of your hair in frame."
        case .neckRatio, .faceToShoulder:
            return "Needs both shoulders in frame, away from the edges."
        case .shoulderTilt, .cheekStubble, .headRoll:
            return nil
        }
    }
}

/// Where one reading sits against your usual today.
public enum ReadingStatus: Equatable, Sendable {
    /// `learning`: measured today, but there aren't enough earlier photos with this reading to compare yet.
    case better, usual, above, wellAbove, learning, notMeasured

    public init(deviation d: Double?) {
        guard let d else { self = .notMeasured; return }
        switch d {
        case ..<(-0.8): self = .better
        case ..<0.8: self = .usual
        case ..<2.0: self = .above
        default: self = .wellAbove
        }
    }

    public var label: String {
        switch self {
        case .better: return "Better than usual"
        case .usual: return "Your usual"
        case .above: return "Above your usual"
        case .wellAbove: return "Well above your usual"
        case .learning: return "Learning your usual"
        case .notMeasured: return "Not measured"
        }
    }

    public var needsAttention: Bool { self == .above || self == .wellAbove }
}

public struct ReadingDetail: Identifiable, Equatable, Sendable {
    public var id: String { metric.rawValue }
    public var metric: Metric
    /// Deviation from your usual, positive = slipped. Nil when it couldn't be measured.
    public var deviation: Double?
    public var status: ReadingStatus
    /// A reading in real units, for the posture angles.
    public var valueText: String?
    /// The last two weeks of deviations, oldest first, for a small trend line.
    public var trend: [Double]
    /// Why this reading is missing or weak today.
    public var note: String?
    /// What to do about it, when it's above your usual.
    public var action: String?
    /// True when the action made it into the week's plan (it holds three steps at most).
    public var inPlan = false
}

public struct AreaDetail: Identifiable, Equatable, Sendable {
    public var id: String { category.rawValue }
    public var category: ScoreCategory
    public var score: Int?
    /// One sentence on how this area looks today.
    public var summary: String
    public var readings: [ReadingDetail]
    /// Up to three practical steps for this week.
    public var plan: [String]
    /// Things that make today's readings in this area less reliable.
    public var cautions: [String]

    /// Readings that count toward today's score: measured and compared with your usual.
    public var measuredCount: Int { readings.filter { $0.deviation != nil }.count }
    /// True when fewer than half the readings count toward the score, so it rests on little.
    public var isPartial: Bool { measuredCount * 2 < readings.count }
}

/// Turns a day's record into the detailed, per-area report. Everything here is practical and kind:
/// it describes readings against your own usual and never comments on features or build.
public enum ReportDetail {
    /// Steps worth keeping up when an area is at your usual. A habit tied to a reading is left out
    /// when that reading already has a step today, so the plan never says the same thing twice.
    static let habits: [ScoreCategory: [(metric: Metric?, text: String)]] = [
        .skin: [
            (nil, "Wash with a gentle cleanser at night and moisturize right after, while skin is still damp."),
            (nil, "Put on SPF each morning, even on days indoors near a window."),
            (.underEyeShadow, "Aim for a steady bedtime; under-eye shadow tracks sleep more than anything else."),
        ],
        .grooming: [
            (.beardDensity, "Trim the beard on the same day each week to hold your usual length."),
            (.hairHeight, "Keep haircuts on a regular rhythm, about every four to six weeks."),
            (.cheekStubble, "Tidy the cheek line and between the brows once a week."),
            (nil, "Take the photo after styling your hair, so hair readings compare like with like."),
        ],
        .posture: [
            (nil, "Keep the top of the screen near eye level."),
            (nil, "Once an hour, stand up and roll your shoulders back."),
            (nil, "Take the photo from the same seat each day, so posture readings stay comparable."),
        ],
    ]

    public static let cameraNote = "Readings compare you with your own photos from this camera and room. A new camera, lamp or seat can shift them for a few days."

    public static func areas(for record: DayRecord, history: [DayRecord]) -> [AreaDetail] {
        guard let report = record.report else { return [] }
        // The two weeks up to this day, by the calendar, not the last 14 photos.
        let recent = history.filter { r in
            guard let ago = DayKey.daysBetween(r.day, record.day) else { return false }
            return (0...13).contains(ago)
        }.sorted { $0.day < $1.day }
        return ScoreCategory.allCases.map { category in
            let metrics = Metric.allCases.filter { $0.category == category }
            var readings = metrics.map { metric -> ReadingDetail in
                let d = report.deviation(metric)
                var status = ReadingStatus(deviation: d)
                if d == nil, record.measurement[metric] != nil { status = .learning }
                let trend = recent.compactMap { $0.report?.deviation(metric) }
                return ReadingDetail(metric: metric, deviation: d, status: status,
                                     valueText: valueText(metric, record.measurement),
                                     trend: trend,
                                     note: note(metric, status: status, record: record, report: report),
                                     action: status.needsAttention ? TipLibrary.text(for: metric, day: record.day) : nil)
            }
            let steps = plan(category, readings: readings, report: report, day: record.day)
            for i in readings.indices { readings[i].inPlan = readings[i].action.map(steps.contains) ?? false }
            return AreaDetail(category: category, score: report.score(category),
                              summary: summary(category, readings: readings, report: report),
                              readings: readings,
                              plan: steps,
                              cautions: cautions(category, report: report))
        }
    }

    static func valueText(_ metric: Metric, _ m: FaceReading) -> String? {
        guard let v = m[metric] else { return nil }
        switch metric {
        case .shoulderTilt: return String(format: "%.1f° from level", abs(v))
        case .headRoll: return String(format: "%.1f° tilt", abs(v))
        default: return nil
        }
    }

    static func note(_ metric: Metric, status: ReadingStatus, record: DayRecord, report: DailyReport) -> String? {
        if status == .learning { return "Measured today. Still collecting earlier photos to compare it with." }
        if status == .notMeasured {
            switch metric.category {
            case .posture: return "Shoulders weren't fully in frame."
            case .grooming where metric == .hairHeight || metric == .hairRoughness:
                return "The top of your hair wasn't in frame."
            default: return "Couldn't be measured on this photo."
            }
        }
        if report.lowLight && metric.lightingSensitive { return "Dim light, so this counts for half today." }
        return nil
    }

    static func summary(_ category: ScoreCategory, readings: [ReadingDetail], report: DailyReport) -> String {
        let measured = readings.filter { $0.deviation != nil }
        if measured.isEmpty {
            return readings.contains { $0.status == .learning }
                ? "Measured today, but still learning your usual for these readings."
                : "Nothing in this area could be measured on this photo."
        }
        let off = measured.filter { $0.status.needsAttention }
        if report.isLearning {
            return "Still learning your usual, so these readings are a first look."
        }
        let partial = measured.count * 2 < readings.count
            ? " Only \(measured.count) of \(readings.count) readings could be compared with your usual, so this score is partial." : ""
        if off.isEmpty {
            let better = measured.filter { $0.status == .better }
            return (better.isEmpty ? "Everything measured is at your usual." : "At your usual, with \(better.map { $0.metric.title.lowercased() }.joined(separator: " and ")) better than usual.") + partial
        }
        let names = off.map { $0.metric.title.lowercased() }
        return "\(names.joined(separator: " and ").capitalizedFirst) \(off.count == 1 ? "is" : "are") above your usual today." + partial
    }

    static func plan(_ category: ScoreCategory, readings: [ReadingDetail], report: DailyReport, day: String) -> [String] {
        var steps: [String] = []
        // Most off first.
        for r in readings.filter({ $0.status.needsAttention }).sorted(by: { ($0.deviation ?? 0) > ($1.deviation ?? 0) }) {
            if let a = r.action, !steps.contains(a) { steps.append(a) }
        }
        // One step per reading: skip a week-long note about a reading that already has today's step.
        let covered = Set(readings.filter { $0.action != nil }.map { TipLibrary.slipText(for: $0.metric) })
        for note in report.slipping where note.category == category && !steps.contains(note.text) && !covered.contains(note.text) {
            steps.append(note.text)
        }
        let withSteps = Set(readings.filter { $0.action != nil }.map(\.metric))
        for habit in habits[category] ?? [] where steps.count < 3 {
            if let m = habit.metric, withSteps.contains(m) { continue }
            steps.append(habit.text)
        }
        return Array(steps.prefix(3))
    }

    static func cautions(_ category: ScoreCategory, report: DailyReport) -> [String] {
        var out: [String] = []
        if report.isLearning {
            out.append("Learning your usual: day \(report.baselineDays + 1) of \(Baseline.minimumDays).")
        }
        if report.lowLight && category != .posture {
            out.append("Dim light today, so light-sensitive readings count for half.")
        }
        return out
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
