import XCTest
@testable import LedgerCore

/// 定期账单周期引擎（Stage 17）：月末钳制、闰年、周/年窗口、幂等 key。
final class RecurringEngineTests: XCTestCase {

    private var cal: Calendar!

    override func setUp() {
        super.setUp()
        cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0, minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func dayStrings(_ dates: [Date]) -> [String] {
        dates.map { RecurringEngine.dayKey($0, calendar: cal) }
    }

    // MARK: 每月：月末钳制（原始 day 不丢失）

    func testMonthlyDay31ClampsToMonthEndWithoutLosingAnchor() {
        let rule = RecurringRule.monthly(31)
        let keys = dayStrings(RecurringEngine.occurrences(
            rule: rule, from: date(2026, 1, 1), to: date(2026, 4, 30), calendar: cal))
        // 2月钳到28日（2026 平年），3/4月仍回到31/30日——锚点不漂移。
        XCTAssertEqual(keys, ["2026-01-31", "2026-02-28", "2026-03-31", "2026-04-30"])
    }

    func testMonthlyDay30InFebruary() {
        let keys = dayStrings(RecurringEngine.occurrences(
            rule: RecurringRule.monthly(30), from: date(2026, 2, 1), to: date(2026, 3, 31), calendar: cal))
        XCTAssertEqual(keys, ["2026-02-28", "2026-03-30"])
    }

    func testMonthlyDay31LeapYearFebruary() {
        let keys = dayStrings(RecurringEngine.occurrences(
            rule: RecurringRule.monthly(31), from: date(2028, 2, 1), to: date(2028, 2, 29), calendar: cal))
        XCTAssertEqual(keys, ["2028-02-29"])
    }

    func testMonthlyWindowBoundariesInclusive() {
        let rule = RecurringRule.monthly(10)
        XCTAssertEqual(dayStrings(RecurringEngine.occurrences(
            rule: rule, from: date(2026, 3, 10), to: date(2026, 3, 10), calendar: cal)), ["2026-03-10"])
        XCTAssertEqual(RecurringEngine.occurrences(
            rule: rule, from: date(2026, 3, 11), to: date(2026, 4, 9), calendar: cal).count, 0)
    }

    func testMonthlyAcrossYearBoundary() {
        let keys = dayStrings(RecurringEngine.occurrences(
            rule: RecurringRule.monthly(1), from: date(2026, 11, 15), to: date(2027, 2, 10), calendar: cal))
        XCTAssertEqual(keys, ["2026-12-01", "2027-01-01", "2027-02-01"])
    }

    func testNextOccurrenceMonthlyWithClamp() {
        let next = RecurringEngine.nextOccurrence(
            rule: RecurringRule.monthly(31), onOrAfter: date(2026, 2, 1), calendar: cal)
        XCTAssertEqual(dayStrings([next!]), ["2026-02-28"])
        // 当天即发生日 → 返回当天
        let today = RecurringEngine.nextOccurrence(
            rule: RecurringRule.monthly(10), onOrAfter: date(2026, 3, 10, hour: 18), calendar: cal)
        XCTAssertEqual(dayStrings([today!]), ["2026-03-10"])
    }

    // MARK: 每年：闰日与窗口

    func testYearlyFeb29FallsBackToFeb28InCommonYears() {
        let rule = RecurringRule.yearly(month: 2, day: 29)
        let keys = dayStrings(RecurringEngine.occurrences(
            rule: rule, from: date(2026, 1, 1), to: date(2029, 12, 31), calendar: cal))
        XCTAssertEqual(keys, ["2026-02-28", "2027-02-28", "2028-02-29", "2029-02-28"])
    }

    func testYearlyJuneFirst() {
        let keys = dayStrings(RecurringEngine.occurrences(
            rule: RecurringRule.yearly(month: 6, day: 1), from: date(2026, 7, 1), to: date(2027, 6, 30), calendar: cal))
        XCTAssertEqual(keys, ["2027-06-01"])
    }

    // MARK: 每周

    func testWeeklyOccurrences() {
        // 2026-10-22 是周四；窗口 [10/22, 11/4] 覆盖两个周四（10/22、10/29）。
        let rule = RecurringRule.weekly(5) // Calendar.weekday: 5 = 周四
        let keys = dayStrings(RecurringEngine.occurrences(
            rule: rule, from: date(2026, 10, 22), to: date(2026, 11, 4), calendar: cal))
        XCTAssertEqual(keys, ["2026-10-22", "2026-10-29"])
    }

    func testWeeklyNextOccurrenceFromMidWeek() {
        // 周三（10/21）看「每周一」（weekday 2）→ 下一个周一是 10/26。
        let next = RecurringEngine.nextOccurrence(
            rule: RecurringRule.weekly(2), onOrAfter: date(2026, 10, 21), calendar: cal)
        XCTAssertEqual(dayStrings([next!]), ["2026-10-26"])
    }

    // MARK: dayKey 与规则归一化

    func testDayKeyIsTimeOfDayIndependent() {
        XCTAssertEqual(RecurringEngine.dayKey(date(2026, 10, 22, hour: 9), calendar: cal),
                       RecurringEngine.dayKey(date(2026, 10, 22, hour: 23), calendar: cal))
        XCTAssertEqual(RecurringEngine.dayKey(date(2026, 1, 5), calendar: cal), "2026-01-05")
    }

    /// 时区稳定性（Arena 复审 P0）：跨 UTC 日期边界的同一时刻，账本固定日历（如 Asia/Shanghai）
    /// 的 dayKey 必须与设备时区无关——这正是调用方统一传固定日历的原因。
    func testDayKeyStableAcrossUTCBoundaryWithFixedCalendar() {
        // 北京时间 2026-10-22 00:30 = UTC 2026-10-21 16:30：两种时区下属于不同自然日。
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let instant = utc.date(from: DateComponents(year: 2026, month: 10, day: 21, hour: 16, minute: 30))!
        XCTAssertEqual(RecurringEngine.dayKey(instant, calendar: utc), "2026-10-21")
        XCTAssertEqual(RecurringEngine.dayKey(instant, calendar: cal), "2026-10-22",
                       "同一时刻在账本日历下有稳定的自然日 key")
        // 幂等 key 只由「账本日历 + 时刻」决定：同一时刻反复计算结果一致
        XCTAssertEqual(RecurringEngine.dayKey(instant, calendar: cal),
                       RecurringEngine.dayKey(instant, calendar: cal))
    }

    func testRuleNormalizationClampsInputs() {
        XCTAssertEqual(RecurringRule.monthly(31), RecurringRule.monthly(99))
        XCTAssertEqual(RecurringRule.weekly(9).weekday, 7)
        XCTAssertEqual(RecurringRule.weekly(0).weekday, 1)
        XCTAssertEqual(RecurringRule.yearly(month: 13, day: 0).month, 12)
        XCTAssertEqual(RecurringRule.yearly(month: 2, day: 40).dayOfMonth, 31)
    }

    func testEmptyOrInvertedWindow() {
        XCTAssertEqual(RecurringEngine.occurrences(
            rule: RecurringRule.monthly(1), from: date(2026, 5, 2), to: date(2026, 5, 1), calendar: cal), [])
    }

    // MARK: 长窗补记（用户 3 个月没打开 App）

    func testCatchUpAcrossThreeMonths() {
        let keys = dayStrings(RecurringEngine.occurrences(
            rule: RecurringRule.monthly(10), from: date(2026, 1, 1), to: date(2026, 4, 20), calendar: cal))
        XCTAssertEqual(keys, ["2026-01-10", "2026-02-10", "2026-03-10", "2026-04-10"])
    }
}
