import AppKit
import Foundation
import SwiftUI
import FacemaxCore
import FacemaxUI
import FacemaxVision

// facemax-cli: scripted checks without opening the app.
//   facemax-cli analyze <photo>...          print readings as JSON
//   facemax-cli selftest <photo>            controlled edits + full score path; exits 1 on failure
//   facemax-cli simulate [days]             score a made-up history where grooming slips at the end
//   facemax-cli render-previews <dir> [photo]  PNG previews of the app's views for PRs

func fail(_ message: String) -> Never {
    FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
    exit(1)
}

let args = Array(CommandLine.arguments.dropFirst())
guard let command = args.first else { fail("usage: facemax-cli analyze|selftest|simulate|render-previews ...") }

switch command {
case "analyze":
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    for path in args.dropFirst() {
        do {
            let analysis = try FaceAnalyzer.analyze(url: URL(fileURLWithPath: path))
            print(path)
            print(String(data: try encoder.encode(analysis.measurement), encoding: .utf8)!)
        } catch {
            fail("\(path): \(error.localizedDescription)")
        }
    }

case "selftest":
    guard args.count >= 2, let image = ImageFiles.load(URL(fileURLWithPath: args[1])) else { fail("selftest needs a photo") }
    let checks = SelfTest.run(image: image)
    for c in checks { print("\(c.passed ? "PASS" : (c.required ? "FAIL" : "INFO"))  \(c.name)  [\(c.detail)]") }
    let required = checks.filter(\.required)
    let failed = required.filter { !$0.passed }.count
    print(failed == 0 ? "All \(required.count) required checks passed." : "\(failed) of \(required.count) required checks failed.")
    exit(failed == 0 ? 0 : 1)

case "simulate":
    var days = 60
    if args.count >= 2 {
        guard let n = Int(args[1]), n > 0 else { fail("simulate needs a positive number of days, got \(args[1])") }
        days = n
    }
    let records = Simulation.history(days: days, driftStart: days - 14,
                                     drift: [.beardDensity: 0.14, .hairHeight: 0.08])
    for r in records {
        guard let report = r.report else { continue }
        let s = ScoreCategory.allCases.map { "\($0.title.prefix(4)) \(report.score($0).map(String.init) ?? "–")" }.joined(separator: "  ")
        print("\(r.day)  \(s)  | \(report.tip.text)")
        for note in report.slipping { print("            slipping: \(note.text)") }
    }

case "render-previews":
    guard args.count >= 2 else { fail("render-previews needs an output folder") }
    let out = URL(fileURLWithPath: args[1], isDirectory: true)
    let photo: NSImage? = {
        guard args.count >= 3 else { return nil }
        guard let image = NSImage(contentsOfFile: args[2]) else { fail("couldn't read photo \(args[2])") }
        return image
    }()
    MainActor.assumeIsolated {
        @MainActor func save<V: View>(_ view: V, _ name: String, width: CGFloat) {
            let renderer = ImageRenderer(content: view.frame(width: width).padding(16)
                .background(Color(nsColor: .windowBackgroundColor)))
            renderer.scale = 2
            guard let image = renderer.cgImage else { fail("couldn't render \(name)") }
            do { try ImageFiles.writePNG(image, to: out.appendingPathComponent("\(name).png")) } catch { fail("\(error)") }
            print("wrote \(name).png")
        }
        let steady = Simulation.history(days: 40)
        let slipping = Simulation.history(days: 56, driftStart: 42, drift: [.beardDensity: 0.14, .hairHeight: 0.08])
        let learning = Simulation.history(days: 2)
        save(ReportCard(record: steady.last, image: photo), "report-steady", width: 380)
        save(ReportCard(record: slipping.last, image: photo), "report-slipping", width: 380)
        save(ReportCard(record: learning.last, image: photo), "report-learning", width: 380)
        save(TrendsView(records: slipping).frame(height: 320), "trends", width: 620)
        // Whole screens, drawn by AppKit so buttons, toggles and pickers look as they do in the app.
        @MainActor func snapshot<V: View>(_ view: V, _ name: String) {
            _ = NSApplication.shared
            let hosting = NSHostingView(rootView: view)
            hosting.frame = CGRect(origin: .zero, size: hosting.fittingSize)
            let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .aqua)
            window.contentView = hosting
            hosting.layoutSubtreeIfNeeded()
            guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { fail("couldn't draw \(name)") }
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            guard let image = rep.cgImage else { fail("couldn't draw \(name)") }
            do { try ImageFiles.writePNG(image, to: out.appendingPathComponent("\(name).png")) } catch { fail("\(error)") }
            print("wrote \(name).png")
        }
        // The test portrait is tall, so show its top (the face), like the webcam framing.
        let preview: AnyView = photo.map {
            AnyView(Image(nsImage: $0).resizable().aspectRatio(contentMode: .fill)
                .frame(width: CaptureLayout.previewSize.width, height: CaptureLayout.previewSize.height, alignment: .top)
                .clipped())
        } ?? AnyView(Color.gray)
        snapshot(CaptureCameraLayout(stage: CameraStage(preview: preview, good: true, countdown: 2),
                                     instruction: "Hold still", tone: .good, autoSnap: true, canTake: true,
                                     onNotNow: {}, onTake: {}), "screen-camera")
        snapshot(CaptureResultLayout(record: steady.last!, image: photo, onRetake: {}, onDone: {}, onFullReport: {}), "screen-result")
        let demoStore = Store(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        for r in steady { _ = try? demoStore.addDay(r.day, capturedAt: r.capturedAt, measurement: r.measurement, photoFile: r.photoFile) }
        if let photo, let cg = photo.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            // Every sample day gets the portrait, so whichever day the menu shows has its thumbnail.
            for r in steady { try? ImageFiles.writeJPEG(cg, to: demoStore.photoURL(named: r.photoFile)) }
        }
        let demo = AppModel(store: demoStore)
        snapshot(MenuContent(model: demo, onCapture: {}, onProgress: {}, onSettings: {}), "screen-menu")
        snapshot(SettingsView(model: demo), "screen-settings")
        snapshot(WelcomeView(onStart: {}, onLater: {}), "screen-welcome")
        // The detailed report, on the sample history with marks from the test portrait.
        var reportHistory = slipping
        if args.count >= 3, let analysis = try? FaceAnalyzer.analyze(url: URL(fileURLWithPath: args[2])),
           var last = reportHistory.popLast() {
            last.measurement.marks = analysis.measurement.marks
            last.measurement.leftEye = analysis.measurement.leftEye
            last.measurement.rightEye = analysis.measurement.rightEye
            // Use what the portrait itself measured for posture, so the page matches the photo:
            // its shoulders are hidden by a spacesuit, so those readings show as not measured.
            for m in Metric.allCases where m.category == .posture { last.measurement[m] = analysis.measurement[m] }
            last.report = Scorer.report(day: last.day, today: last.measurement, previous: reportHistory)
            reportHistory.append(last)
        }
        // Face shape from the portrait's proportions, repeated as if from several clear photos.
        // A copy, so the other report pages keep the readings their scores came from.
        var shapeHistory = reportHistory
        if args.count >= 3, let analysis = try? FaceAnalyzer.analyze(url: URL(fileURLWithPath: args[2])) {
            for i in shapeHistory.indices {
                shapeHistory[i].measurement.proportions = analysis.measurement.proportions
                shapeHistory[i].measurement[.headRoll] = 0.5
            }
        }
        snapshot(ReportScreen(record: shapeHistory.last, history: shapeHistory, image: photo, faceShape: true)
            .frame(width: FullReportView.minSize.width), "report-faceshape")
        snapshot(ReportScreen(record: reportHistory.last, history: reportHistory, image: photo)
            .frame(width: FullReportView.minSize.width), "report-overview")
        for category in ScoreCategory.allCases {
            snapshot(ReportScreen(record: reportHistory.last, history: reportHistory, image: photo, area: category)
                .frame(width: FullReportView.minSize.width), "report-\(category.rawValue)")
        }
        if let photo {
            let overlay = ZStack {
                Image(nsImage: photo).resizable().aspectRatio(contentMode: .fill)
                OutlineOverlay(good: true)
            }
            .aspectRatio(CaptureGuide.aspect, contentMode: .fit)
            .clipped()
            save(overlay, "capture-outline", width: 640)
        }
    }

default:
    fail("unknown command \(command)")
}
