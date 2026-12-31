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
