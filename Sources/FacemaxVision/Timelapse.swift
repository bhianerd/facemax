import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation
import FacemaxCore

/// Makes an MP4 from the daily photos, lining each one up by the eyes so the face stays still.
public enum Timelapse {
    public static let outputSize = CGSize(width: 1080, height: 1350) // 4:5, shoulders-up
    /// Where the eyes land in the output, as a fraction of width/height from the top-left.
    static let targetLeftEye = CGPoint(x: 0.40, y: 0.40)
    static let targetRightEye = CGPoint(x: 0.60, y: 0.40)

    public static func export(records: [DayRecord], store: Store, to url: URL,
                              framesPerSecond: Int32 = 8,
                              progress: ((Double) -> Void)? = nil) async throws {
        let usable = records.filter { $0.measurement.leftEye != nil && $0.measurement.rightEye != nil }
        guard !usable.isEmpty else { throw CocoaError(.fileReadNoSuchFile) }
        // Write next to the destination and swap it in only once the video is finished,
        // so a failed export never removes an existing file.
        let temp = url.deletingLastPathComponent()
            .appendingPathComponent(".facemax-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: temp) }

        let writer = try AVAssetWriter(outputURL: temp, fileType: .mp4)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(outputSize.width),
            AVVideoHeightKey: Int(outputSize.height),
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: Int(outputSize.width),
            kCVPixelBufferHeightKey as String: Int(outputSize.height),
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)

        var frame: Int64 = 0
        for (index, record) in usable.enumerated() {
            guard let image = ImageFiles.load(store.photoURL(for: record)),
                  let buffer = alignedFrame(image: image, measurement: record.measurement, pool: adaptor.pixelBufferPool)
            else { continue }
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 10_000_000) }
            adaptor.append(buffer, withPresentationTime: CMTime(value: frame, timescale: framesPerSecond))
            frame += 1
            progress?(Double(index + 1) / Double(usable.count))
        }
        input.markAsFinished()
        await writer.finishWriting()
        if writer.status != .completed { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: temp)
        } else {
            try FileManager.default.moveItem(at: temp, to: url)
        }
    }

    /// Draws one photo into an output-sized frame so its eyes land on the target points.
    public static func alignedImage(image: CGImage, measurement: FaceReading) -> CGImage? {
        let w = Int(outputSize.width), h = Int(outputSize.height)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue) else { return nil }
        draw(image: image, measurement: measurement, in: ctx, width: w, height: h)
        return ctx.makeImage()
    }

    static func alignedFrame(image: CGImage, measurement: FaceReading, pool: CVPixelBufferPool?) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        if let pool {
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        } else {
            CVPixelBufferCreate(nil, Int(outputSize.width), Int(outputSize.height), kCVPixelFormatType_32ARGB, nil, &buffer)
        }
        guard let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
        guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue) else { return nil }
        draw(image: image, measurement: measurement, in: ctx, width: w, height: h)
        return buffer
    }

    static func draw(image: CGImage, measurement: FaceReading, in ctx: CGContext, width w: Int, height h: Int) {
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        guard let le = measurement.leftEye, let re = measurement.rightEye else { return }
        let iw = CGFloat(image.width), ih = CGFloat(image.height)
        // Core Graphics draws with the origin at the bottom-left, so flip y.
        let srcL = CGPoint(x: le.x * iw, y: (1 - le.y) * ih)
        let srcR = CGPoint(x: re.x * iw, y: (1 - re.y) * ih)
        let dstL = CGPoint(x: targetLeftEye.x * CGFloat(w), y: (1 - targetLeftEye.y) * CGFloat(h))
        let dstR = CGPoint(x: targetRightEye.x * CGFloat(w), y: (1 - targetRightEye.y) * CGFloat(h))
        let srcDist = max(hypot(srcR.x - srcL.x, srcR.y - srcL.y), 1)
        let dstDist = hypot(dstR.x - dstL.x, dstR.y - dstL.y)
        let angle = atan2(dstR.y - dstL.y, dstR.x - dstL.x) - atan2(srcR.y - srcL.y, srcR.x - srcL.x)
        ctx.saveGState()
        ctx.interpolationQuality = .high
        ctx.translateBy(x: dstL.x, y: dstL.y)
        ctx.rotate(by: angle)
        ctx.scaleBy(x: dstDist / srcDist, y: dstDist / srcDist)
        ctx.translateBy(x: -srcL.x, y: -srcL.y)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: iw, height: ih))
        ctx.restoreGState()
    }
}
