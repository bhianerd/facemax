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
}

/// Measures one shoulders-up photo with Apple Vision, entirely on this Mac.
public enum FaceAnalyzer {
    public static func analyze(_ image: CGImage) throws -> Analysis {
        guard let planes = PixelPlanes(image: image) else { throw AnalysisError.unreadableImage }
        let size = CGSize(width: image.width, height: image.height)

        let landmarksRequest = VNDetectFaceLandmarksRequest()
        let qualityRequest = VNDetectFaceCaptureQualityRequest()
        let bodyRequest = VNDetectHumanBodyPoseRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([landmarksRequest, qualityRequest, bodyRequest])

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

        // Head tilt from the line between the eyes, in real pixel units.
        let dx = Double((rightEye.x - leftEye.x) * size.width)
        let dy = Double((rightEye.y - leftEye.y) * size.height)
        m[.headRoll] = atan2(dy, dx) * 180 / .pi

        // Posture from body pose.
        var shouldersFound = false
        if let body = (bodyRequest.results ?? []).first,
           let joints = try? body.recognizedPoints(.all),
           let ls = joints[.leftShoulder], let rs = joints[.rightShoulder],
           ls.confidence > 0.3, rs.confidence > 0.3 {
            let a = CGPoint(x: ls.location.x * size.width, y: (1 - ls.location.y) * size.height)
            let b = CGPoint(x: rs.location.x * size.width, y: (1 - rs.location.y) * size.height)
            let (left, right) = a.x < b.x ? (a, b) : (b, a)
            let width = Double(hypot(right.x - left.x, right.y - left.y))
            let faceWidthPx = Double(fw * size.width)
            if width > faceWidthPx * 1.2 {
                shouldersFound = true
                m[.shoulderTilt] = atan2(Double(right.y - left.y), Double(right.x - left.x)) * 180 / .pi
                let noseY: Double
                if let n = joints[.nose], n.confidence > 0.3 {
                    noseY = Double((1 - n.location.y) * size.height)
                } else {
                    noseY = Double(center(nose).y * size.height)
                }
                let shoulderMidY = Double(left.y + right.y) / 2
                m[.neckRatio] = (shoulderMidY - noseY) / width
                m[.faceToShoulder] = faceWidthPx / width
            }
        }

        // Hair from person segmentation: how far the hair outline sits above the face, and how even it is.
        var hairFound = false
        if let hair = hairOutline(image: image, faceBox: fb) {
            hairFound = true
            m[.hairHeight] = hair.height
            m[.hairRoughness] = hair.roughness
        }

        return Analysis(measurement: m, faceBox: fb, shouldersFound: shouldersFound, hairFound: hairFound)
    }

    public static func analyze(url: URL) throws -> Analysis {
        guard let image = ImageFiles.load(url) else { throw AnalysisError.unreadableImage }
        return try analyze(image)
    }

    // MARK: - Helpers

    static func hairOutline(image: CGImage, faceBox fb: CGRect) -> (height: Double, roughness: Double)? {
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .accurate
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil,
              let mask = request.results?.first?.pixelBuffer else { return nil }
        CVPixelBufferLockBaseAddress(mask, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(mask) else { return nil }
        let mw = CVPixelBufferGetWidth(mask), mh = CVPixelBufferGetHeight(mask)
        let rowBytes = CVPixelBufferGetBytesPerRow(mask)
        let bytes = base.assumingMemoryBound(to: UInt8.self)

        let columns = 41
        var tops: [Double] = []
        for i in 0..<columns {
            let nx = fb.minX + fb.width * (0.15 + 0.7 * CGFloat(i) / CGFloat(columns - 1))
            let px = min(max(Int(nx * CGFloat(mw)), 0), mw - 1)
            let limit = min(Int(fb.midY * CGFloat(mh)), mh)
            var top: Int?
            for py in 0..<limit where bytes[py * rowBytes + px] > 127 {
                top = py
                break
            }
            guard let t = top else { continue }
            tops.append(Double(t) / Double(mh))
        }
        guard tops.count >= columns / 2 else { return nil }
        // Hair cut off by the top of the frame can't be measured.
        if tops.filter({ $0 < 0.01 }).count > tops.count / 3 { return nil }
        let fh = Double(fb.height)
        let height = (Double(fb.minY) - Stats2.mean(tops)) / fh
        var deviations: [Double] = []
        for i in tops.indices {
            let window = tops[max(0, i - 3)...min(tops.count - 1, i + 3)]
            deviations.append(abs(tops[i] - Stats2.mean(Array(window))))
        }
        return (height, Stats2.mean(deviations) / fh)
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
