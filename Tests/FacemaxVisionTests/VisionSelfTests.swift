import XCTest
@testable import FacemaxVision
import FacemaxCore

/// Runs the scripted self-test on a real portrait. The photo is fetched by
/// scripts/fetch-test-photo.sh (a public-domain NASA portrait) and isn't committed.
final class VisionSelfTests: XCTestCase {
    func fixture() throws -> CGImage {
        guard let url = Bundle.module.url(forResource: "portrait", withExtension: "jpg", subdirectory: "Fixtures"),
              let image = ImageFiles.load(url) else {
            throw XCTSkip("No test portrait. Run scripts/fetch-test-photo.sh first.")
        }
        return image
    }

    func testReadingsMoveTheRightWay() throws {
        let checks = SelfTest.run(image: try fixture())
        for c in checks { print("\(c.passed ? "PASS" : "FAIL") \(c.name) [\(c.detail)]") }
        // The stock portrait's hair and shoulders depend on its framing and background (it has a flag
        // beside the shoulder that segments as part of the person), so those two are informational here.
        // Shoulder geometry is tested exactly with drawn outlines in ShoulderMaskTests.
        for c in checks where c.name != "hair outline found" && c.name != "shoulders found" {
            XCTAssertTrue(c.passed, "\(c.name): \(c.detail)")
        }
    }

    func testAlignedTimelapseFrame() throws {
        let image = try fixture()
        let m = try FaceAnalyzer.analyze(image).measurement
        let frame = try XCTUnwrap(Timelapse.alignedImage(image: image, measurement: m))
        XCTAssertEqual(frame.width, Int(Timelapse.outputSize.width))
        // Re-analyze the aligned frame: the eyes should land near the target points.
        let aligned = try FaceAnalyzer.analyze(frame).measurement
        XCTAssertEqual(aligned.leftEye!.x, 0.40, accuracy: 0.03)
        XCTAssertEqual(aligned.rightEye!.x, 0.60, accuracy: 0.03)
        XCTAssertEqual(aligned.leftEye!.y, 0.40, accuracy: 0.03)
    }

    func testNoFaceIsAnError() throws {
        let ctx = CGContext(data: nil, width: 640, height: 360, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(gray: 0.6, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 640, height: 360))
        XCTAssertThrowsError(try FaceAnalyzer.analyze(ctx.makeImage()!))
    }
}
