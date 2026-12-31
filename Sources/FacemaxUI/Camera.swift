import AppKit
import AVFoundation
import CoreImage
import Foundation
import SwiftUI
import Vision

/// Where the face should sit in the camera frame, shared by the outline and the fit check.
/// Normalized coordinates, top-left origin, in the mirrored (what-you-see) frame.
public enum CaptureGuide {
    public static let aspect: CGFloat = 16.0 / 9.0
    /// Center of the face (brows to chin).
    public static let faceCenter = CGPoint(x: 0.5, y: 0.42)
    /// Face height as a fraction of frame height.
    public static let faceHeight: CGFloat = 0.36
    static let centerTolerance: CGFloat = 0.06
}

public enum Fit: Equatable, Sendable {
    case noFace, tooFar, tooClose, moveLeft, moveRight, moveUp, moveDown, good

    public var message: String {
        switch self {
        case .noFace: return "Looking for your face…"
        case .tooFar: return "Come a little closer"
        case .tooClose: return "Sit back a little"
        case .moveLeft: return "Move a little to the left"
        case .moveRight: return "Move a little to the right"
        case .moveUp: return "Raise your head or the screen a little"
        case .moveDown: return "Lower your head or the screen a little"
        case .good: return "Hold still"
        }
    }

    /// `box` is the face box in the mirrored frame, top-left origin.
    static func evaluate(_ box: CGRect?) -> Fit {
        guard let box else { return .noFace }
        let target = CaptureGuide.faceHeight
        if box.height < target * 0.8 { return .tooFar }
        if box.height > target * 1.25 { return .tooClose }
        let tol = CaptureGuide.centerTolerance
        if box.midX < CaptureGuide.faceCenter.x - tol { return .moveRight }
        if box.midX > CaptureGuide.faceCenter.x + tol { return .moveLeft }
        if box.midY < CaptureGuide.faceCenter.y - tol { return .moveDown }
        if box.midY > CaptureGuide.faceCenter.y + tol { return .moveUp }
        return .good
    }
}

/// Holds the newest camera frame and checks face position a few times a second.
final class FrameSink: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var latest: CVPixelBuffer?
    private var lastCheck = Date.distantPast
    var onFit: (@Sendable (Fit) -> Void)?
    /// Called with the run number once the first frame of that run arrives.
    var onFirstFrame: (@Sendable (Int) -> Void)?
    private var waitingForFirstFrame = true
    /// Which camera run the stored frame belongs to. Frames only count for the run that's current.
    private var run = 0
    /// Frames presented before this time came from an earlier run and are dropped.
    private var runStart = CMTime.positiveInfinity

    /// Forgets the last frame and starts counting frames for `run`. Called on the camera queue,
    /// after the previous run has stopped, so a late frame from before can't be kept.
    /// `since` is the session clock's time when this run began; anything presented earlier is
    /// from before and never counts, however late its callback arrives.
    func reset(run: Int, since: CMTime = .positiveInfinity) {
        lock.lock()
        latest = nil
        waitingForFirstFrame = true
        self.run = run
        runStart = since
        lock.unlock()
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let presented = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        lock.lock()
        // Only frames presented after the current run began count. A frame without a valid
        // timestamp can't prove that, so it's dropped too.
        guard presented.isValid, CMTimeCompare(presented, runStart) >= 0 else {
            lock.unlock()
            return
        }
        latest = buffer
        let first = waitingForFirstFrame
        waitingForFirstFrame = false
        let run = self.run
        lock.unlock()
        if first { onFirstFrame?(run) }
        let now = Date()
        guard now.timeIntervalSince(lastCheck) > 0.25 else { return }
        lastCheck = now
        let request = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cvPixelBuffer: buffer, options: [:]).perform([request])
        let face = request.results?.max { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }
        let box = face.map { f -> CGRect in
            let b = f.boundingBox
            // Vision: bottom-left origin, unmirrored. Convert to the mirrored, top-left frame you see.
            return CGRect(x: 1 - b.maxX, y: 1 - b.maxY, width: b.width, height: b.height)
        }
        onFit?(Fit.evaluate(box))
    }

    /// The newest frame, only if it belongs to `run`.
    func snapshot(run: Int) -> CVPixelBuffer? {
        lock.lock(); defer { lock.unlock() }
        return self.run == run ? latest : nil
    }
}

@MainActor
public final class CameraController: ObservableObject {
    @Published public private(set) var fit: Fit = .noFace
    @Published public private(set) var isRunning = false
    /// True once a frame from the current run has arrived; capture waits for it.
    @Published public private(set) var hasFrame = false
    @Published public private(set) var accessDenied = false
    @Published public private(set) var noCamera = false

    public let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let queue = DispatchQueue(label: "facemax.camera")
    private let sink = FrameSink()
    private let ciContext = CIContext()
    private var configured = false
    /// Bumped on every start and stop. Callbacks from an older run are ignored.
    private var run = 0

    public init() {
        sink.onFit = { @Sendable [weak self] fit in
            Task { @MainActor in self?.fit = fit }
        }
        sink.onFirstFrame = { @Sendable [weak self] run in
            Task { @MainActor in
                guard let self, self.isRunning, self.run == run else { return }
                self.hasFrame = true
            }
        }
    }

    public func start() async {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .video) else { accessDenied = true; return }
        default:
            accessDenied = true
            return
        }
        if !configured {
            guard configure() else { noCamera = true; return }
            configured = true
        }
        run += 1
        let run = self.run, sink = self.sink, session = self.session
        hasFrame = false
        fit = .noFace
        // Same serial queue as the frame callbacks and any pending stop: the reset happens after
        // the old run has stopped and before the new one starts.
        queue.async {
            let clock = session.synchronizationClock ?? CMClockGetHostTimeClock()
            sink.reset(run: run, since: CMClockGetTime(clock))
            session.startRunning()
        }
        isRunning = true
    }

    public func stop() {
        run += 1
        let run = self.run, sink = self.sink, session = self.session
        queue.async {
            session.stopRunning()
            sink.reset(run: run)
        }
        isRunning = false
        hasFrame = false
    }

    /// The current frame, mirrored to match what you see on screen.
    public func capture() -> CGImage? {
        guard isRunning, hasFrame, let buffer = sink.snapshot(run: run) else { return nil }
        let image = CIImage(cvPixelBuffer: buffer).oriented(.upMirrored)
        return ciContext.createCGImage(image, from: image.extent)
    }

    private func configure() -> Bool {
        guard let device = Self.preferredCamera(), let input = try? AVCaptureDeviceInput(device: device) else { return false }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = session.canSetSessionPreset(.hd1280x720) ? .hd1280x720 : .high
        guard session.canAddInput(input) else { return false }
        session.addInput(input)
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(sink, queue: queue)
        guard session.canAddOutput(output) else { return false }
        session.addOutput(output)
        return true
    }

    /// The built-in FaceTime camera when there is one.
    static func preferredCamera() -> AVCaptureDevice? {
        let builtIn = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera],
                                                       mediaType: .video, position: .unspecified).devices
        return builtIn.first ?? AVCaptureDevice.default(for: .video)
    }
}

/// Live camera preview, mirrored like a mirror.
public struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession
    public init(session: AVCaptureSession) { self.session = session }

    public func makeNSView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        return view
    }

    public func updateNSView(_ view: PreviewView, context: Context) { view.applyMirroring() }

    public final class PreviewView: NSView {
        let previewLayer = AVCaptureVideoPreviewLayer()

        public override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer = CALayer()
            layer?.backgroundColor = NSColor.black.cgColor
            previewLayer.videoGravity = .resizeAspectFill
            layer?.addSublayer(previewLayer)
        }

        public required init?(coder: NSCoder) { fatalError("not used") }

        public override func layout() {
            super.layout()
            previewLayer.frame = bounds
            applyMirroring()
        }

        func applyMirroring() {
            guard let connection = previewLayer.connection, connection.isVideoMirroringSupported else { return }
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
    }
}
