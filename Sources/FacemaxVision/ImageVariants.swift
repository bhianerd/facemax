import CoreGraphics
import CoreImage
import Foundation

/// Controlled edits of a real photo, used by the scripted self-test to check that each
/// reading moves the right way (more red -> redness up, darker lower face -> beard up, tilt -> roll up).
public enum ImageVariants {
    static let context = CIContext()

    /// Shifts the whole photo toward red.
    public static func redder(_ image: CGImage, amount: Double = 0.12) -> CGImage? {
        let ci = CIImage(cgImage: image)
        let filter = CIFilter(name: "CIColorMatrix")!
        filter.setValue(ci, forKey: kCIInputImageKey)
        filter.setValue(CIVector(x: 1 + amount, y: 0, z: 0, w: 0), forKey: "inputRVector")
        filter.setValue(CIVector(x: 0, y: 1 - amount / 2, z: 0, w: 0), forKey: "inputGVector")
        filter.setValue(CIVector(x: 0, y: 0, z: 1 - amount / 2, w: 0), forKey: "inputBVector")
        return render(filter.outputImage, extent: ci.extent)
    }

    /// Darkens a horizontal band of the photo (top-left normalized y range), like heavier facial hair.
    public static func darkenBand(_ image: CGImage, fromY: Double, toY: Double, faceX: ClosedRange<Double>,
                                  amount: Double = 0.35) -> CGImage? {
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        // Core Graphics origin is bottom-left.
        let rect = CGRect(x: faceX.lowerBound * Double(w), y: (1 - toY) * Double(h),
                          width: (faceX.upperBound - faceX.lowerBound) * Double(w), height: (toY - fromY) * Double(h))
        ctx.setFillColor(CGColor(red: 0.12, green: 0.09, blue: 0.07, alpha: amount))
        ctx.fill(rect)
        return ctx.makeImage()
    }

    /// Rotates the photo around its center, cropping to the original size.
    public static func rotated(_ image: CGImage, degrees: Double) -> CGImage? {
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(gray: 0.5, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.translateBy(x: Double(w) / 2, y: Double(h) / 2)
        ctx.rotate(by: degrees * .pi / 180)
        ctx.translateBy(x: -Double(w) / 2, y: -Double(h) / 2)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    /// Lowers overall brightness, like a dim room.
    public static func dimmer(_ image: CGImage, ev: Double = -1.6) -> CGImage? {
        let ci = CIImage(cgImage: image)
        let filter = CIFilter(name: "CIExposureAdjust")!
        filter.setValue(ci, forKey: kCIInputImageKey)
        filter.setValue(ev, forKey: kCIInputEVKey)
        return render(filter.outputImage, extent: ci.extent)
    }

    static func render(_ image: CIImage?, extent: CGRect) -> CGImage? {
        guard let image else { return nil }
        return context.createCGImage(image, from: extent)
    }
}
