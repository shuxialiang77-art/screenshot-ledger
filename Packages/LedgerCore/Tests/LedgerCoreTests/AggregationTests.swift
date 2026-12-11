import XCTest
@testable import LedgerCore

final class AggregationTests: XCTestCase {

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return c
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        var comps = DateComponents()
        comps.year = 2026; comps.month = month; comps.day = day; comps.hour = hour
        return calendar.date(from: comps)!
    }

    private var entries: [LedgerEntry] {
        [
            LedgerEntry(type: .expense, amountCents: 1900, categoryName: "餐饮", transactionDate: date(9, 1, 9)),
            LedgerEntry(type: .expense, amountCents: 2850, categoryName: "交通", transactionDate: date(9, 2, 10)),
            LedgerEntry(type: .expense, amountCents: 6800, categoryName: "订阅", transactionDate: date(9, 3)),
            LedgerEntry(type: .expense, amountCents: 900, categoryName: "餐饮", transactionDate: date(9, 3, 18)),
            LedgerEntry(type: .income, amountCents: 1_200_000, categoryName: "工资", transactionDate: date(9, 15)),
            LedgerEntry(type: .expense, amountCents: 500, categoryName: "餐饮", transactionDate: date(10, 1)), // 跨月
        ]
    }

    func testMonthSummaryTotals() {
        let summary = LedgerAggregator.monthSummary(of: entries, year: 2026, month: 9, calendar: calendar)
        XCTAssertEqual(summary.totalExpenseCents, 12_450)
        XCTAssertEqual(summary.totalIncomeCents, 1_200_000)
        XCTAssertEqual(summary.balanceCents, 1_187_550)
    }

    func testDailyExpensesCoverWholeMonth() {
        let summary = LedgerAggregator.monthSummary(of: entries, year: 2026, month: 9, calendar: calendar)
        XCTAssertEqual(summary.dailyExpenses.count, 30) // 9 月 30 天
        XCTAssertEqual(summary.dailyExpenses[0].expenseCents, 1900)
        XCTAssertEqual(summary.dailyExpenses[1].expenseCents, 2850)
        XCTAssertEqual(summary.dailyExpenses[2].expenseCents, 6800 + 900)
        XCTAssertEqual(summary.dailyExpenses[10].expenseCents, 0)
    }

    func testTopCategoriesSorted() {
        let summary = LedgerAggregator.monthSummary(of: entries, year: 2026, month: 9, calendar: calendar)
        XCTAssertEqual(summary.topExpenseCategories.first?.name, "订阅")
        XCTAssertEqual(summary.topExpenseCategories.first?.amountCents, 6800)
        XCTAssertEqual(summary.largestExpenseCategory, "订阅")
        let dining = summary.topExpenseCategories.first { $0.name == "餐饮" }
        XCTAssertEqual(dining?.amountCents, 2800)
        XCTAssertEqual(dining?.share ?? 0, 2800.0 / 12_450.0, accuracy: 0.0001)
    }

    func testMonthBoundaryExcluded() {
        let summary = LedgerAggregator.monthSummary(of: entries, year: 2026, month: 9, calendar: calendar)
        XCTAssertFalse(summary.dailyExpenses.contains { $0.day == 1 && $0.expenseCents == 12_950 })
        let october = LedgerAggregator.monthSummary(of: entries, year: 2026, month: 10, calendar: calendar)
        XCTAssertEqual(october.totalExpenseCents, 500)
    }

    func testMonthOverMonth() {
        XCTAssertEqual(LedgerAggregator.monthOverMonthPercent(current: 5000, previous: 4000)!, 25.0, accuracy: 0.0001)
        XCTAssertEqual(LedgerAggregator.monthOverMonthPercent(current: 3000, previous: 4000)!, -25.0, accuracy: 0.0001)
        XCTAssertNil(LedgerAggregator.monthOverMonthPercent(current: 100, previous: 0))
    }

    // MARK: 日均环比（2026-12 用户口径：总额 ÷ 有支出记录天数，再跨月对比）

    func testActiveExpenseDayCountDeduplicatesDays() {
        // 9/1、9/2、9/3（同日两笔算一天）共 3 天；收入不算；10 月 1 天。
        XCTAssertEqual(LedgerAggregator.activeExpenseDayCount(of: entries, year: 2026, month: 9, calendar: calendar), 3)
        XCTAssertEqual(LedgerAggregator.activeExpenseDayCount(of: entries, year: 2026, month: 10, calendar: calendar), 1)
    }

    func testActiveExpenseDayCountExcludesExcludedEntries() {
        let all = entries + [LedgerEntry(type: .expense, amountCents: 9_999, categoryName: "垫付",
                                         transactionDate: date(9, 20), excludeFromStats: true)]
        XCTAssertEqual(LedgerAggregator.activeExpenseDayCount(of: all, year: 2026, month: 9, calendar: calendar), 3)
    }

    func testActiveDailyExpenseDayCountScopesToDailyCollection() {
        let withSpecial = entries + [
            LedgerEntry(type: .expense, amountCents: 5_000, categoryName: "数码",
                        transactionDate: date(9, 2), collectionID: UUID()),
            LedgerEntry(type: .expense, amountCents: 3_000, categoryName: "餐饮", transactionDate: date(9, 21)),
        ]
        // 专项账目（9/2）不算日常天数也不产生新日；9/21 是新的日常消费日 → 4 天。
        XCTAssertEqual(LedgerAggregator.activeDailyExpenseDayCount(of: withSpecial, year: 2026, month: 9, calendar: calendar), 4)
        XCTAssertEqual(LedgerAggregator.activeExpenseDayCount(of: withSpecial, year: 2026, month: 9, calendar: calendar), 4)
    }

    func testMonthOverMonthDailyAveragePercent() {
        // 10 月 12 天花 6_000（日均 500）vs 9 月 30 天花 9_000（日均 300）→ +66.7%
        let up = LedgerAggregator.monthOverMonthDailyAveragePercent(
            currentTotal: 6_000, currentActiveDays: 12,
            previousTotal: 9_000, previousActiveDays: 30)
        XCTAssertEqual(up!, 200.0 / 3.0, accuracy: 0.0001)
        // 总额持平但本期天数多 → 日均下降（这正是要修正「总额环比虚高」的场景）
        let down = LedgerAggregator.monthOverMonthDailyAveragePercent(
            currentTotal: 9_000, currentActiveDays: 30,
            previousTotal: 9_000, previousActiveDays: 10)
        XCTAssertEqual(down!, -200.0 / 3.0, accuracy: 0.0001)
        // 任一期没有支出记录（0 天）→ nil，界面隐藏 chip
        XCTAssertNil(LedgerAggregator.monthOverMonthDailyAveragePercent(
            currentTotal: 1_000, currentActiveDays: 0,
            previousTotal: 9_000, previousActiveDays: 10))
        XCTAssertNil(LedgerAggregator.monthOverMonthDailyAveragePercent(
            currentTotal: 1_000, currentActiveDays: 3,
            previousTotal: 0, previousActiveDays: 10))
    }

    func testTodayExpense() {
        let now = date(9, 3, 20)
        XCTAssertEqual(LedgerAggregator.todayExpenseCents(of: entries, now: now, calendar: calendar), 7700)
    }

    // MARK: 自定义自然日区间（「到」当天须纳入）

    func testDayRangeIncludesEndDay() {
        let start = LedgerAggregator.dayRange(from: date(11, 20), to: date(11, 24), calendar: calendar)
        XCTAssertEqual(start.start, calendar.startOfDay(for: date(11, 20)))
        XCTAssertEqual(start.end, calendar.startOfDay(for: date(11, 25)))
        // 结束日当天任意时刻都在区间内
        let r = LedgerAggregator.rangeSummary(of: entries, from: start.start, to: start.end, calendar: calendar)
        XCTAssertEqual(r.daily.count, 5) // 20–24 共 5 天
    }

    func testDayRangeReversedSelection() {
        let r = LedgerAggregator.dayRange(from: date(11, 24), to: date(11, 20), calendar: calendar)
        XCTAssertEqual(r.start, calendar.startOfDay(for: date(11, 20)))
        XCTAssertEqual(r.end, calendar.startOfDay(for: date(11, 25)))
    }

    func testDayRangeSameDay() {
        let r = LedgerAggregator.dayRange(from: date(11, 24, 9), to: date(11, 24, 18), calendar: calendar)
        XCTAssertEqual(r.start, calendar.startOfDay(for: date(11, 24)))
        XCTAssertEqual(r.end, calendar.startOfDay(for: date(11, 25)))
    }

    func testRangeSummaryCountsExpenseOnEndDay() {
        let endDayExpense = [LedgerEntry(type: .expense, amountCents: 4200, categoryName: "餐饮",
                                         transactionDate: date(11, 24, 23))]
        let r = LedgerAggregator.dayRange(from: date(11, 20), to: date(11, 24), calendar: calendar)
        let summary = LedgerAggregator.rangeSummary(of: endDayExpense, from: r.start, to: r.end, calendar: calendar)
        XCTAssertEqual(summary.totalExpenseCents, 4200)
        XCTAssertEqual(summary.daily.last?.expenseCents, 4200)
    }

    // MARK: 分类下钻（商户 Top 与合计同口径）

    private var drillEntries: [LedgerEntry] {
        [
            // 同一商户多笔（合计可下钻）：1200 + 2390 = 3590
            LedgerEntry(type: .expense, amountCents: 1200, categoryName: "餐饮",
                        transactionDate: date(11, 21, 10), merchantName: "淘宝闪购"),
            LedgerEntry(type: .expense, amountCents: 2390, categoryName: "餐饮",
                        transactionDate: date(11, 22, 12), merchantName: "淘宝闪购"),
            LedgerEntry(type: .expense, amountCents: 18094, categoryName: "餐饮",
                        transactionDate: date(11, 23, 18), merchantName: "美团"),
            // 退款、不计入、跨分类、区间外：都不进商户 Top
            LedgerEntry(type: .expense, amountCents: 1000, categoryName: "餐饮",
                        transactionDate: date(11, 23, 19), merchantName: "淘宝闪购", isRefund: true),
            LedgerEntry(type: .expense, amountCents: 999, categoryName: "餐饮",
                        transactionDate: date(11, 23, 20), merchantName: "淘宝闪购", excludeFromStats: true),
            LedgerEntry(type: .expense, amountCents: 5000, categoryName: "购物",
                        transactionDate: date(11, 23, 21), merchantName: "淘宝闪购"),
            LedgerEntry(type: .expense, amountCents: 700, categoryName: "餐饮",
                        transactionDate: date(12, 21), merchantName: "鸡柳大人"),
        ]
    }

    func testCategoryDetailMerchantTopGroupsAndExcludes() {
        let r = LedgerAggregator.dayRange(from: date(11, 20), to: date(12, 20), calendar: calendar)
        let detail = LedgerAggregator.categoryDetail(of: drillEntries, categoryName: "餐饮",
                                                     from: r.start, to: r.end, calendar: calendar)
        // 商户按金额降序：美团 18094 > 淘宝闪购 3590。
        XCTAssertEqual(detail.topMerchants.map(\.name), ["美团", "淘宝闪购"])
        XCTAssertEqual(detail.topMerchants.first?.amountCents, 18_094)
        // 同商户多笔合并（3590 = 1200 + 2390），退款/不计入/跨分类/区间外不参与。
        XCTAssertEqual(detail.topMerchants.last?.amountCents, 3_590)
        XCTAssertEqual(detail.totalCents, 18_094 + 3_590)
        XCTAssertEqual(detail.transactionCount, 3)
    }

    func testCategoryDetailUnrecordedMerchantFallback() {
        let entries = [
            LedgerEntry(type: .expense, amountCents: 800, categoryName: "餐饮", transactionDate: date(11, 21)),
            LedgerEntry(type: .expense, amountCents: 400, categoryName: "餐饮", transactionDate: date(11, 22)),
        ]
        let r = LedgerAggregator.dayRange(from: date(11, 20), to: date(11, 24), calendar: calendar)
        let detail = LedgerAggregator.categoryDetail(of: entries, categoryName: "餐饮",
                                                     from: r.start, to: r.end, calendar: calendar)
        XCTAssertEqual(detail.topMerchants.map(\.name), [LedgerAggregator.unrecordedMerchantName])
        XCTAssertEqual(detail.topMerchants.first?.amountCents, 1_200)
    }

    func testCategoryDetailMerchantLimit() {
        let many = (1...7).map {
            LedgerEntry(type: .expense, amountCents: Int64($0) * 100, categoryName: "餐饮",
                        transactionDate: date(11, 21), merchantName: "商户\($0)")
        }
        let r = LedgerAggregator.dayRange(from: date(11, 20), to: date(11, 24), calendar: calendar)
        let detail = LedgerAggregator.categoryDetail(of: many, categoryName: "餐饮",
                                                     from: r.start, to: r.end, calendar: calendar)
        XCTAssertEqual(detail.topMerchants.count, 5) // 默认 merchantLimit = 5
        // 金额最大的 5 个留下，且按金额降序。
        XCTAssertEqual(detail.topMerchants.map(\.name), ["商户7", "商户6", "商户5", "商户4", "商户3"])
    }

    // MARK: 分类下钻净额配平（B3 修复 2026-12-10 交互审查：入口净额、落地毛额的金额断裂）

    func testCategoryDetailNetTotalSubtractsAttributedRefunds() {
        let originalID = UUID()
        let entries = [
            LedgerEntry(id: originalID, type: .expense, amountCents: 11_000, categoryName: "餐饮",
                        transactionDate: date(11, 21), merchantName: "火锅"),
            LedgerEntry(type: .income, amountCents: 3_000, categoryName: "餐饮",
                        transactionDate: date(11, 23), isRefund: true, relatedID: originalID),
        ]
        let r = LedgerAggregator.dayRange(from: date(11, 20), to: date(11, 24), calendar: calendar)
        let detail = LedgerAggregator.categoryDetail(of: entries, categoryName: "餐饮",
                                                     from: r.start, to: r.end, calendar: calendar)
        XCTAssertEqual(detail.totalCents, 11_000)          // 毛口径保持不变（商户 Top/每日趋势仍毛）
        XCTAssertEqual(detail.linkedRefundCents, 3_000)
        XCTAssertEqual(detail.netTotalCents, 8_000)        // 与月度分类排行净额同口径
        XCTAssertEqual(detail.transactionCount, 1)         // 笔数只计支出（保持既有语义）
    }

    func testCategoryDetailRefundAttributionFollowsOriginalCategory() {
        let diningID = UUID()
        let shoppingID = UUID()
        let entries = [
            LedgerEntry(id: diningID, type: .expense, amountCents: 10_000, categoryName: "餐饮",
                        transactionDate: date(11, 21)),
            // 退款自身分类写「购物」，但原单是餐饮 → 归属餐饮（与 monthSummary 同构）
            LedgerEntry(type: .income, amountCents: 2_000, categoryName: "购物",
                        transactionDate: date(11, 22), isRefund: true, relatedID: diningID),
            // 指向购物原单的退款 → 不归属餐饮（归属跟原单分类走，与 monthSummary 同构）
            LedgerEntry(id: shoppingID, type: .expense, amountCents: 9_000, categoryName: "购物",
                        transactionDate: date(11, 21)),
            LedgerEntry(type: .income, amountCents: 1_000, categoryName: "餐饮",
                        transactionDate: date(11, 22), isRefund: true, relatedID: shoppingID),
        ]
        let r = LedgerAggregator.dayRange(from: date(11, 20), to: date(11, 24), calendar: calendar)
        let detail = LedgerAggregator.categoryDetail(of: entries, categoryName: "餐饮",
                                                     from: r.start, to: r.end, calendar: calendar)
        XCTAssertEqual(detail.linkedRefundCents, 2_000)
        XCTAssertEqual(detail.netTotalCents, 8_000)
    }

    func testCategoryDetailRefundWithoutRelationOrExcludedNotAttributed() {
        let entries = [
            LedgerEntry(type: .expense, amountCents: 10_000, categoryName: "餐饮",
                        transactionDate: date(11, 21)),
            // 未关联的退款只算收入，不动分类净额（monthSummary 同规则）
            LedgerEntry(type: .income, amountCents: 2_000, categoryName: "餐饮",
                        transactionDate: date(11, 22), isRefund: true),
            // 「不计入统计」的退款整体跳过
            LedgerEntry(type: .income, amountCents: 3_000, categoryName: "餐饮",
                        transactionDate: date(11, 22), isRefund: true,
                        relatedID: UUID(), excludeFromStats: true),
        ]
        let r = LedgerAggregator.dayRange(from: date(11, 20), to: date(11, 24), calendar: calendar)
        let detail = LedgerAggregator.categoryDetail(of: entries, categoryName: "餐饮",
                                                     from: r.start, to: r.end, calendar: calendar)
        XCTAssertEqual(detail.linkedRefundCents, 0)
        XCTAssertEqual(detail.netTotalCents, 10_000)
    }

    func testCategoryDetailNetTotalClampedAtZero() {
        let originalID = UUID()
        let entries = [
            LedgerEntry(id: originalID, type: .expense, amountCents: 11_000, categoryName: "餐饮",
                        transactionDate: date(11, 21)),
            LedgerEntry(type: .income, amountCents: 50_000, categoryName: "餐饮",
                        transactionDate: date(11, 23), isRefund: true, relatedID: originalID),
        ]
        let r = LedgerAggregator.dayRange(from: date(11, 20), to: date(11, 24), calendar: calendar)
        let detail = LedgerAggregator.categoryDetail(of: entries, categoryName: "餐饮",
                                                     from: r.start, to: r.end, calendar: calendar)
        XCTAssertEqual(detail.linkedRefundCents, 50_000)
        XCTAssertEqual(detail.netTotalCents, 0) // 月度分类排行按分类钳 0，下钻同构
    }

    func testCategoryDetailRefundWithOriginalOutsideRangeStillAttributed() {
        let originalID = UUID()
        let entries = [
            // 原支出在区间外（上月），退款在本区间 → 仍归属原单分类（退款按自身日期入区间）
            LedgerEntry(id: originalID, type: .expense, amountCents: 20_000, categoryName: "餐饮",
                        transactionDate: date(10, 15)),
            LedgerEntry(type: .income, amountCents: 5_000, categoryName: "餐饮",
                        transactionDate: date(11, 22), isRefund: true, relatedID: originalID),
        ]
        let r = LedgerAggregator.dayRange(from: date(11, 20), to: date(11, 24), calendar: calendar)
        let detail = LedgerAggregator.categoryDetail(of: entries, categoryName: "餐饮",
                                                     from: r.start, to: r.end, calendar: calendar)
        XCTAssertEqual(detail.totalCents, 0)   // 区间内无支出
        XCTAssertEqual(detail.linkedRefundCents, 5_000)
        XCTAssertEqual(detail.netTotalCents, 0)
    }
}
