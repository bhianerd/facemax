import CoreGraphics
import XCTest
import FacemaxCore
@testable import FacemaxVision

/// Face shape proportions from a drawn outline of known size, so stretch or unit mistakes show up.
final class FaceProportionTests: XCTestCase {
    /// A face outline in pixels: the lower half of an ellipse, temple to chin to temple, plus two eyes.
    func shape(halfWidth a: Double, halfHeight b: Double, image: CGSize)
        -> (contour: [CGPoint], eyes: [[CGPoint]], browY: CGFloat, noseY: CGFloat, mouthY: CGFloat) {
        let cx = Double(image.width) / 2, cy = Double(image.height) * 0.4
        func n(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x / Double(image.width), y: y / Double(image.height)) }
        let contour = stride(from: 180.0, through: 360.0, by: 10).map { deg -> CGPoint in
            let t = deg * .pi / 180
            return n(cx + a * cos(t), cy - b * sin(t)) // y grows downward, so -sin puts the chin below
        }
        let eyeW = a * 0.35
        let eyes = [[n(cx - a * 0.75, cy - b * 0.25), n(cx - a * 0.75 + eyeW, cy - b * 0.25)],
                    [n(cx + a * 0.75 - eyeW, cy - b * 0.25), n(cx + a * 0.75, cy - b * 0.25)]]
        return (contour, eyes, n(0, cy - b * 0.4).y, n(0, cy + b * 0.3).y, n(0, cy + b * 0.6).y)
    }

    func testKnownOutlineGivesKnownProportionsWhateverTheImageShape() throws {
        let a = 150.0, b = 200.0
        var results: [[String: Double]] = []
        for image in [CGSize(width: 1280, height: 720), CGSize(width: 900, height: 1200)] {
            let s = shape(halfWidth: a, halfHeight: b, image: image)
            let p = try XCTUnwrap(FaceAnalyzer.proportions(contour: s.contour, eyes: s.eyes, browY: s.browY,
                                                           noseBottom: s.noseY, mouthMidY: s.mouthY, size: image))
            // Brow at cy - 0.4b, chin at cy + b: 1.4b, times 1.35 for the forehead, over the width 2a.
            XCTAssertEqual(p[FaceProportion.lengthToWidth.rawValue] ?? 0, 1.4 * b * 1.35 / (2 * a), accuracy: 0.02)
            // Mouth at cy + 0.6b: the ellipse's width there is 2a * sqrt(1 - 0.36) = 0.8 of the widest.
            XCTAssertEqual(p[FaceProportion.jawToCheek.rawValue] ?? 0, 0.8, accuracy: 0.03)
            // Brow to nose 0.7b, nose to chin 0.7b.
            XCTAssertEqual(p[FaceProportion.middleToLower.rawValue] ?? 0, 1.0, accuracy: 0.02)
            // Eyes 0.35a wide, inner corners 0.8a apart.
            XCTAssertEqual(p[FaceProportion.eyeSpacing.rawValue] ?? 0, 0.8 / 0.35, accuracy: 0.05)
            XCTAssertEqual(p[FaceProportion.asymmetry.rawValue] ?? 1, 0, accuracy: 0.01)
            results.append(p)
        }
        XCTAssertEqual(results[0][FaceProportion.lengthToWidth.rawValue] ?? 0, results[1][FaceProportion.lengthToWidth.rawValue] ?? 1, accuracy: 0.01)
    }

    func testLongerOutlineReadsAsLonger() throws {
        let image = CGSize(width: 1280, height: 720)
        let wide = shape(halfWidth: 160, halfHeight: 150, image: image)
        let long = shape(halfWidth: 120, halfHeight: 210, image: image)
        let pw = try XCTUnwrap(FaceAnalyzer.proportions(contour: wide.contour, eyes: wide.eyes, browY: wide.browY,
                                                        noseBottom: wide.noseY, mouthMidY: wide.mouthY, size: image))
        let pl = try XCTUnwrap(FaceAnalyzer.proportions(contour: long.contour, eyes: long.eyes, browY: long.browY,
                                                        noseBottom: long.noseY, mouthMidY: long.mouthY, size: image))
        let lw = pw[FaceProportion.lengthToWidth.rawValue] ?? 0, ll = pl[FaceProportion.lengthToWidth.rawValue] ?? 0
        XCTAssertLessThan(lw, 1.3)
        XCTAssertGreaterThan(ll, 1.55)
        XCTAssertEqual(FaceShapeKind.classify(lengthToWidth: ll, jawToCheek: 0.8), .oblong)
        XCTAssertTrue(FaceProportion.lengthToWidth.describe(lw).contains("Under 1.3 counts as a shorter face"))
        XCTAssertTrue(FaceProportion.lengthToWidth.describe(ll).contains("Over 1.55 counts as a longer face"))
    }
}
