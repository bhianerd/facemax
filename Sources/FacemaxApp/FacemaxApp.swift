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
                        onProgress: { delegate.windows.showProgress() })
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
        let scheduler = Scheduler(model: model) { [weak self] in self?.windows.showCapture() }
        scheduler.start()
        self.scheduler = scheduler
    }
}

/// Opens the camera and progress windows. Menu bar apps have no main window, so these are plain NSWindows.
@MainActor
final class WindowManager {
    let model: AppModel
    private var captureWindow: NSWindow?
    private var progressWindow: NSWindow?
    private var closeObservers: [NSObjectProtocol] = []

    init(model: AppModel) { self.model = model }

    func showCapture() {
        if let window = captureWindow, window.isVisible {
            bringToFront(window)
            return
        }
        let view = CaptureView(model: model) { [weak self] in
            // Close after the button's action finishes, since closing removes the view.
            Task { @MainActor in self?.captureWindow?.close() }
        }
        let window = makeWindow(title: "Today's photo", content: view)
        captureWindow = window
        bringToFront(window)
    }

    func showProgress() {
        if let window = progressWindow, window.isVisible {
            bringToFront(window)
            return
        }
        let window = makeWindow(title: "Facemax progress", content: ProgressRoot(model: model))
        progressWindow = window
        bringToFront(window)
    }

    private func makeWindow<Content: View>(title: String, content: Content) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: content))
        window.title = title
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.center()
        // Closing removes the SwiftUI view, which turns the camera off.
        closeObservers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main) { note in
                (note.object as? NSWindow)?.contentViewController = nil
            })
        return window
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
        guard defaults.bool(forKey: SettingsKey.enabled) else { return }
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
