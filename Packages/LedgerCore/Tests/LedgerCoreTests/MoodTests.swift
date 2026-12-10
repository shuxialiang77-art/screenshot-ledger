import XCTest
@testable import LedgerCore

/// 心情打卡纯逻辑：dayKey 严格解析（不滚动非法日期）、年网格（闰年/大小月/firstWeekday）、
/// 容忍度规则（重复后者胜出 / 跨年丢弃 / 脏 key 丢弃）、枚举解析。
final class MoodTests: XCTestCase {

    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return c
    }

    // MARK: MoodType

    func testMoodTypeLabelsAndSymbols() {
        XCTAssertEqual(MoodType.allCases.count, 5)
        XCTAssertEqual(MoodType.happy.label, "开心")
        XCTAssertEqual(MoodType.happy.symbolName, "face.smiling")
        XCTAssertEqual(MoodType.calm.label, "平静")
        XCTAssertEqual(MoodType.calm.symbolName, "cloud")
        XCTAssertEqual(MoodType.tired.label, "疲惫")
        XCTAssertEqual(MoodType.tired.symbolName, "moon.zzz")
        XCTAssertEqual(MoodType.irritable.label, "烦躁")
        XCTAssertEqual(MoodType.irritable.symbolName, "flame")
        XCTAssertEqual(MoodType.sad.label, "难过")
        XCTAssertEqual(MoodType.sad.symbolName, "cloud.rain")
    }

    func testMoodTypeParseUnknownRaw() {
        XCTAssertNil(MoodType.parse("ecstatic"))
        XCTAssertEqual(MoodType.parse("happy"), .happy)
    }

    // MARK: dayKey 构造（不滚动）

    func testDayKeyMakeValidDates() {
        XCTAssertEqual(MoodDayKey.make(year: 2026, month: 2, day: 28, calendar: cal), "2026-02-28")
        XCTAssertEqual(MoodDayKey.make(year: 2026, month: 11, day: 10, calendar: cal), "2026-11-10")
    }

    func testDayKeyMakeRejectsInvalidDatesWithoutRolling() {
        // 2 月 30 日必须被拒绝，而不是滚成 3 月 2 日
        XCTAssertNil(MoodDayKey.make(year: 2026, month: 2, day: 30, calendar: cal))
        XCTAssertNil(MoodDayKey.make(year: 2026, month: 4, day: 31, calendar: cal))
        XCTAssertNil(MoodDayKey.make(year: 2026, month: 13, day: 1, calendar: cal))
        XCTAssertNil(MoodDayKey.make(year: 2026, month: 0, day: 1, calendar: cal))
    }

    func testDayKeyLeapYearFebruary() {
        // 全部用支持范围内（1970…9999）的年份，确保拒绝/接受出于闰年规则而非范围拦截
        XCTAssertEqual(MoodDayKey.make(year: 2024, month: 2, day: 29, calendar: cal), "2024-02-29")
        XCTAssertNil(MoodDayKey.make(year: 2023, month: 2, day: 29, calendar: cal))
        XCTAssertEqual(MoodDayKey.make(year: 2000, month: 2, day: 29, calendar: cal), "2000-02-29") // 整除400
        XCTAssertNil(MoodDayKey.make(year: 2100, month: 2, day: 29, calendar: cal)) // 整除100非400
    }

    func testDayKeyYearRange() {
        XCTAssertNil(MoodDayKey.make(year: 1969, month: 1, day: 1, calendar: cal))
        XCTAssertNotNil(MoodDayKey.make(year: 1970, month: 1, day: 1, calendar: cal))
        XCTAssertNil(MoodDayKey.make(year: 10000, month: 1, day: 1, calendar: cal))
    }

    // MARK: dayKey 解析（严格格式）

    func testDayKeyParseStrictFormat() {
        XCTAssertEqual(MoodDayKey.parse("2026-01-01")?.year, 2026)
        XCTAssertEqual(MoodDayKey.parse("2026-12-31")?.month, 12)
        XCTAssertNil(MoodDayKey.parse("2026-1-01"))       // 未补零
        XCTAssertNil(MoodDayKey.parse("20260101"))         // 无分隔
        XCTAssertNil(MoodDayKey.parse("2026/01/01"))       // 错分隔符
        XCTAssertNil(MoodDayKey.parse("202-01-01"))        // 9 位
        XCTAssertNil(MoodDayKey.parse("2026-01-011"))      // 11 位
        XCTAssertNil(MoodDayKey.parse("２０２６-01-01"))    // 全角数字
        XCTAssertNil(MoodDayKey.parse(""))                  // 空
    }

    func testDayKeyParseRejectsInvalidRealDates() {
        XCTAssertNil(MoodDayKey.parse("2026-02-30"))
        XCTAssertNil(MoodDayKey.parse("2023-02-29"))
        XCTAssertNil(MoodDayKey.parse("2026-00-10"))
        XCTAssertNotNil(MoodDayKey.parse("2024-02-29"))
    }

    func testDayKeyFromDateFollowsCalendarTimezone() {
        // UTC 2026-11-10 17:00 = 上海 2026-11-11 01:00：key 必须跟日历时区，不是 UTC
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let date = utc.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 17))!
        XCTAssertEqual(MoodDayKey.key(for: date, calendar: cal), "2026-11-11")
        XCTAssertEqual(MoodDayKey.key(for: date, calendar: utc), "2026-11-10")
    }

    // MARK: 年网格

    private func grid(_ year: Int, entries: [MoodEntry],
                      firstWeekday: Int = 2) -> [MoodMonthGrid]? {
        var c = cal
        c.firstWeekday = firstWeekday
        return MoodCalendarGrid.months(inYear: year, calendar: c, entries: entries)
    }

    func testGridBuildsTwelveMonthsInOrder() {
        let months = grid(2026, entries: [])
        XCTAssertEqual(months?.count, 12)
        XCTAssertEqual(months?.map(\.month), Array(1...12))
    }

    func testGridMonthLengthsAndLeapYear() {
        let months = grid(2024, entries: [])! // 闰年
        XCTAssertEqual(months[1].days.count, 29) // 2 月
        XCTAssertEqual(months[0].days.count, 31) // 1 月
        let flat = grid(2023, entries: [])!      // 平年
        XCTAssertEqual(flat[1].days.count, 28)
        XCTAssertEqual(flat[3].days.count, 30)   // 4 月
        XCTAssertEqual(flat[11].days.count, 31)  // 12 月
    }

    func testGridLeadingBlanksRespectFirstWeekday() {
        // 2026-11-01 是周日。firstWeekday=2（周一）时周日排最右，偏移 6；
        // firstWeekday=1（周日）时偏移 0。
        let monday = grid(2026, entries: [], firstWeekday: 2)!
        XCTAssertEqual(monday[10].leadingBlanks, 6)
        let sunday = grid(2026, entries: [], firstWeekday: 1)!
        XCTAssertEqual(sunday[10].leadingBlanks, 0)
        // 2026-02-01 是周日：周一首时偏移 6，周日首时偏移 0
        XCTAssertEqual(monday[1].leadingBlanks, 6)
        XCTAssertEqual(sunday[1].leadingBlanks, 0)
    }

    func testGridFillsMoodsAndLeavesBlanks() {
        let months = grid(2026, entries: [
            MoodEntry(dayKey: "2026-11-10", mood: .happy),
            MoodEntry(dayKey: "2026-11-11", mood: .sad),
        ])!
        let november = months[10]
        XCTAssertEqual(november.days[9].mood, .happy)
        XCTAssertEqual(november.days[9].dayKey, "2026-11-10")
        XCTAssertEqual(november.days[10].mood, .sad)
        XCTAssertNil(november.days[0].mood) // 未打卡 = nil
    }

    func testGridDuplicateDayKeyLastWins() {
        let months = grid(2026, entries: [
            MoodEntry(dayKey: "2026-05-01", mood: .happy),
            MoodEntry(dayKey: "2026-05-01", mood: .irritable),
            MoodEntry(dayKey: "2026-05-01", mood: .calm),
        ])!
        XCTAssertEqual(months[4].days[0].mood, .calm)
    }

    func testGridDropsForeignYearAndDirtyKeys() {
        let months = grid(2026, entries: [
            MoodEntry(dayKey: "2025-11-10", mood: .happy),   // 上一年 → 丢弃
            MoodEntry(dayKey: "2026-13-01", mood: .calm),    // 非法月 → 丢弃
            MoodEntry(dayKey: "2026-02-30", mood: .tired),   // 非法日 → 丢弃
            MoodEntry(dayKey: "not-a-key", mood: .sad),      // 脏数据 → 丢弃
        ])!
        XCTAssertFalse(months.flatMap(\.days).compactMap(\.mood).contains(.happy))
        XCTAssertTrue(months.flatMap(\.days).compactMap(\.mood).isEmpty)
    }

    func testGridFutureDatesRenderNormally() {
        let months = grid(2077, entries: [MoodEntry(dayKey: "2077-06-06", mood: .happy)])!
        XCTAssertEqual(months[5].days[5].mood, .happy)
    }

    func testGridEmptyDataAllNilMoods() {
        let months = grid(2026, entries: [])!
        XCTAssertTrue(months.flatMap(\.days).compactMap(\.mood).isEmpty)
        XCTAssertEqual(months.flatMap(\.days).count, 365)
    }

    func testGridUnsupportedYearReturnsNil() {
        XCTAssertNil(grid(10000, entries: []))
        XCTAssertNil(grid(1969, entries: []))
    }

    func testGridRejectsNonGregorianCalendar() {
        // dayKey "yyyy-MM-dd" 的公历语义只在 gregorian 下成立（Arena R1）：佛历等直接拒绝
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        XCTAssertNil(MoodCalendarGrid.months(inYear: 2026, calendar: buddhist, entries: []))
        // dayKey 构造不受传入日历标识影响（分量按公历取，只继承时区）
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let date = utc.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 20))!
        XCTAssertEqual(MoodDayKey.key(for: date, calendar: buddhist), "2026-11-11")
    }

    func testGridDayKeyRoundTripConsistency() {
        // 网格生成的 dayKey 必须能被严格解析回来（生成/解析互为镜像）
        let months = grid(2026, entries: [])!
        for cell in months.flatMap(\.days) {
            XCTAssertNotNil(MoodDayKey.parse(cell.dayKey), "网格 dayKey 应当全部可解析: \(cell.dayKey)")
        }
    }
}
