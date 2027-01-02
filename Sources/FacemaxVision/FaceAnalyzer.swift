import CoreGraphics
import CoreVideo
import Foundation
import Vision
import FacemaxCore

public enum AnalysisError: Error, LocalizedError, Equatable {
    case unreadableImage
    case noFace

    public var errorDescription: String? {
        switch self {
        case .unreadableImage: return "The photo couldn't be read."
        case .noFace: return "No face found in the photo. Try again facing the camera."
        }
    }
}

public struct Analysis: Sendable {
    public var measurement: FaceReading
    /// Normalized, top-left origin.
    public var faceBox: CGRect
    public var shouldersFound: Bool
    public var hairFound: Bool
    /// Diagnostic outline of the shoulder columns, for the self-test log.
    public var shoulderProfile: String = ""
}

/// Measures one shoulders-up photo with Apple Vision, entirely on this Mac.
public enum FaceAnalyzer {
    public static func analyze(_ image: CGImage) throws -> Analysis {
        guard let planes = PixelPlanes(image: image) else { throw AnalysisError.unreadableImage }
        let size = CGSize(width: image.width, height: image.height)

        let landmarksRequest = VNDetectFaceLandmarksRequest()
        let qualityRequest = VNDetectFaceCaptureQualityRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([landmarksRequest, qualityRequest])

        guard let face = (landmarksRequest.results ?? []).max(by: { area($0.boundingBox) < area($1.boundingBox) }),
              let lm = face.landmarks else { throw AnalysisError.noFace }
        let quality = (qualityRequest.results ?? [])
            .max(by: { area($0.boundingBox) < area($1.boundingBox) })?
            .faceCaptureQuality.map(Double.init) ?? 0.5

        let fb = topLeft(face.boundingBox)
        let fw = fb.width, fh = fb.height

        func pts(_ region: VNFaceLandmarkRegion2D?) -> [CGPoint] {
            (region?.pointsInImage(imageSize: size) ?? []).map { CGPoint(x: $0.x / size.width, y: 1 - $0.y / size.height) }
        }
        var eyes = [pts(lm.leftEye), pts(lm.rightEye)].filter { !$0.isEmpty }
        var brows = [pts(lm.leftEyebrow), pts(lm.rightEyebrow)].filter { !$0.isEmpty }
        let nose = pts(lm.nose)
        let lips = pts(lm.outerLips)
        guard eyes.count == 2, !nose.isEmpty, !lips.isEmpty else { throw AnalysisError.noFace }
        eyes.sort { center($0).x < center($1).x }
        brows.sort { center($0).x < center($1).x }

        let leftEye = center(eyes[0]), rightEye = center(eyes[1])
        let eyeBottom = eyes.flatMap { $0 }.map(\.y).max()!
        let noseBottom = nose.map(\.y).max()!
        let noseMinX = nose.map(\.x).min()!, noseMaxX = nose.map(\.x).max()!
        let mouthTop = lips.map(\.y).min()!, mouthBottom = lips.map(\.y).max()!
        let mouthLeft = lips.map(\.x).min()!, mouthRight = lips.map(\.x).max()!
        let mouthMidY = (mouthTop + mouthBottom) / 2
        let allBrow = brows.flatMap { $0 }
        let browTop = allBrow.map(\.y).min() ?? (eyeBottom - 0.25 * fh)
        let browBottom = allBrow.map(\.y).max() ?? (eyeBottom - 0.12 * fh)

        func rect(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> CGRect {
            CGRect(x: min(x0, x1), y: min(y0, y1), width: abs(x1 - x0), height: abs(y1 - y0))
        }

        // Skin patches.
        let cheekTop = eyeBottom + 0.05 * fh
        let cheekL = rect(fb.minX + 0.10 * fw, cheekTop, noseMinX - 0.03 * fw, noseBottom)
        let cheekR = rect(noseMaxX + 0.03 * fw, cheekTop, fb.maxX - 0.10 * fw, noseBottom)
        let forehead = rect(leftEye.x, browTop - 0.12 * fh, rightEye.x, browTop - 0.03 * fh)
        let underEyes = eyes.map { eye -> CGRect in
            let bottom = eye.map(\.y).max()!
            return rect(eye.map(\.x).min()!, bottom + 0.012 * fh, eye.map(\.x).max()!, bottom + 0.06 * fh)
        }
        // Grooming patches.
        var innerLeft = brows.count == 2 ? brows[0].map(\.x).max()! : (leftEye.x + rightEye.x) / 2 - 0.03 * fw
        var innerRight = brows.count == 2 ? brows[1].map(\.x).min()! : (leftEye.x + rightEye.x) / 2 + 0.03 * fw
        if innerRight - innerLeft < 0.05 * fw {
            let mid = (innerLeft + innerRight) / 2
            innerLeft = mid - 0.03 * fw
            innerRight = mid + 0.03 * fw
        }
        let glabella = rect(innerLeft, browTop, innerRight, browBottom)
        let chin = rect(mouthLeft, mouthBottom + 0.03 * fh, mouthRight, fb.maxY - 0.02 * fh)
        let jawL = rect(fb.minX + 0.08 * fw, mouthMidY, mouthLeft - 0.02 * fw, fb.maxY - 0.06 * fh)
        let jawR = rect(mouthRight + 0.02 * fw, mouthMidY, fb.maxX - 0.08 * fw, fb.maxY - 0.06 * fh)
        let lineL = rect(fb.minX + 0.08 * fw, noseBottom, fb.minX + 0.25 * fw, mouthMidY)
        let lineR = rect(fb.maxX - 0.25 * fw, noseBottom, fb.maxX - 0.08 * fw, mouthMidY)

        let cheeks = PatchStats.measure(planes, cheekL) + PatchStats.measure(planes, cheekR)
        let foreheadStats = PatchStats.measure(planes, forehead)
        let underEye = underEyes.map { PatchStats.measure(planes, $0) }.reduce(PatchStats(), +)
        let lower = PatchStats.measure(planes, chin) + PatchStats.measure(planes, jawL) + PatchStats.measure(planes, jawR)
        let beardLine = PatchStats.measure(planes, lineL) + PatchStats.measure(planes, lineR)
        let glabellaStats = PatchStats.measure(planes, glabella)
        guard cheeks.count > 0 else { throw AnalysisError.noFace }
        let skin = cheeks + foreheadStats

        var m = FaceReading(quality: quality, brightness: cheeks.meanL / 100,
                            leftEye: Point2(x: Double(leftEye.x), y: Double(leftEye.y)),
                            rightEye: Point2(x: Double(rightEye.x), y: Double(rightEye.y)))
        let cheekL100 = max(cheeks.meanL, 1)
        m[.redness] = cheeks.meanA
        m[.texture] = skin.detail
        m[.spotFraction] = skin.spotFraction
        if underEye.count > 0 { m[.underEyeShadow] = (cheeks.meanL - underEye.meanL) / cheekL100 }
        if lower.count > 0 {
            let dark = (cheeks.meanL - lower.meanL) / cheekL100
            let texRatio = lower.detail / max(cheeks.detail, 0.1)
            m[.beardDensity] = 0.7 * dark + 0.3 * min(max(texRatio - 1, 0), 3) / 3
        }
        if beardLine.count > 0 { m[.cheekStubble] = beardLine.detail / max(cheeks.detail, 0.1) }
        if glabellaStats.count > 0 && foreheadStats.count > 0 {
            m[.browGap] = (foreheadStats.meanL - glabellaStats.meanL) / max(foreheadStats.meanL, 1)
        }

        // Where each reading was taken, so the report can mark up the photo.
        func box(_ r: CGRect) -> Box { Box(x: Double(r.minX), y: Double(r.minY), width: Double(r.width), height: Double(r.height)) }
        var marks = FaceMarks(faceBox: box(fb))
        let cheekBoxes = [box(cheekL), box(cheekR)]
        marks.regions[Metric.redness.rawValue] = cheekBoxes
        marks.regions[Metric.texture.rawValue] = cheekBoxes + [box(forehead)]
        marks.regions[Metric.spotFraction.rawValue] = cheekBoxes + [box(forehead)]
        marks.regions[Metric.underEyeShadow.rawValue] = underEyes.map(box)
        marks.regions[Metric.beardDensity.rawValue] = [box(chin), box(jawL), box(jawR)]
        marks.regions[Metric.cheekStubble.rawValue] = [box(lineL), box(lineR)]
        marks.regions[Metric.browGap.rawValue] = [box(glabella)]

        m.proportions = proportions(contour: pts(lm.faceContour), eyes: eyes, browY: (browTop + browBottom) / 2,
                                    noseBottom: noseBottom, mouthMidY: mouthMidY, size: size)

        // Head tilt from the line between the eyes, in real pixel units.
        let dx = Double((rightEye.x - leftEye.x) * size.width)
        let dy = Double((rightEye.y - leftEye.y) * size.height)
        m[.headRoll] = atan2(dy, dx) * 180 / .pi

        // Posture and hair both come from the person outline (Vision person segmentation).
        // Body-pose joints are unreliable in a tight shoulders-up crop, and using one source
        // every day keeps the readings comparable with your baseline.
        var shouldersFound = false
        var hairFound = false
        var profile = ""
        if let mask = PersonMask(image: image) {
            profile = mask.shoulderProfile(faceBox: fb)
            let noseY = Double(center(nose).y)
            if let s = mask.shoulders(faceBox: fb, noseY: noseY, imageSize: size) {
                shouldersFound = true
                marks.shoulders = [Point2(x: s.left.x, y: s.left.y), Point2(x: s.right.x, y: s.right.y)]
                m[.shoulderTilt] = s.tilt
                if let v = s.neckRatio { m[.neckRatio] = v }
                if let v = s.faceToShoulder { m[.faceToShoulder] = v }
            }
            if let hair = mask.hair(faceBox: fb) {
                hairFound = true
                m[.hairHeight] = hair.height
                m[.hairRoughness] = hair.roughness
                // Hair can end below the top of the face box (height < 0), so order the two edges.
                let hairTop = min(max(Double(fb.minY) - hair.height * Double(fb.height), 0), 1)
                let y0 = min(hairTop, Double(fb.minY)), y1 = max(hairTop, Double(fb.minY))
                if y1 - y0 > 0.002 {
                    let hairBox = Box(x: Double(fb.minX) + 0.15 * Double(fb.width), y: y0,
                                      width: 0.7 * Double(fb.width), height: y1 - y0)
                    marks.regions[Metric.hairHeight.rawValue] = [hairBox]
                    marks.regions[Metric.hairRoughness.rawValue] = [hairBox]
                }
            }
        }

        m.marks = marks
        return Analysis(measurement: m, faceBox: fb, shouldersFound: shouldersFound, hairFound: hairFound, shoulderProfile: profile)
    }

    public static func analyze(url: URL) throws -> Analysis {
        guard let image = ImageFiles.load(url) else { throw AnalysisError.unreadableImage }
        return try analyze(image)
    }

    // MARK: - Helpers

    /// Proportions for the face shape reference, in real pixel units so the photo's aspect doesn't skew them.
    /// The face contour runs from one temple, around the chin, to the other.
    static func proportions(contour: [CGPoint], eyes: [[CGPoint]], browY: CGFloat, noseBottom: CGFloat,
                            mouthMidY: CGFloat, size: CGSize) -> [String: Double]? {
        guard contour.count >= 7, eyes.count == 2 else { return nil }
        let W = Double(size.width), H = Double(size.height)
        let px = contour.map { (x: Double($0.x) * W, y: Double($0.y) * H) }
        guard let minX = px.map(\.x).min(), let maxX = px.map(\.x).max(), let chinY = px.map(\.y).max() else { return nil }
        let cheekWidth = maxX - minX
        guard cheekWidth > 1 else { return nil }
        // The contour's x on each side at a given height, by interpolating along that side.
        let chinIndex = px.indices.max { px[$0].y < px[$1].y } ?? px.count / 2
        let leftSide = Array(px[...chinIndex]), rightSide = Array(px[chinIndex...])
        func xAt(_ y: Double, _ side: [(x: Double, y: Double)]) -> Double? {
            for i in 1..<max(side.count, 1) where side.count > 1 {
                let a = side[i - 1], b = side[i]
                if (a.y - y) * (b.y - y) <= 0, a.y != b.y {
                    return a.x + (b.x - a.x) * (y - a.y) / (b.y - a.y)
                }
            }
            return nil
        }
        var out: [String: Double] = [:]
        let browPx = Double(browY) * H, nosePx = Double(noseBottom) * H, mouthPx = Double(mouthMidY) * H
        // Forehead is usually under hair: brows-to-chin plus about a third for the forehead.
        out[FaceProportion.lengthToWidth.rawValue] = (chinY - browPx) * 1.35 / cheekWidth
        if let l = xAt(mouthPx, leftSide), let r = xAt(mouthPx, rightSide) {
            out[FaceProportion.jawToCheek.rawValue] = abs(r - l) / cheekWidth
        }
        if chinY - nosePx > 1 { out[FaceProportion.middleToLower.rawValue] = (nosePx - browPx) / (chinY - nosePx) }
        let e = eyes.map { eye in (minX: eye.map { Double($0.x) * W }.min()!, maxX: eye.map { Double($0.x) * W }.max()!) }
            .sorted { $0.minX < $1.minX }
        let eyeWidth = (e[0].maxX - e[0].minX + e[1].maxX - e[1].minX) / 2
        if eyeWidth > 1 { out[FaceProportion.eyeSpacing.rawValue] = (e[1].minX - e[0].maxX) / eyeWidth }
        // Left-right difference: distance of each side from the midline between the eyes, at a few heights.
        let mid = (e[0].maxX + e[1].minX) / 2
        let heights = stride(from: 0.2, through: 0.8, by: 0.2).map { browPx + (chinY - browPx) * $0 }
        let diffs = heights.compactMap { y -> Double? in
            guard let l = xAt(y, leftSide), let r = xAt(y, rightSide) else { return nil }
            return abs(abs(mid - l) - abs(r - mid)) / cheekWidth
        }
        if diffs.count >= 2 { out[FaceProportion.asymmetry.rawValue] = diffs.reduce(0, +) / Double(diffs.count) }
        return out
    }

    static func topLeft(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: 1 - r.maxY, width: r.width, height: r.height) }
    static func area(_ r: CGRect) -> CGFloat { r.width * r.height }
    static func center(_ points: [CGPoint]) -> CGPoint {
        let n = CGFloat(max(points.count, 1))
        return CGPoint(x: points.map(\.x).reduce(0, +) / n, y: points.map(\.y).reduce(0, +) / n)
    }
}

enum Stats2 {
    static func mean(_ v: [Double]) -> Double { v.isEmpty ? 0 : v.reduce(0, +) / Double(v.count) }
}
