import XCTest
@testable import LedgerCore

/// 农历日名：映射表边界字面量 + 公开常识锚点日期（春节/除夕）+ 闰月格式 + 时区归算。
/// 预期来源说明：春节/除夕的公历日期是公开历法常识（2024-02-10 春节且当年有大年三十、
/// 2025-01-29 春节且当年除夕只有廿九、2026-02-17 春节、2010-02-14 春节），
/// 不是由本实现推导——映射表本身用字面量直测，日期换算用锚点直测，两路互不印证。
final class LunarDayLabelTests: XCTestCase {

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

    private func name(_ year: Int, _ month: Int, _ day: Int) -> String? {
        LunarDayLabel.dayName(for: date(year, month, day), calendar: cal)
    }

    // MARK: 映射表（字面量直测，覆盖全部换算分支与边界）

    func testDayNumberMappingBoundaries() {
        XCTAssertEqual(LunarDayLabel.dayName(dayNumber: 1), "初一")
        XCTAssertEqual(LunarDayLabel.dayName(dayNumber: 7), "初七")
        XCTAssertEqual(LunarDayLabel.dayName(dayNumber: 10), "初十")
        XCTAssertEqual(LunarDayLabel.dayName(dayNumber: 11), "十一")
        XCTAssertEqual(LunarDayLabel.dayName(dayNumber: 19), "十九")
        XCTAssertEqual(LunarDayLabel.dayName(dayNumber: 20), "二十")
        XCTAssertEqual(LunarDayLabel.dayName(dayNumber: 21), "廿一")
        XCTAssertEqual(LunarDayLabel.dayName(dayNumber: 29), "廿九")
        XCTAssertEqual(LunarDayLabel.dayName(dayNumber: 30), "三十")
    }

    func testDayNumberOutOfRangeReturnsNil() {
        XCTAssertNil(LunarDayLabel.dayName(dayNumber: 0))
        XCTAssertNil(LunarDayLabel.dayName(dayNumber: -1))
        XCTAssertNil(LunarDayLabel.dayName(dayNumber: 31))
    }

    // MARK: 公开常识锚点（春节 = 正月初一）

    func testChineseNewYearAnchors() {
        XCTAssertEqual(name(2024, 2, 10), "初一", "2024 春节应为正月初一")
        XCTAssertEqual(name(2025, 1, 29), "初一", "2025 春节应为正月初一")
        XCTAssertEqual(name(2026, 2, 17), "初一", "2026 春节应为正月初一")
        XCTAssertEqual(name(2010, 2, 14), "初一", "2010 春节应为正月初一")
    }

    /// 除夕：2024 年有大年三十（2025 起连续五年没有），2025 年除夕是腊月廿九。
    func testNewYearEveAnchors() {
        XCTAssertEqual(name(2024, 2, 9), "三十", "2024-02-09 应为腊月三十除夕")
        XCTAssertEqual(name(2025, 1, 28), "廿九", "2025-01-28 应为腊月廿九除夕")
    }

    /// 年中普通日期抽查：2024-09-17 中秋节为八月十五（公开常识）。
    func testMidYearAnchor() {
        XCTAssertEqual(name(2024, 9, 17), "十五", "2024-09-17 应为八月十五（中秋节）")
    }

    // MARK: 闰月（2025 年有闰六月，公开常识）

    func testLeapMonthHasNoPrefixAndConsistentDayName() {
        // 用 Foundation 自身的 isLeapMonth 定位一个闰六月日期（被测属性是我们「不加分隔前缀」
        // 的格式决策，闰月定位交给 Foundation，不写死未经核实的映射）。
        var chinese = Calendar(identifier: .chinese)
        chinese.timeZone = tz
        var found: (date: Date, day: Int)?
        var cursor = date(2025, 6, 1)
        let end = date(2025, 9, 30)
        while cursor < end, found == nil {
            let comps = chinese.dateComponents([.month, .day, .isLeapMonth], from: cursor)
            if comps.isLeapMonth == true, comps.month == 6 {
                found = (cursor, comps.day ?? 0)
            }
            guard let next = chinese.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }
        let leap = try! XCTUnwrap(found, "2025 年 6-9 月间未找到闰六月（Foundation 历表异常？）")
        let label = LunarDayLabel.dayName(for: leap.date, calendar: cal)
        XCTAssertEqual(label, LunarDayLabel.dayName(dayNumber: leap.day))
        XCTAssertFalse(label?.contains("闰") ?? true, "闰月日名不应带「闰」前缀")
    }

    // MARK: 时区归算

    func testTimezoneAffectsLunarDay() {
        // 上海 2026-02-17 00:30 是正月初一；同一时刻在 UTC 是 2026-02-16，
        // 读出的日名必须与 UTC 2 月 16 日一致（即不是初一）。
        let shanghai = cal
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let instant = shanghai.date(from: DateComponents(year: 2026, month: 2, day: 17, hour: 0, minute: 30))!
        XCTAssertEqual(LunarDayLabel.dayName(for: instant, calendar: shanghai), "初一")
        let utcPreviousDay = utc.date(from: DateComponents(year: 2026, month: 2, day: 16, hour: 16, minute: 30))!
        XCTAssertEqual(LunarDayLabel.dayName(for: instant, calendar: utc),
                       LunarDayLabel.dayName(for: utcPreviousDay, calendar: utc))
        XCTAssertNotEqual(LunarDayLabel.dayName(for: instant, calendar: utc), "初一")
    }
}
