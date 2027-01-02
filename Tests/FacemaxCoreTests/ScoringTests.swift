import XCTest
@testable import FacemaxCore

final class ScoringTests: XCTestCase {
    func testSteadyHistoryScoresNearUsual() {
        let records = Simulation.history(days: 40)
        let reports = records.suffix(20).compactMap(\.report)
        for category in ScoreCategory.allCases {
            let avg = reports.compactMap { $0.score(category) }.map(Double.init).reduce(0, +) / Double(reports.count)
            XCTAssert((78...96).contains(avg), "\(category) averaged \(avg)")
        }
        XCTAssertTrue(reports.allSatisfy { $0.slipping.isEmpty || $0.slipping.count <= 1 })
    }

    func testFirstDaysAreLearning() {
        let records = Simulation.history(days: 3)
        XCTAssertTrue(records.allSatisfy { $0.report?.isLearning == true })
        XCTAssertEqual(records.last?.report?.baselineDays, 2)
    }

    func testOvergrownBeardLowersGroomingAndGetsTip() {
        var records = Simulation.history(days: 30)
        var today = records.last!.measurement
        records.removeLast()
        today[.beardDensity] = 0.20 + 0.12 // well past usual
        let report = Scorer.report(day: "2027-02-01", today: today, previous: records)
        XCTAssertLessThan(report.score(.grooming)!, 80)
        XCTAssertEqual(report.tip.metric, .beardDensity)
        XCTAssertTrue(report.tip.text.lowercased().contains("trim") || report.tip.text.lowercased().contains("shave"))
    }

    func testSlowSlipIsNoticedDespiteBaseline() {
        // Beard and hair grow out over the last 12 days of 50.
        let records = Simulation.history(days: 50, driftStart: 38, drift: [.beardDensity: 0.14, .hairHeight: 0.10])
        let last = records.last!.report!
        XCTAssertTrue(last.slipping.contains { $0.category == .grooming }, "\(last.slipping)")
        XCTAssertFalse(last.slipping.contains { $0.category == .posture })
        let early = records[30].report!.score(.grooming)!
        XCTAssertLessThan(last.score(.grooming)!, early)
    }

    func testPostureUsesAbsoluteTilt() {
        let records = Simulation.history(days: 20)
        var today = records.last!.measurement
        today[.shoulderTilt] = 12
        let report = Scorer.report(day: "2027-02-01", today: today, previous: Array(records.dropLast()))
        XCTAssertLessThan(report.score(.posture)!, 80)
        XCTAssertEqual(report.tip.category, .posture)
    }

    func testLowLightSoftensSkin() {
        let records = Simulation.history(days: 30)
        var bright = records.last!.measurement
        bright[.redness] = 12 + 4
        var dim = bright
        dim.brightness = 0.15
        let prev = Array(records.dropLast())
        let b = Scorer.report(day: "d", today: bright, previous: prev)
        let d = Scorer.report(day: "d", today: dim, previous: prev)
        XCTAssertTrue(d.lowLight)
        XCTAssertGreaterThan(d.score(.skin)!, b.score(.skin)!)
    }

    func testBetterThanUsualNeverExceeds100() {
        XCTAssertEqual(Scorer.metricScore(-10), 100)
        XCTAssertEqual(Scorer.metricScore(10), 40)
        XCTAssertEqual(Scorer.metricScore(0), 88)
    }

    func testMissingShouldersLeavesPostureUnscoredButKeepsHeadRoll() {
        let records = Simulation.history(days: 10)
        var today = records.last!.measurement
        today[.shoulderTilt] = nil
        today[.neckRatio] = nil
        today[.faceToShoulder] = nil
        let report = Scorer.report(day: "d", today: today, previous: Array(records.dropLast()))
        XCTAssertNotNil(report.score(.posture)) // head roll alone
        today[.headRoll] = nil
        let none = Scorer.report(day: "d", today: today, previous: Array(records.dropLast()))
        XCTAssertNil(none.score(.posture))
    }

    func testStoreRoundTripAndRetakeReplacesDay() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = Store(root: dir)
        let sim = Simulation.history(days: 3)
        for r in sim {
            try Data("x".utf8).write(to: store.photoURL(named: r.photoFile))
            try store.addDay(r.day, capturedAt: r.capturedAt, measurement: r.measurement, photoFile: r.photoFile)
        }
        // Retake day 3 with a new file: the old photo goes only after the new record is saved.
        try Data("y".utf8).write(to: store.photoURL(named: "retake.jpg"))
        try store.addDay(sim[2].day, capturedAt: Date(), measurement: sim[0].measurement, photoFile: "retake.jpg")
        let loaded = try store.load()
        XCTAssertEqual(loaded.map(\.day), sim.map(\.day))
        XCTAssertEqual(loaded[2].measurement, sim[0].measurement)
        XCTAssertEqual(loaded[2].photoFile, "retake.jpg")
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.photoURL(named: sim[2].photoFile).path))
        try store.delete(day: sim[1].day)
        XCTAssertEqual(try store.load().count, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.photoURL(named: sim[1].photoFile).path))
    }

    func testUnreadableHistoryIsNeverOverwritten() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = Store(root: dir)
        let garbage = Data("{not json".utf8)
        try garbage.write(to: dir.appendingPathComponent("records.json"))
        XCTAssertThrowsError(try store.load())
        let m = Simulation.history(days: 1)[0].measurement
        XCTAssertThrowsError(try store.addDay("2027-01-01", capturedAt: Date(), measurement: m, photoFile: "a.jpg"))
        XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent("records.json")), garbage)
    }

    func testOverlappingAddsKeepEveryDay() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = Store(root: dir)
        let sim = Simulation.history(days: 20)
        DispatchQueue.concurrentPerform(iterations: sim.count) { i in
            _ = try? store.addDay(sim[i].day, capturedAt: sim[i].capturedAt, measurement: sim[i].measurement, photoFile: sim[i].photoFile)
        }
        XCTAssertEqual(try store.load().count, 20)
    }

    func testPhotoFilesAreUniqueEvenInTheSameMillisecond() {
        let now = Date()
        let names = Set((0..<200).map { _ in Store.newPhotoFile(day: "2027-01-01", at: now) })
        XCTAssertEqual(names.count, 200)
    }

    func testSameDayCapturesInTheSameMillisecondKeepPhotoAndRecordInStep() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = Store(root: dir)
        let sim = Simulation.history(days: 2)
        let now = Date()
        let first = Store.newPhotoFile(day: "2027-01-01", at: now)
        let second = Store.newPhotoFile(day: "2027-01-01", at: now)
        XCTAssertNotEqual(first, second)
        try Data("one".utf8).write(to: store.photoURL(named: first))
        try store.addDay("2027-01-01", capturedAt: now, measurement: sim[0].measurement, photoFile: first)
        try Data("two".utf8).write(to: store.photoURL(named: second))
        let record = try store.addDay("2027-01-01", capturedAt: now, measurement: sim[1].measurement, photoFile: second)
        let saved = try XCTUnwrap(try store.load().first { $0.day == "2027-01-01" })
        XCTAssertEqual(saved.photoFile, second)
        XCTAssertEqual(saved.measurement, record.measurement)
        XCTAssertEqual(try Data(contentsOf: store.photoURL(for: saved)), Data("two".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.photoURL(named: first).path))
    }

    func testOverlappingSameDayCapturesKeepPhotoAndRecordInStep() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = Store(root: dir)
        let sim = Simulation.history(days: 12)
        let now = Date()
        DispatchQueue.concurrentPerform(iterations: sim.count) { i in
            let file = Store.newPhotoFile(day: "2027-01-01", at: now)
            try? Data("\(i)".utf8).write(to: store.photoURL(named: file))
            _ = try? store.addDay("2027-01-01", capturedAt: now, measurement: sim[i].measurement, photoFile: file)
        }
        let records = try store.load()
        XCTAssertEqual(records.count, 1)
        let saved = try XCTUnwrap(records.first)
        let which = try XCTUnwrap(Int(String(decoding: try Data(contentsOf: store.photoURL(for: saved)), as: UTF8.self)))
        XCTAssertEqual(saved.measurement, sim[which].measurement)
        let left = try FileManager.default.contentsOfDirectory(atPath: store.photosDir.path)
        XCTAssertEqual(left, [saved.photoFile])
    }

    func testFailedRetakeKeepsTheEarlierPhotoAndRecord() throws {
        try XCTSkipIf(getuid() == 0, "root can write to any folder")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = Store(root: dir)
        let sim = Simulation.history(days: 2)
        let first = try store.addCapture("2027-01-01", capturedAt: Date(), measurement: sim[0].measurement) { url in
            try Data("one".utf8).write(to: url)
        }
        // The history stays readable but can't be rewritten, so the second save fails.
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path) }
        var newPhoto: URL?
        XCTAssertThrowsError(try store.addCapture("2027-01-01", capturedAt: Date(), measurement: sim[1].measurement) { url in
            newPhoto = url
            try Data("two".utf8).write(to: url)
        })
        let saved = try XCTUnwrap(try store.load().first { $0.day == "2027-01-01" })
        XCTAssertEqual(saved.photoFile, first.photoFile)
        XCTAssertEqual(saved.measurement, sim[0].measurement)
        XCTAssertEqual(try Data(contentsOf: store.photoURL(for: saved)), Data("one".utf8))
        let leftover = try XCTUnwrap(newPhoto)
        XCTAssertFalse(FileManager.default.fileExists(atPath: leftover.path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.photosDir.path), [first.photoFile])
    }

    func testHistoryInAFolderThatCantBeReadThrows() throws {
        try XCTSkipIf(getuid() == 0, "root can read any folder")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = Store(root: dir)
        let m = Simulation.history(days: 1)[0].measurement
        try store.addDay("2027-01-01", capturedAt: Date(), measurement: m, photoFile: "a.jpg")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: dir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path) }
        XCTAssertThrowsError(try store.load())
        XCTAssertThrowsError(try store.addDay("2027-01-02", capturedAt: Date(), measurement: m, photoFile: "b.jpg"))
    }

    func testNoHistoryYetLoadsEmpty() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        XCTAssertEqual(try Store(root: dir).load().count, 0)
    }

    func testWeekOverWeekUsesCalendarWeeks() {
        let records = Simulation.history(days: 14)
        // A gap: next photo three weeks later. Last week has no photos, so there's nothing to compare.
        var later = Simulation.history(days: 1, start: DayKey.date(from: "2027-02-04")!)
        later[0].report = records.last!.report
        XCTAssertNil(Trends.weekOverWeek(records + later, category: .skin))
        XCTAssertNotNil(Trends.weekOverWeek(records, category: .skin))
    }

    func testCategoryWindowsUseCalendarDays() {
        let records = Simulation.history(days: 40)
        let today = "2027-03-01" // weeks after the last photo
        let windows = Trends.categoryWindows(day: today, previous: records)
        XCTAssertTrue(windows.recent.isEmpty)
        let lastDay = records.last!.day
        let next = DayKey.string(for: DayKey.calendar.date(byAdding: .day, value: 1, to: DayKey.date(from: lastDay)!)!)
        let w2 = Trends.categoryWindows(day: next, previous: records)
        XCTAssertEqual(w2.recent.count, 6)
        XCTAssertEqual(w2.older.count, 28)
    }

    func testDayKeysAreGregorian() {
        var chinese = Calendar(identifier: .chinese)
        chinese.timeZone = .current
        let date = DayKey.date(from: "2027-07-15")!
        XCTAssertEqual(DayKey.string(for: date), "2027-07-15")
        XCTAssertNotEqual(DayKey.string(for: date, calendar: chinese), "2027-07-15")
    }

    func testTrendsRolling() {
        let records = Simulation.history(days: 20)
        let rolling = Trends.rolling(records)
        XCTAssertEqual(rolling.filter { $0.category == .skin }.count, 20)
        XCTAssertNil(Trends.weekOverWeek(Array(records.prefix(5)), category: .skin))
        XCTAssertNotNil(Trends.weekOverWeek(records, category: .skin))
    }

    func testTipsNeverMentionLooksJudgments() {
        let banned = ["ugly", "attractive", "jaw shape", "face shape", "weight", "fat", "bone"]
        var all: [String] = TipLibrary.tips.values.flatMap { $0 }
        all += Array(TipLibrary.slipTips.values)
        all += ScoreCategory.allCases.map(TipLibrary.categorySlipText)
        let habits: [String] = ReportDetail.habits.values.flatMap { list in list.map { $0.text } }
        all += habits
        let metricText: [String] = Metric.allCases.flatMap { m -> [String] in [m.title, m.explanation, m.caveat ?? ""] }
        all += metricText
        for text in all {
            for word in banned { XCTAssertFalse(text.lowercased().contains(word), "\(word) in: \(text)") }
        }
        XCTAssertEqual(Set(TipLibrary.tips.keys), Set(Metric.allCases))
    }

    func testDetailedReportCoversEveryReadingAndPlansForWhatSlipped() throws {
        let sim = Simulation.history(days: 40, driftStart: 30, drift: [.beardDensity: 0.14])
        let last = try XCTUnwrap(sim.last)
        let areas = ReportDetail.areas(for: last, history: sim)
        XCTAssertEqual(areas.map(\.category), ScoreCategory.allCases)
        XCTAssertEqual(Set(areas.flatMap { $0.readings.map(\.metric) }), Set(Metric.allCases))
        let grooming = try XCTUnwrap(areas.first { $0.category == .grooming })
        let beard = try XCTUnwrap(grooming.readings.first { $0.metric == .beardDensity })
        XCTAssertTrue(beard.status.needsAttention)
        XCTAssertNotNil(beard.action)
        XCTAssertEqual(grooming.plan.first, beard.action)
        XCTAssertTrue(grooming.summary.lowercased().contains("beard length"))
        XCTAssertEqual(beard.trend.count, 14)
        for area in areas {
            XCTAssertFalse(area.plan.isEmpty)
            XCTAssertLessThanOrEqual(area.plan.count, 3)
            XCTAssertEqual(Set(area.plan).count, area.plan.count)
            XCTAssertFalse(area.isPartial)
        }
        // The beard's week-long note doesn't repeat today's beard step.
        XCTAssertFalse(grooming.plan.contains(TipLibrary.slipText(for: .beardDensity)))
        XCTAssertFalse(grooming.plan.contains { $0.hasPrefix("Trim the beard on the same day") })
    }

    func testDetailedReportSaysWhatWasntMeasured() throws {
        var sim = Simulation.history(days: 10)
        var last = sim.removeLast()
        for m in [Metric.shoulderTilt, .neckRatio, .faceToShoulder] { last.measurement[m] = nil }
        last.report = Scorer.report(day: last.day, today: last.measurement, previous: sim)
        let posture = try XCTUnwrap(ReportDetail.areas(for: last, history: sim + [last]).first { $0.category == .posture })
        let tilt = try XCTUnwrap(posture.readings.first { $0.metric == .shoulderTilt })
        XCTAssertEqual(tilt.status, .notMeasured)
        XCTAssertEqual(tilt.note, "Shoulders weren't fully in frame.")
        XCTAssertEqual(posture.measuredCount, 1)
        XCTAssertTrue(posture.isPartial)
        XCTAssertTrue(posture.summary.contains("partial"))
    }

    func testReportTrendCoversTwoCalendarWeeks() throws {
        // Weekly photos: only the last two weeks' worth feed the trend line.
        let weekly = Simulation.history(days: 100).enumerated().filter { $0.offset % 7 == 0 }.map(\.element)
        let last = try XCTUnwrap(weekly.last)
        let areas = ReportDetail.areas(for: last, history: weekly)
        for area in areas { for r in area.readings { XCTAssertLessThanOrEqual(r.trend.count, 2) } }
    }

    func testMeasuredReadingWithoutEnoughHistoryIsLearningNotMissing() throws {
        var sim = Simulation.history(days: 20)
        // Shoulders were never found before today; today they are.
        for i in sim.indices {
            sim[i].measurement[.neckRatio] = nil
            sim[i].measurement[.faceToShoulder] = nil
        }
        var last = try XCTUnwrap(sim.popLast())
        last.measurement[.neckRatio] = 0.55
        last.measurement[.faceToShoulder] = 0.42
        last.report = Scorer.report(day: last.day, today: last.measurement, previous: sim)
        let posture = try XCTUnwrap(ReportDetail.areas(for: last, history: sim + [last]).first { $0.category == .posture })
        let neck = try XCTUnwrap(posture.readings.first { $0.metric == .neckRatio })
        XCTAssertNil(neck.deviation)
        XCTAssertEqual(neck.status, .learning)
        XCTAssertFalse(neck.note?.contains("frame") ?? false)
    }

    func testReadingsLeftOutOfAFullPlanKeepTheirAction() throws {
        let drift: [Metric: Double] = [.redness: 8, .texture: 1.5, .spotFraction: 0.03, .underEyeShadow: 0.15]
        let sim = Simulation.history(days: 40, driftStart: 30, drift: drift)
        let last = try XCTUnwrap(sim.last)
        let skin = try XCTUnwrap(ReportDetail.areas(for: last, history: sim).first { $0.category == .skin })
        XCTAssertLessThanOrEqual(skin.plan.count, 3)
        for r in skin.readings {
            if let action = r.action { XCTAssertEqual(r.inPlan, skin.plan.contains(action), "\(r.metric)") }
            else { XCTAssertFalse(r.inPlan) }
        }
        XCTAssertTrue(skin.readings.contains { $0.action != nil && !$0.inPlan }, "a fourth action stays on its reading")
    }

    func testOldRecordsWithoutMarksStillDecode() throws {
        let json = #"{"quality":0.6,"brightness":0.5,"values":{"redness":12}}"#
        let reading = try JSONDecoder().decode(FaceReading.self, from: Data(json.utf8))
        XCTAssertNil(reading.marks)
        XCTAssertEqual(reading[.redness], 12)
    }

    func testFaceShapeBucketsAreDescriptive() {
        XCTAssertEqual(FaceShapeKind.classify(lengthToWidth: 1.7, jawToCheek: 0.9), .oblong)
        XCTAssertEqual(FaceShapeKind.classify(lengthToWidth: 1.2, jawToCheek: 0.95), .square)
        XCTAssertEqual(FaceShapeKind.classify(lengthToWidth: 1.2, jawToCheek: 0.84), .round)
        XCTAssertEqual(FaceShapeKind.classify(lengthToWidth: 1.4, jawToCheek: 0.7), .tapered)
        XCTAssertEqual(FaceShapeKind.classify(lengthToWidth: 1.4, jawToCheek: 0.85), .oval)
    }

    func testFaceShapeWaitsForEnoughClearLevelPhotos() {
        var history = Simulation.history(days: 8)
        for i in history.indices {
            history[i].measurement.proportions = [FaceProportion.lengthToWidth.rawValue: 1.4 + Double(i) * 0.001,
                                                  FaceProportion.jawToCheek.rawValue: 0.85]
            history[i].measurement[.headRoll] = 1
        }
        // A tilted photo and a dim one don't count.
        history[0].measurement[.headRoll] = 8
        history[1].measurement.brightness = 0.1
        let early = FaceShapeReference.from(history: Array(history.prefix(5)))
        XCTAssertTrue(early.isLearning)
        XCTAssertNil(early.kind)
        let ref = FaceShapeReference.from(history: history)
        XCTAssertEqual(ref.usablePhotos, 6)
        XCTAssertEqual(ref.kind, .oval)
        // Six photos: the middle two are averaged.
        XCTAssertEqual(ref.averages[.lengthToWidth] ?? 0, 1.4045, accuracy: 1e-9)
    }

    func testFaceShapeSummaryAgreesWithTheLengthSentence() {
        let lengths = stride(from: 1.0, through: 1.9, by: 0.01)
        let jaws = stride(from: 0.6, through: 1.1, by: 0.01)
        for l in lengths {
            let sentence = FaceProportion.lengthToWidth.describe(l)
            for j in jaws {
                let summary = FaceShapeKind.classify(lengthToWidth: l, jawToCheek: j).summary
                if summary.hasPrefix("A shorter face") { XCTAssertTrue(sentence.contains("shorter face"), "\(l) \(j)") }
                if summary.hasPrefix("A medium-length") { XCTAssertTrue(sentence.contains("medium length"), "\(l) \(j)") }
                if summary.hasPrefix("A longer face") { XCTAssertTrue(sentence.contains("longer face"), "\(l) \(j)") }
                if summary.hasPrefix("A shorter or medium") { XCTAssertFalse(sentence.contains("longer face"), "\(l) \(j)") }
            }
        }
    }

    func testFaceShapeWordingHasNoScoresOrIdeals() {
        let banned = ["ugly", "attractive", "flaw", "ideal", "perfect", "better looking", "unattractive", "fix your"]
        let text = FaceShapeKind.allCases.flatMap { [$0.summary] + $0.haircuts + $0.beard + $0.glasses }
            + FaceShapeReference.cautions + FaceProportion.allCases.map { $0.describe(1.0) }
        for t in text { for w in banned { XCTAssertFalse(t.lowercased().contains(w), "\(w) in: \(t)") } }
    }
}
