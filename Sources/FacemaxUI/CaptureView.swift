import AppKit
import SwiftUI
import FacemaxCore

/// Head-and-shoulders outline drawn over the preview so every day's photo lines up.
public struct OutlineOverlay: View {
    var good: Bool
    public init(good: Bool) { self.good = good }

    public var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let faceH = CaptureGuide.faceHeight * h
            let headH = faceH * 1.45
            let headW = headH * 0.74
            let cx = CaptureGuide.faceCenter.x * w
            let headCY = CaptureGuide.faceCenter.y * h - faceH * 0.08
            Path { p in
                p.addEllipse(in: CGRect(x: cx - headW / 2, y: headCY - headH / 2, width: headW, height: headH))
                let neckTop = headCY + headH / 2 - faceH * 0.05
                let neckHalf = headW * 0.22
                let shoulderY = neckTop + faceH * 0.38
                p.move(to: CGPoint(x: cx - neckHalf, y: neckTop))
                p.addLine(to: CGPoint(x: cx - neckHalf, y: shoulderY - faceH * 0.12))
                p.addQuadCurve(to: CGPoint(x: cx - headW * 1.6, y: h),
                               control: CGPoint(x: cx - headW * 1.55, y: shoulderY - faceH * 0.05))
                p.move(to: CGPoint(x: cx + neckHalf, y: neckTop))
                p.addLine(to: CGPoint(x: cx + neckHalf, y: shoulderY - faceH * 0.12))
                p.addQuadCurve(to: CGPoint(x: cx + headW * 1.6, y: h),
                               control: CGPoint(x: cx + headW * 1.55, y: shoulderY - faceH * 0.05))
            }
            .stroke(good ? Color.green : Color.white.opacity(0.85),
                    style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: good ? [] : [10, 8]))
        }
        .allowsHitTesting(false)
    }
}

/// Fixed sizes for the camera window. The live preview is an AppKit view with no natural size,
/// so it gets an explicit frame; with only an aspect ratio it collapsed to a sliver on a real Mac.
public enum CaptureLayout {
    public static let previewSize = CGSize(width: 640, height: 360)
    /// Both the camera screen and the result screen use this, so the window never jumps in size.
    public static let windowSize = CGSize(width: 672, height: 500)
}

/// What kind of instruction is showing, which sets its color.
public enum InstructionTone: Sendable {
    case normal, good, problem
    var color: Color {
        switch self {
        case .normal: return Theme.ink
        case .good: return Theme.better
        case .problem: return Theme.caution
        }
    }
}

/// The preview with the outline, countdown and spinner on top, always at full size.
public struct CameraStage<Preview: View>: View {
    var preview: Preview
    var good: Bool
    var countdown: Int?
    var working: Bool

    public init(preview: Preview, good: Bool, countdown: Int? = nil, working: Bool = false) {
        self.preview = preview
        self.good = good
        self.countdown = countdown
        self.working = working
    }

    public var body: some View {
        ZStack {
            Color.black
            preview
            OutlineOverlay(good: good)
            if let countdown {
                Text("\(countdown)").font(.system(size: 72, weight: .bold, design: .rounded))
                    .foregroundStyle(.white).shadow(radius: 6)
            }
            if working { ProgressView().controlSize(.large) }
        }
        .frame(width: CaptureLayout.previewSize.width, height: CaptureLayout.previewSize.height)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

/// The camera screen: preview, one instruction, and the two buttons.
public struct CaptureCameraLayout<Preview: View>: View {
    var stage: CameraStage<Preview>
    var instruction: String
    var tone: InstructionTone
    var autoSnap: Bool
    var canTake: Bool
    var showOpenSettings: Bool
    var onNotNow: () -> Void
    var onTake: () -> Void

    public init(stage: CameraStage<Preview>, instruction: String, tone: InstructionTone, autoSnap: Bool,
                canTake: Bool, showOpenSettings: Bool = false,
                onNotNow: @escaping () -> Void, onTake: @escaping () -> Void) {
        self.stage = stage
        self.instruction = instruction
        self.tone = tone
        self.autoSnap = autoSnap
        self.canTake = canTake
        self.showOpenSettings = showOpenSettings
        self.onNotNow = onNotNow
        self.onTake = onTake
    }

    public var body: some View {
        VStack(spacing: 14) {
            stage
            Text(instruction)
                .font(.title3.weight(.semibold))
                .foregroundStyle(tone.color)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 44)
            Spacer(minLength: 0)
            HStack {
                Text(autoSnap ? "Auto-snap is on. Change it in Settings." : "Auto-snap is off. Press Take photo when you're ready.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if showOpenSettings {
                    Button("Open Camera Settings") { CameraSettings.open() }
                }
                Button("Not now", action: onNotNow).keyboardShortcut(.cancelAction)
                Button("Take photo", action: onTake)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(PillButtonStyle())
                    .disabled(!canTake)
            }
        }
        .padding(16)
        .frame(width: CaptureLayout.windowSize.width, height: CaptureLayout.windowSize.height)
    }
}

/// Shown after the photo is checked, in the same window size as the camera screen.
public struct CaptureResultLayout: View {
    var record: DayRecord
    var image: NSImage?
    var onRetake: () -> Void
    var onDone: () -> Void
    var onFullReport: (() -> Void)?

    public init(record: DayRecord, image: NSImage?, onRetake: @escaping () -> Void, onDone: @escaping () -> Void,
                onFullReport: (() -> Void)? = nil) {
        self.record = record
        self.image = image
        self.onRetake = onRetake
        self.onDone = onDone
        self.onFullReport = onFullReport
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Today's check").headline(Theme.display)
            ReportCard(record: record, image: image, imageSize: 200)
            Spacer(minLength: 0)
            HStack {
                Button("Retake", action: onRetake)
                Spacer()
                if let onFullReport {
                    Button("See full report", action: onFullReport).buttonStyle(GhostPillButtonStyle())
                }
                Button("Done", action: onDone)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(PillButtonStyle())
            }
        }
        .padding(16)
        .frame(width: CaptureLayout.windowSize.width, height: CaptureLayout.windowSize.height, alignment: .topLeading)
    }
}

enum CameraSettings {
    @MainActor static func open() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
            NSWorkspace.shared.open(url)
        }
    }
}

@MainActor
public struct CaptureView: View {
    @ObservedObject var model: AppModel
    @StateObject private var camera = CameraController()
    @AppStorage(SettingsKey.autoSnap) private var autoSnap = true
    @State private var goodSince: Date?
    @State private var countdown: Int?
    @State private var working = false
    @State private var result: DayRecord?
    @State private var error: String?
    private let ticker = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()
    var onDone: () -> Void
    var onFullReport: ((DayRecord) -> Void)?

    public init(model: AppModel, onDone: @escaping () -> Void, onFullReport: ((DayRecord) -> Void)? = nil) {
        self.model = model
        self.onDone = onDone
        self.onFullReport = onFullReport
    }

    public var body: some View {
        // A ZStack, not a Group: the camera's start/stop handlers must belong to one stable container,
        // not to whichever screen is showing, or showing the result could start the camera again.
        ZStack {
            if let result {
                CaptureResultLayout(record: result, image: model.image(for: result),
                                    onRetake: { self.result = nil; resetHold(); Task { await camera.start() } },
                                    onDone: onDone,
                                    onFullReport: onFullReport.map { open in { open(result) } })
            } else {
                CaptureCameraLayout(
                    stage: CameraStage(preview: CameraPreview(session: camera.session),
                                       good: camera.fit == .good, countdown: countdown, working: working),
                    instruction: instruction.text, tone: instruction.tone, autoSnap: autoSnap,
                    canTake: !working && camera.isRunning && camera.hasFrame,
                    showOpenSettings: camera.accessDenied,
                    onNotNow: onDone, onTake: { Task { await snap() } })
            }
        }
        .task { await camera.start() }
        .onDisappear { camera.stop() }
        .onReceive(ticker) { _ in tick() }
    }

    /// One instruction at a time, the most important first.
    private var instruction: (text: String, tone: InstructionTone) {
        if camera.accessDenied { return ("Camera access is off. Turn it on in Camera settings, then try again.", .problem) }
        if camera.noCamera { return ("No camera found.", .problem) }
        if let error { return (error, .problem) }
        if working { return ("Checking your photo on this Mac…", .normal) }
        if !camera.hasFrame { return ("Starting the camera…", .normal) }
        if camera.fit == .good { return (autoSnap ? "Hold still" : "Looks good. Press Take photo.", .good) }
        return (camera.fit.message, .normal)
    }

    private func tick() {
        guard autoSnap, result == nil, !working, camera.isRunning, camera.hasFrame else {
            resetHold()
            return
        }
        if camera.fit == .good {
            let since = goodSince ?? Date()
            goodSince = since
            let held = Date().timeIntervalSince(since)
            if held >= 1.0 {
                error = nil
                let remaining = 3 - Int(held - 1.0)
                if remaining <= 0 {
                    countdown = nil
                    goodSince = nil
                    Task { await snap() }
                } else {
                    countdown = remaining
                }
            }
        } else {
            goodSince = nil
            countdown = nil
        }
    }

    private func resetHold() {
        goodSince = nil
        countdown = nil
    }

    private func snap() async {
        resetHold()
        guard !working, camera.isRunning, let image = camera.capture() else { return }
        error = nil
        working = true
        defer { working = false }
        do {
            let record = try await model.process(image)
            camera.stop()
            error = nil
            result = record
        } catch {
            self.error = error.localizedDescription
        }
    }
}
