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
}
