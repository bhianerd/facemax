import CoreGraphics
import Foundation
import FacemaxCore

/// Scripted check on a real shoulders-up photo: makes controlled edits and confirms each
/// reading moves the right way, then runs the full score path on a throwaway store.
public enum SelfTest {
    public struct Check: Sendable {
        public var name: String
        public var passed: Bool
        public var detail: String
        /// Hair and shoulders depend on the test photo's framing and background, so they're reported
        /// but don't fail the run. Shoulder geometry has its own exact tests on drawn outlines.
        public var required: Bool = true
    }

    public static func run(image: CGImage) -> [Check] {
        var checks: [Check] = []
        func check(_ name: String, _ ok: Bool, _ detail: String, required: Bool = true) {
            checks.append(Check(name: name, passed: ok, detail: detail, required: required))
        }
        func fmt(_ v: Double?) -> String { v.map { String(format: "%.4f", $0) } ?? "nil" }

        guard let base = try? FaceAnalyzer.analyze(image) else {
            check("face found", false, "Vision found no face in the photo")
            return checks
        }
        let b = base.measurement
        check("face found", true, "quality \(fmt(b.quality)), brightness \(fmt(b.brightness))")
        check("all skin and grooming readings present",
              [Metric.redness, .texture, .spotFraction, .underEyeShadow, .beardDensity, .cheekStubble, .browGap]
                .allSatisfy { b[$0] != nil },
              Metric.allCases.map { "\($0.rawValue)=\(fmt(b[$0]))" }.joined(separator: " "))
        let skinMarks = [Metric.redness, .underEyeShadow, .beardDensity, .cheekStubble, .browGap]
        let marksInside = (b.marks.map { m in
            skinMarks.allSatisfy { metric in
                let boxes = m.boxes(metric)
                return !boxes.isEmpty && boxes.allSatisfy { $0.x >= 0 && $0.y >= 0 && $0.x + $0.width <= 1.001 && $0.y + $0.height <= 1.001 }
            }
        }) ?? false
        check("report marks saved for each skin and grooming reading", marksInside,
              b.marks.map { "\($0.regions.count) readings marked" } ?? "no marks")
        let props = b.proportions ?? [:]
        check("face shape proportions measured", props[FaceProportion.lengthToWidth.rawValue] != nil && props[FaceProportion.jawToCheek.rawValue] != nil,
              FaceProportion.allCases.map { "\($0.rawValue)=\(fmt(props[$0.rawValue]))" }.joined(separator: " "), required: false)
        check("shoulders found", base.shouldersFound, "tilt \(fmt(b[.shoulderTilt])), neck \(fmt(b[.neckRatio])); outline \(base.shoulderProfile)", required: false)
        check("hair outline found", base.hairFound, "height \(fmt(b[.hairHeight])), roughness \(fmt(b[.hairRoughness]))", required: false)

        if let img = ImageVariants.redder(image), let m = try? FaceAnalyzer.analyze(img).measurement {
            check("redder photo raises redness", (m[.redness] ?? 0) > (b[.redness] ?? 0) + 1,
                  "\(fmt(b[.redness])) -> \(fmt(m[.redness]))")
        } else { check("redder photo raises redness", false, "variant failed") }

        let fb = base.faceBox
        let beardImage = ImageVariants.darkenBand(image, fromY: Double(fb.minY + fb.height * 0.70), toY: Double(fb.maxY),
                                                  faceX: Double(fb.minX + fb.width * 0.1)...Double(fb.maxX - fb.width * 0.1))
        if let img = beardImage, let m = try? FaceAnalyzer.analyze(img).measurement {
            check("darker lower face raises beard reading", (m[.beardDensity] ?? 0) > (b[.beardDensity] ?? 0) + 0.03,
                  "\(fmt(b[.beardDensity])) -> \(fmt(m[.beardDensity]))")
        } else { check("darker lower face raises beard reading", false, "variant failed") }

        // Rotating the photo 8 degrees counterclockwise should change each signed angle by about -8 degrees
        // (angles are measured with y pointing down).
        let rotation = 8.0
        func turnedBy(_ before: Double?, _ after: Double?) -> Bool {
            guard let before, let after else { return false }
            return abs((after - before) + rotation) < 3
        }
        if let img = ImageVariants.rotated(image, degrees: rotation), let m = try? FaceAnalyzer.analyze(img).measurement {
            check("tilted photo turns head tilt by the rotation", turnedBy(b[.headRoll], m[.headRoll]),
                  "\(fmt(b[.headRoll])) -> \(fmt(m[.headRoll]))")
            if base.shouldersFound {
                check("tilted photo turns shoulder tilt by the rotation", turnedBy(b[.shoulderTilt], m[.shoulderTilt]),
                      "\(fmt(b[.shoulderTilt])) -> \(fmt(m[.shoulderTilt]))")
            }
        } else { check("tilted photo turns head tilt by the rotation", false, "variant failed") }

        if let img = ImageVariants.dimmer(image) {
            do {
                let m = try FaceAnalyzer.analyze(img).measurement
                check("dim photo reads darker", m.brightness < b.brightness - 0.1, "\(fmt(b.brightness)) -> \(fmt(m.brightness))")
            } catch AnalysisError.noFace {
                check("dim photo reads darker", true, "Vision found no face in the very dim version (acceptable)")
            } catch {
                check("dim photo reads darker", false, "analysis failed: \(error)")
            }
        } else { check("dim photo reads darker", false, "dim variant couldn't be made") }

        // Full path: six ordinary days, then a day with a heavier beard.
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("facemax-selftest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(root: root)
        let calendar = Calendar.current
        let start = calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 9))!
        for i in 0..<6 {
            let date = calendar.date(byAdding: .day, value: i, to: start)!
            _ = try? store.addDay(DayKey.string(for: date), capturedAt: date, measurement: b, photoFile: "day\(i).jpg")
        }
        if let img = beardImage, let m = try? FaceAnalyzer.analyze(img).measurement {
            let date = calendar.date(byAdding: .day, value: 6, to: start)!
            let ordinary = (try? store.load())?.last?.report?.score(.grooming)
            let record = try? store.addDay(DayKey.string(for: date), capturedAt: date, measurement: m, photoFile: "day6.jpg")
            let grooming = record?.report?.score(.grooming)
            check("heavier beard day scores lower on grooming with a grooming tip",
                  (grooming ?? 100) < (ordinary ?? 0) && record?.report?.tip.category == .grooming,
                  "grooming \(ordinary.map(String.init) ?? "nil") -> \(grooming.map(String.init) ?? "nil"); tip: \(record?.report?.tip.text ?? "none")")
        }
        return checks
    }
}
