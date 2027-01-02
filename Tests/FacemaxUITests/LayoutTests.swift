import AppKit
import SwiftUI
import XCTest
import FacemaxCore
@testable import FacemaxUI

/// An AppKit view with no natural size, like the live camera preview.
private struct SizelessView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// The size a window would open at for this content.
@MainActor
private func openingSize<V: View>(_ view: V) -> CGSize {
    NSHostingController(rootView: view).view.fittingSize
}

@MainActor
final class LayoutTests: XCTestCase {
    /// The Jan 1 bug: an aspect-ratio-only preview around a sizeless AppKit view opened as a sliver.
    /// This proves the check below can see that kind of collapse.
    func testOldPreviewLayoutCollapses() {
        let old = SizelessView().aspectRatio(CaptureGuide.aspect, contentMode: .fit).frame(minWidth: 680)
        XCTAssertLessThan(openingSize(old).height, 200)
    }

    func testCameraPreviewOpensFullSize() {
        let size = openingSize(CameraStage(preview: SizelessView(), good: false))
        XCTAssertEqual(size.width, CaptureLayout.previewSize.width, accuracy: 1)
        XCTAssertEqual(size.height, CaptureLayout.previewSize.height, accuracy: 1)
    }

    func testCameraAndResultScreensOpenAtTheSameFullSize() {
        let camera = CaptureCameraLayout(stage: CameraStage(preview: SizelessView(), good: true, countdown: 2),
                                         instruction: "Hold still", tone: .good, autoSnap: true, canTake: true,
                                         onNotNow: {}, onTake: {})
        let record = Simulation.history(days: 20).last!
        let result = CaptureResultLayout(record: record, image: nil, onRetake: {}, onDone: {})
        for size in [openingSize(camera), openingSize(result)] {
            XCTAssertEqual(size.width, CaptureLayout.windowSize.width, accuracy: 1)
            XCTAssertEqual(size.height, CaptureLayout.windowSize.height, accuracy: 1)
        }
    }

    /// The real camera window, with the real preview view, before the camera starts.
    func testRealCaptureWindowOpensFullSize() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(store: Store(root: dir))
        let size = openingSize(CaptureView(model: model, onDone: {}))
        XCTAssertGreaterThanOrEqual(size.width, CaptureLayout.windowSize.width - 1)
        XCTAssertGreaterThanOrEqual(size.height, CaptureLayout.windowSize.height - 1)
    }

    func testMenuSettingsAndWelcomeHaveRoom() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = AppModel(store: Store(root: dir))
        let menu = openingSize(MenuContent(model: model, onCapture: {}, onProgress: {}, onSettings: {}))
        XCTAssertEqual(menu.width, MenuContent.width, accuracy: 1)
        XCTAssertGreaterThan(menu.height, 150)
        let settings = openingSize(SettingsView(model: model))
        XCTAssertEqual(settings.width, SettingsView.width, accuracy: 1)
        XCTAssertGreaterThan(settings.height, 250)
        let welcome = openingSize(WelcomeView(onStart: {}, onLater: {}))
        XCTAssertEqual(welcome.width, WelcomeView.width, accuracy: 1)
        XCTAssertGreaterThan(welcome.height, 350)
    }

    func testReportPagesHaveRoomForEveryReading() {
        let history = Simulation.history(days: 40, driftStart: 30, drift: [.beardDensity: 0.14])
        let overview = openingSize(ReportScreen(record: history.last, history: history, image: nil)
            .frame(width: FullReportView.minSize.width))
        XCTAssertGreaterThan(overview.height, 400)
        for category in ScoreCategory.allCases {
            let size = openingSize(ReportScreen(record: history.last, history: history, image: nil, area: category)
                .frame(width: FullReportView.minSize.width))
            XCTAssertEqual(size.width, FullReportView.minSize.width, accuracy: 1)
            XCTAssertGreaterThan(size.height, 500, "\(category) page")
        }
        let shape = openingSize(ReportScreen(record: history.last, history: history, image: nil, faceShape: true)
            .frame(width: FullReportView.minSize.width))
        XCTAssertGreaterThan(shape.height, 400)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let window = openingSize(FullReportView(model: AppModel(store: Store(root: dir))))
        XCTAssertGreaterThanOrEqual(window.width, FullReportView.minSize.width - 1)
        XCTAssertGreaterThanOrEqual(window.height, FullReportView.minSize.height - 1)
    }

    /// The report photo must never be stretched: the crop's shape in pixels has to match the view's shape.
    func testReportPhotoCropKeepsTheTrueAspect() {
        let face = Box(x: 0.4, y: 0.25, width: 0.2, height: 0.3)
        let view = CGSize(width: 300, height: 380)
        for image in [CGSize(width: 1280, height: 720), CGSize(width: 1366, height: 2048), CGSize(width: 1000, height: 1000)] {
            for wide in [false, true] {
                let c = MarkedPhoto.crop(faceBox: face, shoulders: [Point2(x: 0.2, y: 0.8), Point2(x: 0.8, y: 0.8)],
                                         imageSize: image, viewSize: view, wide: wide)
                let pixelAspect = (c.width * image.width) / (c.height * image.height)
                XCTAssertEqual(pixelAspect, view.width / view.height, accuracy: 0.01, "\(image) wide=\(wide)")
                if !wide {
                    XCTAssertGreaterThanOrEqual(c.minX, 0); XCTAssertGreaterThanOrEqual(c.minY, 0)
                    XCTAssertLessThanOrEqual(c.maxX, 1.0001); XCTAssertLessThanOrEqual(c.maxY, 1.0001)
                } else {
                    // Both shoulders sit inside the crop with room for their number badge,
                    // letterboxed when the photo is too narrow to fit them.
                    for x in [0.2, 0.8] {
                        XCTAssertGreaterThan(x - c.minX, face.width * 0.25, "\(image)")
                        XCTAssertGreaterThan(c.maxX - x, face.width * 0.25, "\(image)")
                    }
                    XCTAssertGreaterThan(c.maxY, 0.8, "\(image)")
                }
                XCTAssertLessThanOrEqual(c.minY, face.y, "face top in view")
            }
        }
        // A portrait photo with the face off to one side: the left badge keeps its 10 pt radius in view.
        let side = Box(x: 0.186, y: 0.2, width: 0.3, height: 0.2)
        let pts = [Point2(x: 0.021, y: 0.55), Point2(x: 0.651, y: 0.55)]
        let c = MarkedPhoto.crop(faceBox: side, shoulders: pts, imageSize: CGSize(width: 667, height: 1000),
                                 viewSize: view, wide: true)
        for p in pts {
            let vx = (p.x - c.minX) / c.width * view.width, vy = (p.y - c.minY) / c.height * view.height
            XCTAssertGreaterThanOrEqual(vx, 10); XCTAssertLessThanOrEqual(vx, view.width - 10)
            XCTAssertGreaterThanOrEqual(vy, 10); XCTAssertLessThanOrEqual(vy, view.height - 10)
        }
        // The posture crop reaches the shoulders.
        let posture = MarkedPhoto.crop(faceBox: face, shoulders: [Point2(x: 0.2, y: 0.8), Point2(x: 0.8, y: 0.8)],
                                       imageSize: CGSize(width: 1280, height: 720), viewSize: view, wide: true)
        XCTAssertGreaterThanOrEqual(posture.maxY, 0.8)
    }

    /// Readings that share a patch still get their own number on the photo.
    func testEveryNumberedReadingGetsItsOwnSpot() {
        let cheek = Box(x: 0.3, y: 0.5, width: 0.1, height: 0.1)
        var reading = FaceReading(quality: 0.8, brightness: 0.5)
        reading.marks = FaceMarks(faceBox: Box(x: 0.3, y: 0.3, width: 0.4, height: 0.5),
                                  regions: [Metric.redness.rawValue: [cheek], Metric.texture.rawValue: [cheek],
                                            Metric.spotFraction.rawValue: [cheek],
                                            Metric.underEyeShadow.rawValue: [Box(x: 0.4, y: 0.45, width: 0.05, height: 0.02)]])
        let metrics: [Metric] = [.redness, .texture, .spotFraction, .underEyeShadow]
        let anchors = MarkedPhoto.anchors(for: metrics, reading: reading)
        XCTAssertEqual(anchors.count, 4)
        let points = metrics.compactMap { anchors[$0] }
        for i in points.indices { for j in points.indices where j > i {
            XCTAssertFalse(abs(points[i].x - points[j].x) < 0.03 && abs(points[i].y - points[j].y) < 0.03)
        } }
    }
}
