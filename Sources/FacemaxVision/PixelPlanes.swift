import CoreGraphics
import Foundation

/// A downscaled copy of the photo as CIELAB lightness and red-green planes,
/// plus an integral image of lightness for fast local averages.
struct PixelPlanes {
    let width: Int
    let height: Int
    /// CIELAB L*, 0...100, row 0 = top of the image.
    let lightness: [Float]
    /// CIELAB a*, red (+) to green (-).
    let redGreen: [Float]
    private let integral: [Double]

    init?(image: CGImage, maxDimension: Int = 1280) {
        let scale = min(1.0, Double(maxDimension) / Double(max(image.width, image.height)))
        let w = max(1, Int(Double(image.width) * scale))
        let h = max(1, Int(Double(image.height) * scale))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let raw = ctx.data else { return nil }
        let bytes = raw.bindMemory(to: UInt8.self, capacity: w * h * 4)
        let rowBytes = ctx.bytesPerRow

        var linear = [Float](repeating: 0, count: 256)
        for i in 0..<256 {
            let c = Float(i) / 255
            linear[i] = c <= 0.04045 ? c / 12.92 : powf((c + 0.055) / 1.055, 2.4)
        }
        func f(_ t: Float) -> Float { t > 0.008856 ? cbrtf(t) : 7.787 * t + 16.0 / 116.0 }

        var lPlane = [Float](repeating: 0, count: w * h)
        var aPlane = [Float](repeating: 0, count: w * h)
        for y in 0..<h {
            let row = bytes + y * rowBytes
            for x in 0..<w {
                let p = row + x * 4
                let r = linear[Int(p[0])], g = linear[Int(p[1])], b = linear[Int(p[2])]
                let X = (0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047
                let Y = 0.2126 * r + 0.7152 * g + 0.0722 * b
                let fx = f(X), fy = f(Y)
                lPlane[y * w + x] = 116 * fy - 16
                aPlane[y * w + x] = 500 * (fx - fy)
            }
        }

        var integral = [Double](repeating: 0, count: (w + 1) * (h + 1))
        for y in 0..<h {
            var rowSum = 0.0
            for x in 0..<w {
                rowSum += Double(lPlane[y * w + x])
                integral[(y + 1) * (w + 1) + (x + 1)] = integral[y * (w + 1) + (x + 1)] + rowSum
            }
        }

        width = w
        height = h
        lightness = lPlane
        redGreen = aPlane
        self.integral = integral
    }

    /// Mean lightness of the box of radius `r` around (x, y).
    func boxMean(x: Int, y: Int, r: Int) -> Double {
        let x0 = max(0, x - r), y0 = max(0, y - r)
        let x1 = min(width, x + r + 1), y1 = min(height, y + r + 1)
        let stride = width + 1
        let sum = integral[y1 * stride + x1] - integral[y0 * stride + x1] - integral[y1 * stride + x0] + integral[y0 * stride + x0]
        return sum / Double((x1 - x0) * (y1 - y0))
    }

    /// Pixel rectangle for a normalized (top-left origin) rectangle, or nil if it's too small.
    func pixelRect(_ r: CGRect) -> (x0: Int, y0: Int, x1: Int, y1: Int)? {
        let clipped = r.standardized.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard !clipped.isNull else { return nil }
        let x0 = Int(clipped.minX * Double(width)), x1 = Int(clipped.maxX * Double(width))
        let y0 = Int(clipped.minY * Double(height)), y1 = Int(clipped.maxY * Double(height))
        guard x1 - x0 >= 3, y1 - y0 >= 3 else { return nil }
        return (x0, y0, x1, y1)
    }
}

/// Summary statistics over one or more patches of the face.
struct PatchStats {
    var count = 0
    var sumL = 0.0
    var sumA = 0.0
    var sumA2 = 0.0
    var sumHP = 0.0
    var sumHP2 = 0.0
    var spots = 0

    var meanL: Double { count > 0 ? sumL / Double(count) : 0 }
    var meanA: Double { count > 0 ? sumA / Double(count) : 0 }
    var stdA: Double { count > 1 ? sqrt(max(sumA2 / Double(count) - meanA * meanA, 0)) : 0 }
    /// Standard deviation of fine detail (lightness minus its local average).
    var detail: Double {
        guard count > 1 else { return 0 }
        let m = sumHP / Double(count)
        return sqrt(max(sumHP2 / Double(count) - m * m, 0))
    }
    var spotFraction: Double { count > 0 ? Double(spots) / Double(count) : 0 }

    static func + (a: PatchStats, b: PatchStats) -> PatchStats {
        PatchStats(count: a.count + b.count, sumL: a.sumL + b.sumL, sumA: a.sumA + b.sumA, sumA2: a.sumA2 + b.sumA2,
                   sumHP: a.sumHP + b.sumHP, sumHP2: a.sumHP2 + b.sumHP2, spots: a.spots + b.spots)
    }

    /// Measures one normalized rectangle. Spots are pixels clearly redder and darker than their patch.
    static func measure(_ planes: PixelPlanes, _ rect: CGRect, detailRadius: Int = 2) -> PatchStats {
        guard let p = planes.pixelRect(rect) else { return PatchStats() }
        var s = PatchStats()
        for y in p.y0..<p.y1 {
            for x in p.x0..<p.x1 {
                let i = y * planes.width + x
                let l = Double(planes.lightness[i]), a = Double(planes.redGreen[i])
                let hp = l - planes.boxMean(x: x, y: y, r: detailRadius)
                s.count += 1
                s.sumL += l
                s.sumA += a
                s.sumA2 += a * a
                s.sumHP += hp
                s.sumHP2 += hp * hp
            }
        }
        // Second pass for spots, now that the patch's own averages are known.
        let meanA = s.meanA, stdA = s.stdA, meanL = s.meanL
        for y in p.y0..<p.y1 {
            for x in p.x0..<p.x1 {
                let i = y * planes.width + x
                if Double(planes.redGreen[i]) > meanA + 2 * stdA && Double(planes.lightness[i]) < meanL { s.spots += 1 }
            }
        }
        return s
    }
}
