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

    public init(model: AppModel, onDone: @escaping () -> Void) {
        self.model = model
        self.onDone = onDone
    }

    public var body: some View {
        VStack(spacing: 12) {
            if let result {
                ReportCard(record: result, image: model.image(for: result))
                HStack {
                    Button("Retake") { self.result = nil; resetHold(); Task { await camera.start() } }
                    Spacer()
                    Button("Done") { onDone() }.keyboardShortcut(.defaultAction)
                }
            } else {
                ZStack {
                    CameraPreview(session: camera.session)
                    OutlineOverlay(good: camera.fit == .good)
                    if let countdown {
                        Text("\(countdown)").font(.system(size: 72, weight: .bold, design: .rounded))
                            .foregroundStyle(.white).shadow(radius: 6)
                    }
                    if working { ProgressView().controlSize(.large) }
                }
                .aspectRatio(CaptureGuide.aspect, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12))

                Text(statusText).font(.headline)
                if let error { Text(error).foregroundStyle(.red).font(.callout) }
                HStack {
                    Toggle("Snap automatically when lined up", isOn: $autoSnap).toggleStyle(.checkbox)
                    Spacer()
                    Button("Not now") { onDone() }
                    Button("Take photo") { Task { await snap() } }
                        .keyboardShortcut(.defaultAction)
                        .disabled(working || !camera.isRunning || !camera.hasFrame)
                }
            }
        }
        .padding(16)
        .frame(minWidth: 680)
        .task { await camera.start() }
        .onDisappear { camera.stop() }
        .onReceive(ticker) { _ in tick() }
    }

    private var statusText: String {
        if camera.accessDenied { return "Camera access is off. Turn it on in System Settings > Privacy & Security > Camera." }
        if camera.noCamera { return "No camera found." }
        if working { return "Checking your photo on this Mac…" }
        return camera.fit.message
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
