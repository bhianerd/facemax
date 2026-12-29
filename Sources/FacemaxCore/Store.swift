import Foundation

/// Everything stays on this Mac: ~/Library/Application Support/Facemax/
///   photos/yyyy-MM-dd.jpg
///   records.json
/// Nothing is uploaded anywhere.
public final class Store: @unchecked Sendable {
    public let root: URL
    public var photosDir: URL { root.appendingPathComponent("photos", isDirectory: true) }
    var recordsURL: URL { root.appendingPathComponent("records.json") }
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
    public func photoURL(forDay day: String) -> URL { photosDir.appendingPathComponent("\(day).jpg") }

    /// All records, oldest first.
    public func load() -> [DayRecord] {
        lock.lock(); defer { lock.unlock() }
        guard let data = try? Data(contentsOf: recordsURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let records = (try? decoder.decode([DayRecord].self, from: data)) ?? []
        return records.sorted { $0.day < $1.day }
    }

    public func save(_ records: [DayRecord]) throws {
        lock.lock(); defer { lock.unlock() }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(records.sorted { $0.day < $1.day })
        try data.write(to: recordsURL, options: .atomic)
    }

    /// Scores `measurement` against earlier days and saves it as `day`'s record,
    /// replacing a retake from the same day. Returns the new record.
    @discardableResult
    public func addDay(_ day: String, capturedAt: Date, measurement: Measurement) throws -> DayRecord {
        var records = load().filter { $0.day != day }
        let previous = records.filter { $0.day < day }
        let report = Scorer.report(day: day, today: measurement, previous: previous)
        let record = DayRecord(day: day, capturedAt: capturedAt, photoFile: "\(day).jpg",
                               measurement: measurement, report: report)
        records.append(record)
        try save(records)
        return record
    }

    public func delete(day: String) throws {
        var records = load()
        records.removeAll { $0.day == day }
        try save(records)
        try? FileManager.default.removeItem(at: photoURL(forDay: day))
    }

    public func hasRecord(for day: String) -> Bool { load().contains { $0.day == day } }
}
