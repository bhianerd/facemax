import CoreGraphics
import CoreVideo
import Foundation
import Vision

/// The person's outline from Vision person segmentation, sampled in normalized
/// top-left coordinates. Used for hair (outline above the face) and shoulders.
struct PersonMask {
    private let bytes: [UInt8]
    private let width: Int
    private let height: Int

    /// A mask from raw bytes (row 0 = top, >127 = person), for tests.
    init(bytes: [UInt8], width: Int, height: Int) {
        precondition(bytes.count == width * height)
        self.bytes = bytes
        self.width = width
        self.height = height
    }

    init?(image: CGImage) {
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .accurate
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil, let buffer = request.results?.first?.pixelBuffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        let src = base.assumingMemoryBound(to: UInt8.self)
        var copy = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h { for x in 0..<w { copy[y * w + x] = src[y * rowBytes + x] } }
        bytes = copy
        width = w
        height = h
    }

    func isPerson(_ x: Double, _ y: Double) -> Bool {
        let px = min(max(Int(x * Double(width)), 0), width - 1)
        let py = min(max(Int(y * Double(height)), 0), height - 1)
        return bytes[py * width + px] > 127
    }

    /// First row (normalized) at or below `from` where column `x` is person, scanning down to `to`.
    func topOfPerson(x: Double, from: Double, to: Double) -> Double? {
        let step = 1.0 / Double(height)
        var y = max(from, 0)
        while y <= min(to, 1) {
            if isPerson(x, y) { return y }
            y += step
        }
        return nil
    }

    /// Hair: how far the outline sits above the top of the face box, and how uneven it is.
    func hair(faceBox fb: CGRect) -> (height: Double, roughness: Double)? {
        let columns = 41
        var tops: [Double] = []
        for i in 0..<columns {
            let x = Double(fb.minX + fb.width * (0.15 + 0.7 * CGFloat(i) / CGFloat(columns - 1)))
            if let t = topOfPerson(x: x, from: 0, to: Double(fb.midY)) { tops.append(t) }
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

    /// Shoulders: the outline's height either side of the head gives the tilt; the outline's width
    /// just below gives shoulder width, compared with the neck length and face width. The width-based
    /// ratios are nil when the outline runs off the edge of the frame, since the width would be cut short.
    func shoulders(faceBox fb: CGRect, noseY: Double, imageSize size: CGSize)
        -> (tilt: Double, neckRatio: Double?, faceToShoulder: Double?, left: (x: Double, y: Double), right: (x: Double, y: Double))? {
        let fw = Double(fb.width), fh = Double(fb.height)
        let xL = Double(fb.minX) - 0.55 * fw, xR = Double(fb.maxX) + 0.55 * fw
        guard xL > 0.02, xR < 0.98 else { return nil }
        func shoulderTop(_ x: Double) -> Double? {
            // Scan down from chin height. A column already inside the outline there (hair, a hand,
            // a raised shoulder) has no edge to find below it, so it's skipped rather than read as
            // a shoulder at the chin line.
            let start = Double(fb.maxY)
            let columns = (-3...3).map { x + Double($0) * 0.012 * fw }.filter { !isPerson($0, start) }
            let samples = columns.compactMap { topOfPerson(x: $0, from: start, to: 1) }
            guard samples.count >= 3, let maxV = samples.max(), maxV < 0.995 else { return nil }
            return Stats2.mean(samples)
        }
        guard let yL = shoulderTop(xL), let yR = shoulderTop(xR) else { return nil }
        let W = Double(size.width), H = Double(size.height)
        let tilt = atan2((yR - yL) * H, (xR - xL) * W) * 180 / .pi

        let row = min(max(yL, yR) + 0.25 * fh, 0.99)
        let step = 1.0 / Double(width)
        var left: Double?
        var right: Double?
        var x = 0.0
        while x <= 1 { if isPerson(x, row) { left = x; break }; x += step }
        x = 1.0
        while x >= 0 { if isPerson(x, row) { right = x; break }; x -= step }
        let points = ((xL, yL), (xR, yR))
        guard let l = left, let r = right, r - l > fw * 1.3 else { return (tilt, nil, nil, points.0, points.1) }
        let edge = 2 * step
        if l <= edge || r >= 1 - edge { return (tilt, nil, nil, points.0, points.1) }
        let widthPx = (r - l) * W
        let neckRatio = ((yL + yR) / 2 - noseY) * H / widthPx
        return (tilt, neckRatio, fw * W / widthPx, points.0, points.1)
    }

    /// For the self-test log: the outline down each shoulder column, one character per 2% of height.
    func shoulderProfile(faceBox fb: CGRect) -> String {
        let fw = Double(fb.width)
        let xs = [Double(fb.minX) - 0.55 * fw, Double(fb.maxX) + 0.55 * fw]
        return xs.map { x in
            stride(from: 0.0, through: 1.0, by: 0.02).map { y in isPerson(x, y) ? "#" : "." }.joined()
        }.joined(separator: " | ") + String(format: " (face rows %.2f-%.2f, x %.2f/%.2f)", Double(fb.minY), Double(fb.maxY), xs[0], xs[1])
    }
}
