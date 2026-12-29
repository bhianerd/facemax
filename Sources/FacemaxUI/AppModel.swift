import AppKit
import CoreGraphics
import Foundation
import FacemaxCore
import FacemaxVision

public enum SettingsKey {
    public static let enabled = "dailyPromptEnabled"
    public static let mode = "captureMode"
    public static let minutes = "captureMinutesAfterMidnight"
    public static let autoSnap = "autoSnap"

    public static func register() {
        UserDefaults.standard.register(defaults: [
            enabled: true,
            mode: CaptureMode.atTime.rawValue,
            minutes: 9 * 60,
            autoSnap: true,
        ])
    }
}

@MainActor
public final class AppModel: ObservableObject {
    public let store: Store
    @Published public private(set) var records: [DayRecord] = []
    @Published public var lastError: String?

    public init(store: Store = Store()) {
        self.store = store
        reload()
    }

    public func reload() { records = store.load() }

    public var todayKey: String { DayKey.string(for: Date()) }
    public var today: DayRecord? { records.last { $0.day == todayKey } }
    public var latest: DayRecord? { records.last }

    /// Analyzes a fresh photo on this Mac, saves it, and scores it against your history.
    public func process(_ image: CGImage, at date: Date = Date()) async throws -> DayRecord {
        let day = DayKey.string(for: date)
        let store = self.store
        do {
            let record = try await Task.detached(priority: .userInitiated) { () throws -> DayRecord in
                let analysis = try FaceAnalyzer.analyze(image)
                try ImageFiles.writeJPEG(image, to: store.photoURL(forDay: day))
                return try store.addDay(day, capturedAt: date, measurement: analysis.measurement)
            }.value
            lastError = nil
            reload()
            return record
        } catch {
            lastError = error.localizedDescription
            throw error
        }
    }

    public func image(for record: DayRecord) -> NSImage? { NSImage(contentsOf: store.photoURL(for: record)) }

    public func delete(_ record: DayRecord) {
        try? store.delete(day: record.day)
        reload()
    }

    public func revealPhotos() { NSWorkspace.shared.open(store.photosDir) }
}
