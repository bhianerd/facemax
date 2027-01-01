import Foundation

/// Everything stays on this Mac: ~/Library/Application Support/Facemax/
///   photos/<day>-<time>.jpg
///   records.json
/// Nothing is uploaded anywhere.
public final class Store: @unchecked Sendable {
    public let root: URL
    public var photosDir: URL { root.appendingPathComponent("photos", isDirectory: true) }
    var recordsURL: URL { root.appendingPathComponent("records.json") }
    /// Held across every read-modify-write so overlapping captures can't drop each other's records.
    private let lock = NSLock()

    public static var defaultRoot: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Facemax", isDirectory: true)
    }

    public init(root: URL = Store.defaultRoot) {
        self.root = root
        try? FileManager.default.createDirectory(at: photosDir, withIntermediateDirectories: true)
    }

    public func photoURL(for record: DayRecord) -> URL { photosDir.appendingPathComponent(record.photoFile) }
    public func photoURL(named file: String) -> URL { photosDir.appendingPathComponent(file) }

    /// A fresh file name for every capture, so a retake never overwrites the photo its record still
    /// points to, even when two captures land in the same millisecond.
    public static func newPhotoFile(day: String, at date: Date = Date()) -> String {
        "\(day)-\(Int(date.timeIntervalSince1970 * 1000))-\(UUID().uuidString.lowercased()).jpg"
    }

    /// All records, oldest first. Empty only when there's no history yet; a history that can't be
    /// read throws, so nothing ever saves over it.
    public func load() throws -> [DayRecord] {
        lock.lock(); defer { lock.unlock() }
        return try unlockedLoad()
    }

    /// Scores `measurement` against earlier days and saves it as `day`'s record, replacing a retake
    /// from the same day. The replaced record's photo is removed only after the save succeeds.
    @discardableResult
    public func addDay(_ day: String, capturedAt: Date, measurement: FaceReading, photoFile: String) throws -> DayRecord {
        lock.lock(); defer { lock.unlock() }
        let existing = try unlockedLoad()
        let replaced = existing.first { $0.day == day }
        var records = existing.filter { $0.day != day }
        let previous = records.filter { $0.day < day }
        let report = Scorer.report(day: day, today: measurement, previous: previous)
        let record = DayRecord(day: day, capturedAt: capturedAt, photoFile: photoFile,
                               measurement: measurement, report: report)
        records.append(record)
        try unlockedSave(records)
        if let old = replaced, old.photoFile != photoFile {
            try? FileManager.default.removeItem(at: photoURL(for: old))
        }
        return record
    }

    /// Saves a new capture: writes its photo under a fresh name, then its record. If the record
    /// can't be saved, only the new photo is removed, so the day's earlier photo and record stay.
    @discardableResult
    public func addCapture(_ day: String, capturedAt: Date, measurement: FaceReading,
                           writePhoto: (URL) throws -> Void) throws -> DayRecord {
        let file = Store.newPhotoFile(day: day, at: capturedAt)
        let url = photoURL(named: file)
        try writePhoto(url)
        do {
            return try addDay(day, capturedAt: capturedAt, measurement: measurement, photoFile: file)
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    /// Removes the photo first, then the record, so a photo that can't be deleted keeps its record
    /// and the delete can be tried again.
    public func delete(day: String) throws {
        lock.lock(); defer { lock.unlock() }
        var records = try unlockedLoad()
        guard let record = records.first(where: { $0.day == day }) else { return }
        do {
            try FileManager.default.removeItem(at: photoURL(for: record))
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            // Already gone.
        }
        records.removeAll { $0.day == day }
        try unlockedSave(records)
    }

    public func hasRecord(for day: String) throws -> Bool { try load().contains { $0.day == day } }

    // MARK: - Unlocked helpers (callers hold `lock`)

    private func unlockedLoad() throws -> [DayRecord] {
        // Read directly: only "no such file" means there's no history yet. Any other failure
        // (including a folder we can't look into) throws, so nothing saves over the real file.
        let data: Data
        do {
            data = try Data(contentsOf: recordsURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([DayRecord].self, from: data).sorted { $0.day < $1.day }
    }

    private func unlockedSave(_ records: [DayRecord]) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(records.sorted { $0.day < $1.day })
        try data.write(to: recordsURL, options: .atomic)
    }
}
