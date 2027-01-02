import AppKit
import SwiftUI
import FacemaxCore
import FacemaxUI

@main
struct FacemaxApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent(model: delegate.model,
                        onCapture: { delegate.windows.showCapture() },
                        onProgress: { delegate.windows.showProgress() },
                        onSettings: { delegate.windows.showSettings() },
                        onReport: { delegate.windows.showReport() })
        } label: {
            MenuIcon(model: delegate.model)
        }
        .menuBarExtraStyle(.window)
    }
}

struct MenuIcon: View {
    @ObservedObject var model: AppModel
    var body: some View {
        Image(systemName: model.today == nil ? "face.dashed" : "face.smiling")
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model: AppModel
    let windows: WindowManager
    private var scheduler: Scheduler?

    override init() {
        SettingsKey.register()
        model = AppModel()
        windows = WindowManager(model: model)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: SettingsKey.onboarded) {
            if model.records.isEmpty {
                // First open: explain auto-snap and the reminder before the camera ever comes up.
                windows.showWelcome()
            } else {
                defaults.set(true, forKey: SettingsKey.onboarded)
            }
        }
        let scheduler = Scheduler(model: model) { [weak self] in self?.windows.showCapture() }
        scheduler.start()
        self.scheduler = scheduler
    }
}

/// Opens the app's windows. Menu bar apps have no main window, so these are plain NSWindows.
@MainActor
final class WindowManager {
    let model: AppModel
    private var windows: [String: NSWindow] = [:]
    private var closeObservers: [NSObjectProtocol] = []

    init(model: AppModel) { self.model = model }

    func showCapture() {
        show("capture", title: "Today's photo", resizable: false) { [weak self] in
            CaptureView(model: self?.model ?? AppModel(), onDone: {
                // Close after the button's action finishes, since closing removes the view.
                Task { @MainActor in self?.windows["capture"]?.close() }
            }, onFullReport: { record in
                Task { @MainActor in
                    self?.windows["capture"]?.close()
                    self?.showReport(day: record.day)
                }
            })
        }
    }

    func showProgress() {
        show("progress", title: "Facemax progress", resizable: true) { [weak self] in
            ProgressRoot(model: self?.model ?? AppModel())
        }
    }

    func showReport(day: String? = nil) {
        windows["report"]?.close()
        show("report", title: "Facemax report", resizable: true) { [weak self] in
            FullReportView(model: self?.model ?? AppModel(), day: day)
        }
    }

    func showSettings() {
        show("settings", title: "Facemax settings", resizable: false) { [weak self] in
            SettingsView(model: self?.model ?? AppModel())
        }
    }

    func showWelcome() {
        // "Later" and closing the window count as a reminder just shown, so the usual one-hour
        // cooldown applies and the camera doesn't open minutes after the setup was dismissed.
        let dismissed = {
            UserDefaults.standard.set(true, forKey: SettingsKey.onboarded)
            UserDefaults.standard.set(Date(), forKey: SettingsKey.lastPrompt)
        }
        var finished = false
        let finish: (Bool) -> Void = { [weak self] takePhoto in
            finished = true
            if takePhoto { UserDefaults.standard.set(true, forKey: SettingsKey.onboarded) } else { dismissed() }
            Task { @MainActor in
                self?.windows["welcome"]?.close()
                if takePhoto { self?.showCapture() }
            }
        }
        show("welcome", title: "Welcome to Facemax", resizable: false,
             onClose: { if !finished { dismissed() } }) {
            WelcomeView(onStart: { finish(true) }, onLater: { finish(false) })
        }
    }

    private func show<Content: View>(_ key: String, title: String, resizable: Bool,
                                     onClose: (() -> Void)? = nil, content: () -> Content) {
        if let window = windows[key], window.isVisible {
            bringToFront(window)
            return
        }
        let hosting = NSHostingController(rootView: content())
        let window = NSWindow(contentViewController: hosting)
        window.title = title
        window.styleMask = resizable ? [.titled, .closable, .miniaturizable, .resizable] : [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        // Open at the size the content asks for. The camera window's size is fixed in CaptureLayout.
        window.setContentSize(hosting.view.fittingSize)
        window.center()
        // Closing removes the SwiftUI view, which turns the camera off.
        closeObservers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main) { note in
                (note.object as? NSWindow)?.contentViewController = nil
                onClose?()
            })
        windows[key] = window
        bringToFront(window)
    }

    private func bringToFront(_ window: NSWindow) {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

/// Decides when to bring up the camera: at the set time, or the first open/unlock of the day.
@MainActor
final class Scheduler {
    private let model: AppModel
    private let prompt: () -> Void
    private var timer: Timer?
    /// Saved so quitting and reopening within the hour doesn't bring the camera straight back.
    private var lastPrompt: Date? {
        get { UserDefaults.standard.object(forKey: SettingsKey.lastPrompt) as? Date }
        set { UserDefaults.standard.set(newValue, forKey: SettingsKey.lastPrompt) }
    }
    private var observers: [NSObjectProtocol] = []

    init(model: AppModel, prompt: @escaping () -> Void) {
        self.model = model
        self.prompt = prompt
    }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.check(.timer) }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.check(.opened) }
        })
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.check(.opened) }
            })
        // Launching counts as opening the Mac (for example at login).
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            self?.check(.opened)
        }
    }

    func check(_ trigger: CaptureTrigger) {
        let defaults = UserDefaults.standard
        // Never before the first-open setup, so the camera doesn't appear unexplained.
        guard defaults.bool(forKey: SettingsKey.onboarded), defaults.bool(forKey: SettingsKey.enabled) else { return }
        model.reload()
        let mode = CaptureMode(rawValue: defaults.string(forKey: SettingsKey.mode) ?? "") ?? .atTime
        let now = Date()
        if SchedulePolicy.isDue(mode: mode, minutesAfterMidnight: defaults.integer(forKey: SettingsKey.minutes),
                                trigger: trigger, now: now, hasPhotoToday: model.today != nil, lastPrompt: lastPrompt) {
            lastPrompt = now
            prompt()
        }
    }
}
