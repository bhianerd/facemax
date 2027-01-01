import AppKit
import ServiceManagement
import SwiftUI
import FacemaxCore

/// The menu bar window.
@MainActor
public struct MenuContent: View {
    @ObservedObject var model: AppModel
    @AppStorage(SettingsKey.enabled) private var enabled = true
    @AppStorage(SettingsKey.mode) private var modeRaw = CaptureMode.atTime.rawValue
    @AppStorage(SettingsKey.minutes) private var minutes = 9 * 60
    @AppStorage(SettingsKey.autoSnap) private var autoSnap = true
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    var onCapture: () -> Void
    var onProgress: () -> Void

    public init(model: AppModel, onCapture: @escaping () -> Void, onProgress: @escaping () -> Void) {
        self.model = model
        self.onCapture = onCapture
        self.onProgress = onProgress
    }

    private var timeBinding: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
        } set: { date in
            let c = Calendar.current.dateComponents([.hour, .minute], from: date)
            minutes = (c.hour ?? 9) * 60 + (c.minute ?? 0)
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Facemax").font(.headline)
            if let today = model.today {
                ReportCard(record: today, image: model.image(for: today))
            } else if let latest = model.latest {
                Text("No photo yet today. Last check:").font(.callout).foregroundStyle(.secondary)
                ReportCard(record: latest, image: model.image(for: latest), showDate: true)
            } else {
                Text("Take your first photo to start. Scores compare you with your own usual, so the first few days are for learning it.")
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Button(model.today == nil ? "Take today's photo" : "Retake today's photo", action: onCapture)
                    .keyboardShortcut("t")
                Button("Progress…", action: onProgress).disabled(model.records.isEmpty)
            }

            Divider()
            Toggle("Remind me daily", isOn: $enabled)
            if enabled {
                Picker("When", selection: $modeRaw) {
                    ForEach(CaptureMode.allCases) { Text($0.title).tag($0.rawValue) }
                }
                if modeRaw == CaptureMode.atTime.rawValue {
                    DatePicker("Time", selection: timeBinding, displayedComponents: .hourAndMinute)
                }
            }
            Toggle("Snap automatically when lined up", isOn: $autoSnap)
            Toggle("Open at login", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, on in
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                    } catch {
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                    }
                }

            Divider()
            HStack {
                Button("Photos folder") { model.revealPhotos() }
                Spacer()
                Text("Photos stay on this Mac.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 380)
    }
}
