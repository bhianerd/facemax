import XCTest
@testable import FacemaxCore

final class ScheduleTests: XCTestCase {
    var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Chicago")!
        return c
    }()

    func at(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: hour, minute: minute))!
    }

    func testAtTimeWaitsForTheTime() {
        XCTAssertFalse(SchedulePolicy.isDue(mode: .atTime, minutesAfterMidnight: 9 * 60, trigger: .timer,
                                            now: at(8, 59), hasPhotoToday: false, lastPrompt: nil, calendar: calendar))
        XCTAssertTrue(SchedulePolicy.isDue(mode: .atTime, minutesAfterMidnight: 9 * 60, trigger: .timer,
                                           now: at(9, 0), hasPhotoToday: false, lastPrompt: nil, calendar: calendar))
        // Mac was asleep at 9; first open at 11 still asks.
        XCTAssertTrue(SchedulePolicy.isDue(mode: .atTime, minutesAfterMidnight: 9 * 60, trigger: .opened,
                                           now: at(11), hasPhotoToday: false, lastPrompt: nil, calendar: calendar))
    }

    func testFirstOpenOnlyOnOpenAfterFive() {
        XCTAssertFalse(SchedulePolicy.isDue(mode: .firstOpen, minutesAfterMidnight: 0, trigger: .opened,
                                            now: at(2), hasPhotoToday: false, lastPrompt: nil, calendar: calendar))
        XCTAssertTrue(SchedulePolicy.isDue(mode: .firstOpen, minutesAfterMidnight: 0, trigger: .opened,
                                           now: at(7), hasPhotoToday: false, lastPrompt: nil, calendar: calendar))
        XCTAssertFalse(SchedulePolicy.isDue(mode: .firstOpen, minutesAfterMidnight: 0, trigger: .timer,
                                            now: at(7), hasPhotoToday: false, lastPrompt: nil, calendar: calendar))
    }

    func testNoRepeatPromptsAndNoneAfterPhoto() {
        XCTAssertFalse(SchedulePolicy.isDue(mode: .atTime, minutesAfterMidnight: 0, trigger: .opened,
                                            now: at(10), hasPhotoToday: true, lastPrompt: nil, calendar: calendar))
        XCTAssertFalse(SchedulePolicy.isDue(mode: .atTime, minutesAfterMidnight: 0, trigger: .opened,
                                            now: at(10), hasPhotoToday: false, lastPrompt: at(9, 30), calendar: calendar))
        XCTAssertTrue(SchedulePolicy.isDue(mode: .atTime, minutesAfterMidnight: 0, trigger: .opened,
                                           now: at(10, 31), hasPhotoToday: false, lastPrompt: at(9, 30), calendar: calendar))
    }

    func testDayKeyRoundTrip() {
        let key = DayKey.string(for: at(23, 59), calendar: calendar)
        XCTAssertEqual(key, "2027-01-04")
        XCTAssertEqual(DayKey.date(from: key, calendar: calendar), calendar.startOfDay(for: at(12)))
    }
}
