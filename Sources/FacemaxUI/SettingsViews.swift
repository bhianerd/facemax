import AppKit
import ServiceManagement
import SwiftUI
import FacemaxCore

public enum AutoSnap {
    public static let explanation = "When your face fits the outline, Facemax counts down 3 seconds and takes the photo. Turn this off to press Take photo yourself."
}

/// One line that says when the reminder comes, for the menu.
public enum ReminderSummary {
    public static func text(enabled: Bool, modeRaw: String, minutes: Int) -> String {
        guard enabled else { return "Daily reminder is off." }
        switch CaptureMode(rawValue: modeRaw) ?? .atTime {
        case .firstOpen:
            return "Reminder: the first time you open your Mac each day."
        case .atTime:
            let date = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
            return "Reminder: every day at \(date.formatted(date: .omitted, time: .shortened))."
        }
    }
}

/// The reminder controls, shared by Settings and the first-open setup.
struct ReminderFields: View {
    @AppStorage(SettingsKey.enabled) private var enabled = true
    @AppStorage(SettingsKey.mode) private var modeRaw = CaptureMode.atTime.rawValue
    @AppStorage(SettingsKey.minutes) private var minutes = 9 * 60

    private var timeBinding: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
        } set: { date in
            let c = Calendar.current.dateComponents([.hour, .minute], from: date)
            minutes = (c.hour ?? 9) * 60 + (c.minute ?? 0)
        }
    }

    var body: some View {
        Toggle("Remind me daily", isOn: $enabled)
        if enabled {
            Picker("When", selection: $modeRaw) {
                ForEach(CaptureMode.allCases) { Text($0.title).tag($0.rawValue) }
            }
            if modeRaw == CaptureMode.atTime.rawValue {
                DatePicker("Time", selection: timeBinding, displayedComponents: .hourAndMinute)
            }
        }
    }
}

/// Reminder, camera and login settings, in their own window so the menu stays short.
@MainActor
public struct SettingsView: View {
    @ObservedObject var model: AppModel
    @AppStorage(SettingsKey.autoSnap) private var autoSnap = true
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    public init(model: AppModel) { self.model = model }

    public static let width: CGFloat = 460

    public var body: some View {
        Form {
            Section("Daily reminder") {
                ReminderFields()
            }
            Section {
                Toggle("Snap automatically when lined up", isOn: $autoSnap)
            } header: {
                Text("Camera")
            } footer: {
                Text(AutoSnap.explanation).font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                Toggle("Open at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                LabeledContent("Photos") {
                    Button("Show in Finder") { model.revealPhotos() }
                }
            } header: {
                Text("This Mac")
            } footer: {
                Text("Photos and scores stay on this Mac. Nothing is uploaded.")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        .frame(width: SettingsView.width)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Shown once, before any photo: what Facemax does, how auto-snap works, and when it reminds you.
@MainActor
public struct WelcomeView: View {
    @AppStorage(SettingsKey.autoSnap) private var autoSnap = true
    var onStart: () -> Void
    var onLater: () -> Void

    public init(onStart: @escaping () -> Void, onLater: @escaping () -> Void) {
        self.onStart = onStart
        self.onLater = onLater
    }

    public static let width: CGFloat = 540

    static func blurb(_ category: ScoreCategory) -> String {
        switch category {
        case .skin: return "Redness, texture and dark circles"
        case .grooming: return "Beard, brows and hair"
        case .posture: return "How you hold your head and shoulders"
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Welcome to Facemax", systemImage: "face.smiling").headline(Theme.display)
            Text("Once a day, Facemax takes a shoulders-up photo with your Mac's camera, checks it on this Mac, and scores three things against your own usual:")
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 12) {
                ForEach(ScoreCategory.allCases) { category in
                    VStack(spacing: 6) {
                        Image(systemName: category.symbol).font(.title2)
                        Text(category.title).font(.callout.weight(.semibold))
                        Text(Self.blurb(category)).font(.caption).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            Text("There's no looks score, the first few days are for learning your usual, and photos never leave this Mac.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

            GroupBox {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Snap automatically when lined up", isOn: $autoSnap)
                    Text(AutoSnap.explanation).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
            } label: {
                Text("Taking the photo").font(.headline)
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 8) { ReminderFields() }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
            } label: {
                Text("Daily reminder").font(.headline)
            }

            HStack {
                Button("Later", action: onLater).keyboardShortcut(.cancelAction)
                Spacer()
                Button("Take my first photo", action: onStart)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(PillButtonStyle(large: true))
            }
        }
        .padding(20)
        .frame(width: WelcomeView.width)
        .fixedSize(horizontal: false, vertical: true)
    }
}
