import XCTest
@testable import FacemaxVision

/// Shoulder measurements on drawn outlines, so the geometry is checked exactly without a photo.
final class ShoulderMaskTests: XCTestCase {
    let size = 400
    let faceBox = CGRect(x: 0.42, y: 0.25, width: 0.16, height: 0.20) // brows to chin, top-left origin
    let nose = 0.36

    /// Head, neck and a body whose top edge runs from `left` (at x = 0) to `right` (at x = 1).
    func mask(left: Double, right: Double, bodyX: ClosedRange<Double> = 0.15...0.85, blockBesideHead: Bool = false) -> PersonMask {
        var bytes = [UInt8](repeating: 0, count: size * size)
        for py in 0..<size {
            for px in 0..<size {
                let x = (Double(px) + 0.5) / Double(size), y = (Double(py) + 0.5) / Double(size)
                let head = pow((x - 0.5) / 0.1, 2) + pow((y - 0.33) / 0.15, 2) <= 1
                let neck = (0.46...0.54).contains(x) && (0.40...0.62).contains(y)
                let shoulderY = left + (right - left) * x
                let body = bodyX.contains(x) && y >= shoulderY
                let block = blockBesideHead && (0.25...0.40).contains(x) && y >= 0.1
                if head || neck || body || block { bytes[py * size + px] = 255 }
            }
        }
        return PersonMask(bytes: bytes, width: size, height: size)
    }

    func measure(_ m: PersonMask) -> (tilt: Double, neckRatio: Double?, faceToShoulder: Double?)? {
        m.shoulders(faceBox: faceBox, noseY: nose, imageSize: CGSize(width: size, height: size))
            .map { ($0.tilt, $0.neckRatio, $0.faceToShoulder) }
    }

    func testLevelShoulders() throws {
        let s = try XCTUnwrap(measure(mask(left: 0.55, right: 0.55)))
        XCTAssertEqual(s.tilt, 0, accuracy: 1)
        XCTAssertNotNil(s.neckRatio)
        XCTAssertNotNil(s.faceToShoulder)
    }

    func testTiltedShoulders() throws {
        // Right side 0.1 lower across the full width: atan(0.1) ≈ 5.7 degrees, positive with y pointing down.
        let s = try XCTUnwrap(measure(mask(left: 0.52, right: 0.62)))
        XCTAssertEqual(s.tilt, atan(0.1) * 180 / .pi, accuracy: 1)
        let mirrored = try XCTUnwrap(measure(mask(left: 0.62, right: 0.52)))
        XCTAssertEqual(mirrored.tilt, -s.tilt, accuracy: 1)
    }

    func testHeadForwardChangesNeckRatio() throws {
        // Shoulders higher relative to the nose (head dropped forward) gives a shorter visible neck.
        let upright = try XCTUnwrap(measure(mask(left: 0.58, right: 0.58))?.neckRatio)
        let forward = try XCTUnwrap(measure(mask(left: 0.50, right: 0.50))?.neckRatio)
        XCTAssertLessThan(forward, upright)
    }

    func testClippedBodyKeepsTiltButDropsWidthRatios() throws {
        let s = try XCTUnwrap(measure(mask(left: 0.55, right: 0.55, bodyX: 0...1)))
        XCTAssertEqual(s.tilt, 0, accuracy: 1)
        XCTAssertNil(s.neckRatio)
        XCTAssertNil(s.faceToShoulder)
    }

    func testSomethingBesideTheHeadIsNotReadAsAShoulder() {
        // A block filling the left shoulder column from above the face down (hair, a flag, a chair):
        // there's no edge to find there, so no tilt rather than a made-up one.
        XCTAssertNil(measure(mask(left: 0.55, right: 0.55, blockBesideHead: true)))
    }
}
