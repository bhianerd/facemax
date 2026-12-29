import Foundation

public enum CaptureMode: String, CaseIterable, Codable, Sendable, Identifiable {
    /// Ask at a set time each day (or at the next wake/unlock if the Mac was asleep then).
    case atTime
    /// Ask the first time the Mac is opened or unlocked each day, after 5 am.
    case firstOpen
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .atTime: return "At a set time"
        case .firstOpen: return "First time I open my Mac"
        }
    }
}

public enum CaptureTrigger: Sendable {
    /// App launch, wake from sleep, or screen unlock.
    case opened
    /// Periodic check while the Mac is in use.
    case timer
}

public enum SchedulePolicy {
    public static let earliestHour = 5
    public static let quietMinutesAfterPrompt: TimeInterval = 60 * 60

    /// Whether to bring up the camera window now.
    public static func isDue(mode: CaptureMode, minutesAfterMidnight: Int, trigger: CaptureTrigger, now: Date,
                             hasPhotoToday: Bool, lastPrompt: Date?, calendar: Calendar = .current) -> Bool {
        if hasPhotoToday { return false }
        if let last = lastPrompt, now.timeIntervalSince(last) < quietMinutesAfterPrompt { return false }
        let c = calendar.dateComponents([.hour, .minute], from: now)
        let minutes = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        switch mode {
        case .firstOpen:
            return trigger == .opened && minutes >= earliestHour * 60
        case .atTime:
            return minutes >= minutesAfterMidnight
        }
    }
}
