import XCTest
@testable import LedgerCore

/// 星期标签：映射表字面量直测 + 公开常识锚点日期（1970-01-01 周四等，与实现互不印证）
/// + 时区归算 + 跨月/跨年连续日。
final class WeekdayLabelTests: XCTestCase {

    private var tz: TimeZone { TimeZone(identifier: "Asia/Shanghai")! }
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tz
        return c
    }

    private func date(_ year: Int, _ month: Int, _ day: Int,
                      _ hour: Int = 12, _ minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: year, month: month, day: day,
                                      hour: hour, minute: minute))!
    }

    private func name(_ year: Int, _ month: Int, _ day: Int) -> String {
        WeekdayLabel.name(for: date(year, month, day), calendar: cal)
    }

    // MARK: 映射表（字面量直测：Calendar.weekday 1 = 周日）

    func testWeekdayNumberMapping() {
        XCTAssertEqual(WeekdayLabel.name(weekdayNumber: 1), "周日")
        XCTAssertEqual(WeekdayLabel.name(weekdayNumber: 2), "周一")
        XCTAssertEqual(WeekdayLabel.name(weekdayNumber: 3), "周二")
        XCTAssertEqual(WeekdayLabel.name(weekdayNumber: 4), "周三")
        XCTAssertEqual(WeekdayLabel.name(weekdayNumber: 5), "周四")
        XCTAssertEqual(WeekdayLabel.name(weekdayNumber: 6), "周五")
        XCTAssertEqual(WeekdayLabel.name(weekdayNumber: 7), "周六")
    }

    func testOutOfRangeReturnsEmpty() {
        XCTAssertEqual(WeekdayLabel.name(weekdayNumber: 0), "")
        XCTAssertEqual(WeekdayLabel.name(weekdayNumber: 8), "")
        XCTAssertEqual(WeekdayLabel.name(weekdayNumber: -1), "")
    }

    // MARK: 公开常识锚点（历法常识，非实现推导）

    /// 1970-01-01 是星期四（Unix 纪元，公开常识）。
    func testUnixEpochAnchor() {
        XCTAssertEqual(name(1970, 1, 1), "周四")
        XCTAssertEqual(name(1970, 1, 4), "周日")
    }

    /// 2000-01-01 是星期六（公开常识）。
    func testMillenniumAnchor() {
        XCTAssertEqual(name(2000, 1, 1), "周六")
    }

    /// 2026-11-12 是星期四（用户截图当天，今天高亮日在周四列）。
    func testCurrentMonthAnchor() {
        XCTAssertEqual(name(2026, 11, 12), "周四")
        XCTAssertEqual(name(2026, 11, 8), "周日")
    }

    // MARK: 跨月/跨年连续日

    func testConsecutiveDaysAcrossMonthAndYear() {
        XCTAssertEqual(name(2026, 11, 30), "周一")
        XCTAssertEqual(name(2026, 12, 1), "周二")
        XCTAssertEqual(name(1999, 12, 31), "周五")
        XCTAssertEqual(name(2000, 1, 1), "周六")
    }

    // MARK: 时区归算（星期跟随传入日历的时区，不隐式取本地时区）

    func testTimezoneAffectsWeekday() {
        // 上海 2026-02-17 00:30 是周二；同一时刻在 UTC 还是 2026-02-16（周一）。
        let shanghai = cal
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let instant = shanghai.date(from: DateComponents(year: 2026, month: 2, day: 17, hour: 0, minute: 30))!
        XCTAssertEqual(WeekdayLabel.name(for: instant, calendar: shanghai), "周二")
        let utcPreviousDay = utc.date(from: DateComponents(year: 2026, month: 2, day: 16, hour: 16, minute: 30))!
        XCTAssertEqual(WeekdayLabel.name(for: instant, calendar: utc),
                       WeekdayLabel.name(for: utcPreviousDay, calendar: utc))
        XCTAssertEqual(WeekdayLabel.name(for: instant, calendar: utc), "周一")
    }
}
