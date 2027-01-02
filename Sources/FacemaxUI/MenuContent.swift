import AppKit
import SwiftUI
import FacemaxCore

/// The menu bar window: today's scores and tip, one photo button, and links to the other windows.
@MainActor
public struct MenuContent: View {
    @ObservedObject var model: AppModel
    @AppStorage(SettingsKey.enabled) private var enabled = true
    @AppStorage(SettingsKey.mode) private var modeRaw = CaptureMode.atTime.rawValue
    @AppStorage(SettingsKey.minutes) private var minutes = 9 * 60
    var onCapture: () -> Void
    var onProgress: () -> Void
    var onSettings: () -> Void
    var onReport: () -> Void

    public static let width: CGFloat = 380

    public init(model: AppModel, onCapture: @escaping () -> Void, onProgress: @escaping () -> Void,
                onSettings: @escaping () -> Void, onReport: @escaping () -> Void = {}) {
        self.model = model
        self.onCapture = onCapture
        self.onProgress = onProgress
        self.onSettings = onSettings
        self.onReport = onReport
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Facemax").headline(Theme.tagline)
                Spacer()
                Text(Date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                    .font(.caption).foregroundStyle(.secondary)
            }

            if let today = model.today {
                ReportCard(record: today, image: model.image(for: today))
            } else if let latest = model.latest {
                Text("No photo yet today. Your last check:").font(.callout).foregroundStyle(.secondary)
                ReportCard(record: latest, image: model.image(for: latest), showDate: true)
            } else {
                Text("Take your first photo to start. Scores compare you with your own usual, so the first few days are for learning it.")
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button(action: onCapture) {
                Text(model.today == nil ? "Take today's photo" : "Retake today's photo").frame(maxWidth: .infinity)
            }
            .buttonStyle(PillButtonStyle(large: true))
            .keyboardShortcut("t")

            if let error = model.lastError {
                Text(error).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }

            Text(ReminderSummary.text(enabled: enabled, modeRaw: modeRaw, minutes: minutes))
                .font(.caption).foregroundStyle(.secondary)

            Divider()
            HStack {
                Button("Full report", action: onReport).disabled(model.latest?.report == nil)
                Button("Progress", action: onProgress).disabled(model.records.isEmpty)
                Button("Settings…", action: onSettings).keyboardShortcut(",")
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q")
            }
            .buttonStyle(.borderless)
        }
        .padding(14)
        .frame(width: MenuContent.width)
    }
}
