import XCTest
@testable import LedgerCore

/// 优化点收尾新增聚合能力：净支出（退款关联）、日历聚合、年序列、区间汇总、预算日均。
final class ExtendedAggregationTests: XCTestCase {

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

    // MARK: - 净支出（关联退款）

    func testNetExpenseSubtractsLinkedRefund() {
        let originalID = UUID()
        let entries = [
            LedgerEntry(id: originalID, type: .expense, amountCents: 28_900,
                        categoryName: "购物", transactionDate: date(9, 5), merchantKey: "京东"),
            LedgerEntry(type: .income, amountCents: 15_000, categoryName: "退款",
                        transactionDate: date(9, 20), isRefund: true, relatedID: originalID),
            // 未关联退款：只算收入
            LedgerEntry(type: .income, amountCents: 5_000, categoryName: "退款",
                        transactionDate: date(9, 21), isRefund: true),
        ]
        let s = LedgerAggregator.monthSummary(of: entries, year: 2026, month: 9, calendar: calendar)
        XCTAssertEqual(s.totalExpenseCents, 28_900)
        XCTAssertEqual(s.linkedRefundCents, 15_000)
        XCTAssertEqual(s.netExpenseCents, 13_900)
        XCTAssertEqual(s.totalIncomeCents, 20_000)
        // 分类里购物被抵扣为 13,900
        let shopping = s.topExpenseCategories.first { $0.name == "购物" }
        XCTAssertEqual(shopping?.amountCents, 13_900)
    }

    func testLinkedRefundInheritsOriginalCategory() {
        let originalID = UUID()
        let entries = [
            LedgerEntry(id: originalID, type: .expense, amountCents: 10_000,
                        categoryName: "数码", transactionDate: date(9, 5)),
            LedgerEntry(type: .income, amountCents: 4_000, categoryName: "退款",
                        transactionDate: date(9, 20), isRefund: true, relatedID: originalID),
        ]
        let s = LedgerAggregator.monthSummary(of: entries, year: 2026, month: 9, calendar: calendar)
        let digital = s.topExpenseCategories.first { $0.name == "数码" }
        XCTAssertEqual(digital?.amountCents, 6_000)
        // share 以净额为分母
        XCTAssertEqual(digital?.share ?? 0, 1.0, accuracy: 0.0001)
    }

    func testCategoryNetClampedAtZero() {
        let originalID = UUID()
        let entries = [
            LedgerEntry(id: originalID, type: .expense, amountCents: 3_000,
                        categoryName: "餐饮", transactionDate: date(9, 5)),
            LedgerEntry(type: .income, amountCents: 5_000, categoryName: "退款",
                        transactionDate: date(9, 20), isRefund: true, relatedID: originalID),
        ]
        let s = LedgerAggregator.monthSummary(of: entries, year: 2026, month: 9, calendar: calendar)
        XCTAssertTrue(s.topExpenseCategories.isEmpty, "抵扣到负的分类不应出现")
        XCTAssertEqual(s.netExpenseCents, -2_000, "净支出可以为负（退款大于当月支出）")
    }

    // MARK: - 不计入统计

    func testExcludedEntriesSkippedEverywhere() {
        let entries = [
            LedgerEntry(type: .expense, amountCents: 1_000, categoryName: "人情",
                        transactionDate: date(9, 5), excludeFromStats: true),
            LedgerEntry(type: .expense, amountCents: 2_000, categoryName: "餐饮",
                        transactionDate: date(9, 6)),
        ]
        let s = LedgerAggregator.monthSummary(of: entries, year: 2026, month: 9, calendar: calendar)
        XCTAssertEqual(s.totalExpenseCents, 2_000, "排除项不进总支出")
        let daily = LedgerAggregator.dayAggregates(inMonth: 9, ofYear: 2026, of: entries, calendar: calendar)
        XCTAssertEqual(daily.values.reduce(0) { $0 + $1.count }, 1, "排除项不进日历")
        let today = LedgerAggregator.todayExpenseCents(of: entries, now: date(9, 5, 18), calendar: calendar)
        XCTAssertEqual(today, 0, "排除项不进今日支出")
    }

    // MARK: - 日历聚合

    func testDayAggregates() {
        let entries = [
            LedgerEntry(type: .expense, amountCents: 1_500, categoryName: "餐饮", transactionDate: date(9, 19, 9)),
            LedgerEntry(type: .expense, amountCents: 3_548, categoryName: "购物", transactionDate: date(9, 19, 15)),
            LedgerEntry(type: .income, amountCents: 12_000_00, categoryName: "工资", transactionDate: date(9, 19, 10)),
            LedgerEntry(type: .expense, amountCents: 500, categoryName: "交通", transactionDate: date(9, 20, 8)),
        ]
        let agg = LedgerAggregator.dayAggregates(inMonth: 9, ofYear: 2026, of: entries, calendar: calendar)
        let d19 = agg[calendar.startOfDay(for: date(9, 19))]
        XCTAssertEqual(d19?.expenseCents, 5_048)
        XCTAssertEqual(d19?.incomeCents, 12_000_00)
        XCTAssertEqual(d19?.count, 3)
        XCTAssertEqual(agg.count, 2)
    }

    // MARK: - 年序列

    func testMonthlySeries() {
        let entries = [
            LedgerEntry(type: .expense, amountCents: 100, categoryName: "餐饮", transactionDate: date(1, 5)),
            LedgerEntry(type: .income, amountCents: 300, categoryName: "工资", transactionDate: date(12, 1)),
        ]
        let series = LedgerAggregator.monthlySeries(of: entries, year: 2026, calendar: calendar)
        XCTAssertEqual(series.count, 12)
        XCTAssertEqual(series[0].expenseCents, 100)
        XCTAssertEqual(series[0].incomeCents, 0)
        XCTAssertEqual(series[11].incomeCents, 300)
        XCTAssertEqual(series[4].expenseCents, 0)
    }

    // MARK: - 自定义区间

    func testRangeSummaryAcrossMonths() {
        let originalID = UUID()
        let entries = [
            LedgerEntry(type: .expense, amountCents: 1_000, categoryName: "餐饮", transactionDate: date(8, 30)),
            LedgerEntry(id: originalID, type: .expense, amountCents: 4_000, categoryName: "购物",
                        transactionDate: date(9, 2)),
            LedgerEntry(type: .income, amountCents: 1_500, categoryName: "退款",
                        transactionDate: date(9, 10), isRefund: true, relatedID: originalID),
            LedgerEntry(type: .expense, amountCents: 9_000, categoryName: "数码", transactionDate: date(9, 20)),
        ]
        let r = LedgerAggregator.rangeSummary(of: entries,
                                              from: calendar.startOfDay(for: date(8, 28)),
                                              to: calendar.startOfDay(for: date(9, 21)), calendar: calendar)
        XCTAssertEqual(r.totalExpenseCents, 14_000)
        XCTAssertEqual(r.linkedRefundCents, 1_500)
        XCTAssertEqual(r.netExpenseCents, 12_500)
        XCTAssertEqual(r.daily.count, 24, "8/28...9/20 共 24 天（[start, end) 语义）")
        XCTAssertEqual(r.daily.first?.expenseCents, 0)
        XCTAssertEqual(r.topExpenseCategories.first?.name, "数码")
        let shopping = r.topExpenseCategories.first { $0.name == "购物" }
        XCTAssertEqual(shopping?.amountCents, 2_500)
    }

    // MARK: - 预算日均

    func testDaysLeftInMonth() {
        XCTAssertEqual(LedgerAggregator.daysLeftInMonth(now: date(9, 1), calendar: calendar), 30)
        XCTAssertEqual(LedgerAggregator.daysLeftInMonth(now: date(9, 19), calendar: calendar), 12)
        XCTAssertEqual(LedgerAggregator.daysLeftInMonth(now: date(9, 30), calendar: calendar), 1)
    }

    func testDailySpendAllowance() {
        // 剩余 1,200 分，9/19 起还剩 12 天 → 每天 100 分
        let a = LedgerAggregator.dailySpendAllowanceCents(budgetCents: 3_000, spentCents: 1_800,
                                                          now: date(9, 19), calendar: calendar)
        XCTAssertEqual(a, 100)
        // 超支 → 负值
        let over = LedgerAggregator.dailySpendAllowanceCents(budgetCents: 1_000, spentCents: 2_000,
                                                             now: date(9, 19), calendar: calendar)
        XCTAssertEqual(over, -1_000 / 12)
    }
}

/// 退款 → 原支出候选匹配。
final class RefundMatcherTests: XCTestCase {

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

    func testSameMerchantExactAmountWins() {
        let entries = [
            LedgerEntry(type: .expense, amountCents: 28_900, categoryName: "购物",
                        transactionDate: date(9, 10), merchantKey: "京东"),
            LedgerEntry(type: .expense, amountCents: 28_900, categoryName: "购物",
                        transactionDate: date(9, 15), merchantKey: "淘宝"),
            LedgerEntry(type: .expense, amountCents: 50_000, categoryName: "数码",
                        transactionDate: date(9, 14), merchantKey: "京东"),
        ]
        let cands = RefundMatcher.candidates(refundAmountCents: 28_900, refundDate: date(9, 20),
                                             merchantKey: "京东", entries: entries, calendar: calendar)
        XCTAssertEqual(cands.first?.entry.merchantKey, "京东")
        XCTAssertEqual(cands.first?.entry.amountCents, 28_900)
        XCTAssertLessThanOrEqual(cands.count, 3)
    }

    func testRefundLargerThanOriginalRejected() {
        let entries = [
            LedgerEntry(type: .expense, amountCents: 1_000, categoryName: "餐饮",
                        transactionDate: date(9, 10), merchantKey: "瑞幸"),
        ]
        let cands = RefundMatcher.candidates(refundAmountCents: 5_000, refundDate: date(9, 20),
                                             merchantKey: "瑞幸", entries: entries, calendar: calendar)
        XCTAssertTrue(cands.isEmpty, "原支出金额小于退款金额 → 不可能是它的退款")
    }

    func testOldExpensesOutOfWindow() {
        let entries = [
            LedgerEntry(type: .expense, amountCents: 28_900, categoryName: "购物",
                        transactionDate: date(5, 1), merchantKey: "京东"),
        ]
        let cands = RefundMatcher.candidates(refundAmountCents: 28_900, refundDate: date(9, 20),
                                             merchantKey: "京东", entries: entries, calendar: calendar)
        XCTAssertTrue(cands.isEmpty, "90 天前的支出不参与匹配")
    }

    func testRefundAndExcludedEntriesNotCandidates() {
        let refundID = UUID()
        let entries = [
            LedgerEntry(id: refundID, type: .income, amountCents: 9_999, categoryName: "退款",
                        transactionDate: date(9, 10), isRefund: true),
            LedgerEntry(type: .expense, amountCents: 9_999, categoryName: "人情",
                        transactionDate: date(9, 10), excludeFromStats: true),
        ]
        let cands = RefundMatcher.candidates(refundAmountCents: 9_999, refundDate: date(9, 20),
                                             merchantKey: nil, entries: entries, calendar: calendar)
        XCTAssertTrue(cands.isEmpty)
    }
}

/// 商户规则 90 天衰减。
final class MerchantLearningTests: XCTestCase {

    private var now: Date {
        var comps = DateComponents()
        comps.year = 2026; comps.month = 9; comps.day = 20; comps.hour = 12
        return Calendar(identifier: .gregorian).date(from: comps)!
    }

    private func daysAgo(_ d: Double) -> Date { now.addingTimeInterval(-d * 86_400) }

    func testActiveWindow() {
        XCTAssertTrue(MerchantLearning.isActive(daysAgo(89), now: now))
        XCTAssertTrue(MerchantLearning.isActive(daysAgo(90), now: now), "第 90 天当天仍有效")
        XCTAssertFalse(MerchantLearning.isActive(daysAgo(91), now: now))
    }

    func testScorePrefersRecentAndHighHit() {
        let recentHigh = MerchantLearning.score(hitCount: 5, updatedAt: daysAgo(2), now: now)
        let oldHigh = MerchantLearning.score(hitCount: 5, updatedAt: daysAgo(80), now: now)
        let recentLow = MerchantLearning.score(hitCount: 1, updatedAt: daysAgo(2), now: now)
        XCTAssertGreaterThan(recentHigh, oldHigh)
        XCTAssertGreaterThan(recentHigh, recentLow)
        XCTAssertEqual(MerchantLearning.score(hitCount: 30, updatedAt: daysAgo(1), now: now),
                       MerchantLearning.score(hitCount: 20, updatedAt: daysAgo(1), now: now),
                       accuracy: 0.0001, "hitCount 上限 20，防单条规则独大")
        XCTAssertEqual(MerchantLearning.score(hitCount: 9, updatedAt: daysAgo(120), now: now), 0)
    }
}
