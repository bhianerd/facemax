import AppKit
import SwiftUI
import FacemaxCore

/// A reading's position against your usual: the shaded band is your usual, the dot is today.
public struct UsualGauge: View {
    var deviation: Double?
    var status: ReadingStatus
    static let range: ClosedRange<Double> = -3...4
    static let usualBand: ClosedRange<Double> = -0.8...0.8

    public init(deviation: Double?, status: ReadingStatus) {
        self.deviation = deviation
        self.status = status
    }

    public var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let x: (Double) -> CGFloat = { v in
                CGFloat((min(max(v, Self.range.lowerBound), Self.range.upperBound) - Self.range.lowerBound)
                        / (Self.range.upperBound - Self.range.lowerBound)) * w
            }
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track).frame(height: 6)
                Capsule().fill(Theme.muted.opacity(0.25))
                    .frame(width: x(Self.usualBand.upperBound) - x(Self.usualBand.lowerBound), height: 6)
                    .offset(x: x(Self.usualBand.lowerBound))
                if let deviation {
                    Circle().fill(Theme.color(status))
                        .overlay(Circle().stroke(Theme.card, lineWidth: 2))
                        .frame(width: 12, height: 12)
                        .offset(x: x(deviation) - 6)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 14)
        .accessibilityLabel(status.label)
    }
}

/// The last two weeks of one reading, with your usual as the faint middle line.
public struct Sparkline: View {
    var values: [Double]
    public init(values: [Double]) { self.values = values }

    public var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let y: (Double) -> CGFloat = { v in h - CGFloat((min(max(v, -3), 4) + 3) / 7) * h }
            ZStack {
                Path { p in p.move(to: CGPoint(x: 0, y: y(0))); p.addLine(to: CGPoint(x: w, y: y(0))) }
                    .stroke(Theme.hairline, style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                if values.count >= 2 {
                    Path { p in
                        for (i, v) in values.enumerated() {
                            let pt = CGPoint(x: w * CGFloat(i) / CGFloat(values.count - 1), y: y(v))
                            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                        }
                    }
                    .stroke(Theme.muted, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .frame(width: 84, height: 22)
    }
}

/// The photo with the patches each reading measured drawn on it. Highlighted areas get numbered marks
/// that match the reading list.
public struct MarkedPhoto: View {
    var image: NSImage?
    var reading: FaceReading
    var highlight: ScoreCategory?
    var numbered: [Metric]

    public init(image: NSImage?, reading: FaceReading, highlight: ScoreCategory? = nil, numbered: [Metric] = []) {
        self.image = image
        self.reading = reading
        self.highlight = highlight
        self.numbered = numbered
    }

    /// The photo's size in pixels. A webcam frame is 16:9 when there's no photo to measure.
    var imageSize: CGSize {
        guard let rep = image?.representations.first, rep.pixelsWide > 0, rep.pixelsHigh > 0 else {
            return image.map { $0.size } ?? CGSize(width: 16, height: 9)
        }
        return CGSize(width: rep.pixelsWide, height: rep.pixelsHigh)
    }

    /// The part of the photo to show, in normalized coordinates. Its shape in pixels always matches the
    /// view's shape, so the photo is never stretched; the face (and, for posture, the shoulders) stays in view.
    public static func crop(faceBox fb: Box?, shoulders: [Point2]?, imageSize: CGSize, viewSize: CGSize,
                            wide: Bool) -> CGRect {
        let W = Double(max(imageSize.width, 1)), H = Double(max(imageSize.height, 1))
        let aspect = Double(max(viewSize.width, 1) / max(viewSize.height, 1)) // width / height, in pixels
        guard let fb else {
            // Largest centered region of the view's shape.
            var h = 1.0, w = aspect * H / W
            if w > 1 { w = 1; h = W / (aspect * H) }
            return CGRect(x: (1 - w) / 2, y: (1 - h) / 2, width: w, height: h)
        }
        // Height to show: head and neck, or down past the shoulders for posture.
        var top = fb.y - fb.height * (wide ? 0.55 : 0.75)
        var bottom = fb.y + fb.height * (wide ? 2.1 : 1.85)
        if wide, let s = shoulders, s.count == 2 {
            // Both shoulder points, with room around each for its number badge (a 10 pt circle).
            let viewW = Double(max(viewSize.width, 1)), viewH = Double(max(viewSize.height, 1))
            let left = min(fb.x, s[0].x, s[1].x), right = max(fb.x + fb.width, s[0].x, s[1].x)
            let low = max(s[0].y, s[1].y)
            var padX = fb.width * 0.3, padY = fb.height * 0.35
            var rect = CGRect.zero
            for _ in 0..<3 {
                let x0 = left - padX, x1 = right + padX
                let t = max(top, 0), b = max(bottom, low + padY)
                var w = x1 - x0, h = b - t
                // Grow the short side so the crop has the view's shape.
                if aspect * h * H / W < w { h = w * W / (aspect * H) } else { w = aspect * h * H / W }
                var cx0 = (x0 + x1) / 2 - w / 2, cy0 = (t + b) / 2 - h / 2
                if w <= 1 && h <= 1 {
                    // Slide into the photo, but only as far as keeps the padded points in view.
                    let sx = min(max(cx0, 0), 1 - w), sy = min(max(cy0, 0), 1 - h)
                    if sx <= x0 && sx + w >= x1 { cx0 = sx }
                    if sy <= t && sy + h >= b { cy0 = sy }
                }
                // Anything past the photo's edge shows the page color (letterboxed).
                rect = CGRect(x: cx0, y: cy0, width: w, height: h)
                // The badge needs 14 pt of margin in the view; widen the padding if the crop gives less.
                let needX = 14 / viewW * w, needY = 14 / viewH * h
                if padX >= needX && padY >= needY { break }
                padX = max(padX, needX); padY = max(padY, needY)
            }
            return rect
        }
        top = max(top, 0)
        bottom = min(bottom, 1)
        var h = bottom - top
        var w = aspect * h * H / W
        if w > 1 { w = 1; h = W / (aspect * H) }
        let cx = fb.x + fb.width / 2
        let x = min(max(cx - w / 2, 0), 1 - w)
        let y = min(max(top, 0), 1 - h)
        return CGRect(x: x, y: y, width: w, height: h)
    }

    public var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let c = Self.crop(faceBox: reading.marks?.faceBox, shoulders: reading.marks?.shoulders,
                              imageSize: imageSize, viewSize: size, wide: highlight == .posture)
            let map: (Double, Double) -> CGPoint = { x, y in
                CGPoint(x: (x - c.minX) / c.width * size.width, y: (y - c.minY) / c.height * size.height)
            }
            ZStack(alignment: .topLeading) {
                Theme.parchment
                if let image {
                    Image(nsImage: image).resizable()
                        .frame(width: size.width / c.width, height: size.height / c.height)
                        .offset(x: -c.minX / c.width * size.width, y: -c.minY / c.height * size.height)
                } else {
                    Theme.parchment
                }
                if let marks = reading.marks {
                    ForEach(Metric.allCases, id: \.self) { metric in
                        let on = highlight == nil || metric.category == highlight
                        ForEach(Array(marks.boxes(metric).enumerated()), id: \.offset) { _, b in
                            let o = map(b.x, b.y), e = map(b.x + b.width, b.y + b.height)
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(on ? Theme.action : Color.white.opacity(0.45), lineWidth: on ? 1.5 : 1)
                                .background(RoundedRectangle(cornerRadius: 4).fill(on ? Theme.action.opacity(0.12) : .clear))
                                .frame(width: max(e.x - o.x, 2), height: max(e.y - o.y, 2))
                                .offset(x: o.x, y: o.y)
                        }
                    }
                    if let s = marks.shoulders, s.count == 2, highlight == nil || highlight == .posture {
                        Path { p in p.move(to: map(s[0].x, s[0].y)); p.addLine(to: map(s[1].x, s[1].y)) }
                            .stroke(Theme.action, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [6, 4]))
                    }
                }
                if let l = reading.leftEye, let r = reading.rightEye, highlight == nil || highlight == .posture {
                    Path { p in p.move(to: map(l.x, l.y)); p.addLine(to: map(r.x, r.y)) }
                        .stroke(Theme.action.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                }
                let anchors = Self.anchors(for: numbered, reading: reading)
                ForEach(Array(numbered.enumerated()), id: \.offset) { i, metric in
                    if let p = anchors[metric] {
                        let pt = map(p.x, p.y)
                        Text("\(i + 1)").font(Theme.captionStrong).foregroundStyle(.white)
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(Theme.actionFill))
                            .overlay(Circle().stroke(.white, lineWidth: 1.5))
                            .offset(x: pt.x - 10, y: pt.y - 10)
                    }
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
            .overlay(alignment: .bottom) {
                if highlight == .posture, let marks = reading.marks, marks.shoulders == nil {
                    Text("Shoulders weren't found on this photo")
                        .font(Theme.caption).foregroundStyle(.white)
                        .padding(.vertical, 4).padding(.horizontal, 10)
                        .background(Capsule().fill(.black.opacity(0.55)))
                        .padding(Theme.sm)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        // The one shadow in the design: the photo resting on the page.
        .shadow(color: .black.opacity(0.22), radius: 15, x: 3, y: 5)
    }

    /// Where each reading's number sits on the photo. Readings that share a patch (redness and texture
    /// both use the cheeks) get different patches where they can, and otherwise sit side by side, so no
    /// number hides another.
    public static func anchors(for metrics: [Metric], reading: FaceReading) -> [Metric: Point2] {
        var out: [Metric: Point2] = [:]
        var used: [Point2] = []
        func free(_ p: Point2) -> Bool { !used.contains { abs($0.x - p.x) < 0.03 && abs($0.y - p.y) < 0.03 } }
        for metric in metrics {
            let candidates = (reading.marks?.boxes(metric) ?? []).map { Point2(x: $0.x, y: $0.y) }
            var p = candidates.first(where: free) ?? candidates.first ?? fallbackAnchor(metric, reading: reading)
            if var q = p {
                while !free(q) { q.x += 0.035 }
                p = q
            }
            if let p { out[metric] = p; used.append(p) }
        }
        return out
    }

    static func fallbackAnchor(_ metric: Metric, reading: FaceReading) -> Point2? {
        switch metric {
        case .headRoll:
            guard let l = reading.leftEye, let r = reading.rightEye else { return nil }
            return Point2(x: (l.x + r.x) / 2, y: (l.y + r.y) / 2 - 0.02)
        case .shoulderTilt, .neckRatio, .faceToShoulder:
            guard let s = reading.marks?.shoulders, s.count == 2 else { return nil }
            let mid = Point2(x: (s[0].x + s[1].x) / 2, y: (s[0].y + s[1].y) / 2)
            let shift: Double = metric == .shoulderTilt ? 0 : (metric == .neckRatio ? -0.06 : 0.06)
            return Point2(x: metric == .shoulderTilt ? s[0].x : mid.x + shift, y: mid.y)
        default:
            return nil
        }
    }
}

/// One reading: its number on the photo, where it sits against your usual, the trend, and what to do.
struct ReadingRow: View {
    var index: Int
    var detail: ReadingDetail

    var body: some View {
        HStack(alignment: .top, spacing: Theme.sm) {
            Text("\(index)").font(Theme.captionStrong).foregroundStyle(Theme.action)
                .frame(width: 20, height: 20)
                .overlay(Circle().stroke(Theme.action, lineWidth: 1))
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(detail.metric.title).font(Theme.tagline).foregroundStyle(Theme.ink)
                    if let v = detail.valueText { Text(v).font(Theme.caption).foregroundStyle(Theme.muted) }
                    Spacer()
                    Text(detail.status.label).font(Theme.captionStrong).foregroundStyle(Theme.color(detail.status))
                }
                HStack(spacing: Theme.md) {
                    UsualGauge(deviation: detail.deviation, status: detail.status)
                    Sparkline(values: detail.trend)
                }
                Text(detail.metric.explanation).font(Theme.caption).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                if let note = detail.note {
                    Label(note, systemImage: "info.circle").font(Theme.caption).foregroundStyle(Theme.muted)
                } else if detail.status.needsAttention, let caveat = detail.metric.caveat {
                    Label(caveat, systemImage: "info.circle").font(Theme.caption).foregroundStyle(Theme.muted)
                }
                if detail.inPlan {
                    Label("In this week's plan", systemImage: "checklist").font(Theme.caption).foregroundStyle(Theme.action)
                } else if let action = detail.action {
                    Label(action, systemImage: "checklist").font(Theme.caption).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// A short list of steps for the week.
struct PlanCard: View {
    var title: String
    var steps: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.sm) {
            Text(title).headline(Theme.tagline)
            ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                HStack(alignment: .top, spacing: Theme.xs) {
                    Text("\(i + 1).").font(Theme.body.monospacedDigit()).foregroundStyle(Theme.muted)
                    Text(step).font(Theme.body).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .card(padding: Theme.md + 4)
    }
}

struct CautionList: View {
    var items: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(items, id: \.self) { item in
                Label(item, systemImage: "info.circle").font(Theme.caption).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// One area in full: the photo marked for this area, every reading, the plan, and what limits today's read.
public struct AreaPage: View {
    var area: AreaDetail
    var record: DayRecord
    var image: NSImage?

    public init(area: AreaDetail, record: DayRecord, image: NSImage?) {
        self.area = area
        self.record = record
        self.image = image
    }

    public var body: some View {
        HStack(alignment: .top, spacing: Theme.lg) {
            VStack(alignment: .leading, spacing: Theme.md) {
                MarkedPhoto(image: image, reading: record.measurement, highlight: area.category,
                            numbered: area.readings.map(\.metric))
                    .frame(width: 300, height: 380)
                PlanCard(title: "This week", steps: area.plan).frame(width: 300)
            }
            VStack(alignment: .leading, spacing: Theme.md) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.sm) {
                    Label(area.category.title, systemImage: area.category.symbol).headline(Theme.display)
                    Spacer()
                    Text(area.score.map(String.init) ?? "–").font(Theme.number)
                        .foregroundStyle(area.isPartial ? Theme.muted : Theme.color(score: area.score))
                    VStack(alignment: .leading, spacing: 0) {
                        Text("of 100").font(Theme.caption).foregroundStyle(Theme.muted)
                        if area.isPartial {
                            Text("Partial: \(area.measuredCount) of \(area.readings.count) readings")
                                .font(Theme.captionStrong).foregroundStyle(Theme.caution)
                        }
                    }
                }
                Text(area.summary).font(Theme.body).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: Theme.md) {
                    ForEach(Array(area.readings.enumerated()), id: \.offset) { i, r in
                        if i > 0 { Divider().overlay(Theme.hairline) }
                        ReadingRow(index: i + 1, detail: r)
                    }
                }
                .card(padding: Theme.md + 4)
                CautionList(items: area.cautions + [ReportDetail.cameraNote])
            }
        }
    }
}

/// The first page: the whole photo marked, the three areas at a glance, and the plan.
public struct OverviewPage: View {
    var areas: [AreaDetail]
    var record: DayRecord
    var image: NSImage?
    var onOpen: (ScoreCategory) -> Void

    public init(areas: [AreaDetail], record: DayRecord, image: NSImage?, onOpen: @escaping (ScoreCategory) -> Void) {
        self.areas = areas
        self.record = record
        self.image = image
        self.onOpen = onOpen
    }

    public var body: some View {
        HStack(alignment: .top, spacing: Theme.lg) {
            MarkedPhoto(image: image, reading: record.measurement)
                .frame(width: 300, height: 380)
            VStack(alignment: .leading, spacing: Theme.md) {
                if let tip = record.report?.tip.text {
                    Text(tip).font(.system(size: 17)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                }
                ForEach(areas) { area in
                    Button { onOpen(area.category) } label: {
                        HStack(alignment: .center, spacing: Theme.md) {
                            VStack(spacing: 2) {
                                ScoreRing(category: area.category, score: area.score, partial: area.isPartial).frame(width: 74)
                                if area.isPartial {
                                    Text("Partial").font(Theme.captionStrong).foregroundStyle(Theme.caution)
                                }
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(area.summary).font(Theme.body).foregroundStyle(Theme.ink)
                                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                let off = area.readings.filter { $0.status.needsAttention }.count
                                Text("\(area.measuredCount) of \(area.readings.count) readings compared with your usual" + (off > 0 ? ", \(off) above" : ""))
                                    .font(Theme.caption).foregroundStyle(Theme.muted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Theme.action)
                        }
                        .card(padding: Theme.md)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                CautionList(items: (areas.first?.cautions ?? []) + [ReportDetail.cameraNote])
            }
        }
    }
}

enum ReportPage: Hashable {
    case overview
    case area(ScoreCategory)
    case faceShape
}

/// The full report window for one day.
@MainActor
public struct FullReportView: View {
    @ObservedObject var model: AppModel
    var day: String?
    @State private var page: ReportPage = .overview

    public static let minSize = CGSize(width: 980, height: 720)

    public init(model: AppModel, day: String? = nil) {
        self.model = model
        self.day = day
    }

    var record: DayRecord? {
        if let day { return model.records.first { $0.day == day } }
        return model.records.last
    }

    public var body: some View {
        ReportScreen(record: record, history: model.records, image: record.flatMap(model.image(for:)), page: $page)
            .frame(minWidth: Self.minSize.width, minHeight: Self.minSize.height)
    }
}

/// The report's layout without the app model, so the preview renderer can draw it with sample data.
public struct ReportScreen: View {
    var record: DayRecord?
    var history: [DayRecord]
    var image: NSImage?
    var scrolls = true
    @Binding var page: ReportPage

    /// For previews: one page, drawn at its full height without a scroll view.
    public init(record: DayRecord?, history: [DayRecord], image: NSImage?, area: ScoreCategory? = nil,
                faceShape: Bool = false) {
        self.record = record
        self.history = history
        self.image = image
        self.scrolls = false
        self._page = .constant(faceShape ? .faceShape : (area.map(ReportPage.area) ?? .overview))
    }

    init(record: DayRecord?, history: [DayRecord], image: NSImage?, page: Binding<ReportPage>) {
        self.record = record
        self.history = history
        self.image = image
        self._page = page
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your report").headline(Theme.display)
                    if let record {
                        Text(record.capturedAt.formatted(date: .complete, time: .shortened))
                            .font(Theme.caption).foregroundStyle(Theme.muted)
                    }
                }
                Spacer()
                Picker("Page", selection: $page) {
                    Text("Overview").tag(ReportPage.overview)
                    ForEach(ScoreCategory.allCases) { Text($0.title).tag(ReportPage.area($0)) }
                    Text("Face shape").tag(ReportPage.faceShape)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 470)
            }
            .padding(.horizontal, Theme.xl)
            .padding(.top, Theme.lg)
            .padding(.bottom, Theme.md)

            if scrolls {
                ScrollView { pageContent }
            } else {
                pageContent
            }
        }
        .background(Theme.parchment)
    }

    private var pageContent: some View {
        Group {
            if let record, record.report != nil {
                let areas = ReportDetail.areas(for: record, history: history)
                switch page {
                case .overview:
                    OverviewPage(areas: areas, record: record, image: image) { page = .area($0) }
                case .area(let category):
                    if let area = areas.first(where: { $0.category == category }) {
                        AreaPage(area: area, record: record, image: image)
                    }
                case .faceShape:
                    FaceShapePage(reference: FaceShapeReference.from(history: history), record: record, image: image)
                }
            } else {
                Text("Take a photo to see your report.").font(Theme.body).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 300)
            }
        }
        .padding(.horizontal, Theme.xl)
        .padding(.bottom, Theme.xl)
    }
}
