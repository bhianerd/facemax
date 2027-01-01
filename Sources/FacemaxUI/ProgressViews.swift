import AppKit
import Charts
import SwiftUI
import UniformTypeIdentifiers
import FacemaxCore
import FacemaxVision

/// Scores over weeks. Dots are single days; the line is the 7-day average, which is what matters.
public struct TrendsView: View {
    var records: [DayRecord]
    public init(records: [DayRecord]) { self.records = records }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if records.compactMap(\.report).count < 2 {
                Text("Trends show up after a few days of photos.").foregroundStyle(.secondary)
                Spacer()
            } else {
                Chart {
                    ForEach(Trends.daily(records)) { p in
                        PointMark(x: .value("Day", p.date), y: .value("Score", p.score))
                            .foregroundStyle(by: .value("Area", p.category.title))
                            .opacity(0.3)
                            .symbolSize(18)
                    }
                    ForEach(Trends.rolling(records)) { p in
                        LineMark(x: .value("Day", p.date), y: .value("Score", p.score))
                            .foregroundStyle(by: .value("Area", p.category.title))
                            .interpolationMethod(.catmullRom)
                            .lineStyle(StrokeStyle(lineWidth: 2.5))
                    }
                }
                .chartYScale(domain: 40...100)
                .chartForegroundStyleScale([
                    ScoreCategory.skin.title: Color.teal,
                    ScoreCategory.grooming.title: Color.purple,
                    ScoreCategory.posture.title: Color.orange,
                ])
                .frame(minHeight: 220)

                HStack(spacing: 20) {
                    ForEach(ScoreCategory.allCases) { category in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(category.title).font(.caption).foregroundStyle(.secondary)
                            Text(weekText(category)).font(.callout)
                        }
                    }
                }
                if let notes = records.last?.report?.slipping, !notes.isEmpty {
                    ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                        Label(note.text, systemImage: "arrow.down.right").font(.callout).foregroundStyle(.orange)
                    }
                }
            }
        }
    }

    func weekText(_ category: ScoreCategory) -> String {
        guard let delta = Trends.weekOverWeek(records, category: category) else { return "Not enough days yet" }
        if abs(delta) < 2 { return "Steady vs last week" }
        return delta > 0 ? String(format: "Up %.0f vs last week", delta) : String(format: "Down %.0f vs last week", -delta)
    }
}

/// Two days side by side.
@MainActor
public struct CompareView: View {
    @ObservedObject var model: AppModel
    @State private var leftDay: String = ""
    @State private var rightDay: String = ""
    public init(model: AppModel) { self.model = model }

    public var body: some View {
        VStack(spacing: 12) {
            if model.records.count < 2 {
                Text("Compare unlocks after your second photo.").foregroundStyle(.secondary)
                Spacer()
            } else {
                HStack(alignment: .top, spacing: 16) {
                    column(day: $leftDay)
                    column(day: $rightDay)
                }
            }
        }
        .onAppear {
            if leftDay.isEmpty { leftDay = model.records.first?.day ?? "" }
            if rightDay.isEmpty { rightDay = model.records.last?.day ?? "" }
        }
    }

    @ViewBuilder func column(day: Binding<String>) -> some View {
        VStack(spacing: 8) {
            Picker("Day", selection: day) {
                ForEach(model.records.reversed()) { r in
                    Text(r.capturedAt.formatted(date: .abbreviated, time: .omitted)).tag(r.day)
                }
            }
            .labelsHidden()
            if let record = model.records.first(where: { $0.day == day.wrappedValue }) {
                if let image = model.image(for: record) {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                if let report = record.report {
                    HStack { ForEach(ScoreCategory.allCases) { ScoreRing(category: $0, score: report.score($0)) } }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

@MainActor
public struct TimelapseView: View {
    @ObservedObject var model: AppModel
    @State private var progress: Double?
    @State private var message: String?
    public init(model: AppModel) { self.model = model }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Makes a video of your daily photos, lined up by your eyes so your face stays still.")
            Text("\(model.records.count) photos so far.").foregroundStyle(.secondary)
            if let progress {
                ProgressView(value: progress)
            } else {
                Button("Make timelapse…") { export() }.disabled(model.records.count < 2)
            }
            if let message { Text(message).font(.callout) }
            Spacer()
        }
    }

    func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = "Facemax \(DayKey.string(for: Date())).mp4"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let records = model.records
        let store = model.store
        progress = 0
        message = nil
        Task {
            do {
                try await Timelapse.export(records: records, store: store, to: url) { p in
                    Task { @MainActor in progress = p }
                }
                message = "Saved \(url.lastPathComponent)."
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } catch {
                message = "Couldn't make the video: \(error.localizedDescription)"
            }
            progress = nil
        }
    }
}

@MainActor
public struct ProgressRoot: View {
    @ObservedObject var model: AppModel
    public init(model: AppModel) { self.model = model }

    public var body: some View {
        TabView {
            TrendsView(records: model.records).padding().tabItem { Text("Trends") }
            CompareView(model: model).padding().tabItem { Text("Compare") }
            TimelapseView(model: model).padding().tabItem { Text("Timelapse") }
        }
        .frame(minWidth: 640, minHeight: 460)
    }
}
