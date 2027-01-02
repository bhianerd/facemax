import AppKit
import SwiftUI
import FacemaxCore

public struct ScoreRing: View {
    var category: ScoreCategory
    var score: Int?
    var partial: Bool
    public init(category: ScoreCategory, score: Int?, partial: Bool = false) {
        self.category = category
        self.score = score
        self.partial = partial
    }

    /// A score that rests on only a few readings is shown in gray rather than as a verdict.
    var color: Color { partial ? Theme.muted : Theme.color(score: score) }

    public var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 6)
                Circle()
                    .trim(from: 0, to: CGFloat(score ?? 0) / 100)
                    .stroke(color, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(score.map(String.init) ?? "–").font(.system(.title3, design: .rounded).weight(.semibold))
            }
            .frame(width: 56, height: 56)
            Label(category.title, systemImage: category.symbol).font(.caption).labelStyle(.titleAndIcon)
        }
        .frame(maxWidth: .infinity)
    }
}

/// One day's check: three scores, one tip, and any "letting things go" notes.
public struct ReportCard: View {
    var record: DayRecord?
    var image: NSImage?
    var showDate: Bool
    var imageSize: CGFloat

    public init(record: DayRecord?, image: NSImage? = nil, showDate: Bool = false, imageSize: CGFloat = 96) {
        self.record = record
        self.image = image
        self.showDate = showDate
        self.imageSize = imageSize
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let record, let report = record.report {
                HStack(alignment: .top, spacing: 12) {
                    if let image {
                        Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                            .frame(width: imageSize, height: imageSize).clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        if showDate {
                            Text(record.capturedAt.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        HStack { ForEach(ScoreCategory.allCases) { ScoreRing(category: $0, score: report.score($0)) } }
                    }
                }
                Text(report.tip.text).fixedSize(horizontal: false, vertical: true)
                ForEach(Array(report.slipping.enumerated()), id: \.offset) { _, note in
                    Label(note.text, systemImage: "arrow.down.right")
                        .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
                if report.isLearning {
                    Text("Learning your usual: day \(report.baselineDays + 1) of \(Baseline.minimumDays). Scores settle after that.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if report.lowLight {
                    Text("Dim light today, so skin readings count for less.").font(.caption).foregroundStyle(.secondary)
                }
                if report.score(.posture) == nil {
                    Text("Shoulders weren't in frame, so posture wasn't scored.").font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("No photo yet today.").foregroundStyle(.secondary)
            }
        }
    }
}
