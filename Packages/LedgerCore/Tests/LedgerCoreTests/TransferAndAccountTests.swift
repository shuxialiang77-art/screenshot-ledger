import XCTest
@testable import LedgerCore

/// 转账与账户余额（钱迹对标，docs/03 §4 验证清单）：
/// 转账不影响任何收支统计；余额 = 初始 + 收入 − 支出 + 转入 − 转出。
final class TransferAndAccountTests: XCTestCase {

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

    private var monthEntries: [LedgerEntry] {
        [
            LedgerEntry(type: .expense, amountCents: 1000, categoryName: "餐饮",
                        transactionDate: date(9, 2), accountName: "微信"),
            LedgerEntry(type: .income, amountCents: 2000, categoryName: "工资",
                        transactionDate: date(9, 3), accountName: "银行卡"),
            LedgerEntry(type: .transfer, amountCents: 500, categoryName: nil,
                        transactionDate: date(9, 4), accountName: "银行卡", toAccountName: "微信"),
        ]
    }

    // MARK: - 转账不进收支统计

    func testTransferExcludedFromMonthSummary() {
        let summary = LedgerAggregator.monthSummary(of: monthEntries, year: 2026, month: 9, calendar: calendar)
        XCTAssertEqual(summary.totalExpenseCents, 1000)
        XCTAssertEqual(summary.totalIncomeCents, 2000)
        XCTAssertEqual(summary.balanceCents, 1000)
    }

    func testTransferExcludedFromDailyExpensesAndCalendar() {
        let summary = LedgerAggregator.monthSummary(of: monthEntries, year: 2026, month: 9, calendar: calendar)
        XCTAssertEqual(summary.dailyExpenses[3].expenseCents, 0) // 9/4 只有转账

        let aggregates = LedgerAggregator.dayAggregates(
            inMonth: 9, ofYear: 2026, of: monthEntries, calendar: calendar)
        let day4 = calendar.startOfDay(for: date(9, 4))
        XCTAssertNil(aggregates[day4], "只有转账的日子不应出现在日历格")
    }

    func testTransferExcludedFromRangeSummaryAndYearlySeries() {
        let range = LedgerAggregator.rangeSummary(of: monthEntries,
                                                  from: date(9, 1, 0), to: date(10, 1, 0), calendar: calendar)
        XCTAssertEqual(range.totalExpenseCents, 1000)
        XCTAssertEqual(range.totalIncomeCents, 2000)

        let series = LedgerAggregator.monthlySeries(of: monthEntries, year: 2026, calendar: calendar)
        XCTAssertEqual(series[8].expenseCents, 1000)
        XCTAssertEqual(series[8].incomeCents, 2000)
    }

    func testTransferExcludedFromCategoryRanking() {
        let summary = LedgerAggregator.monthSummary(of: monthEntries, year: 2026, month: 9, calendar: calendar)
        XCTAssertFalse(summary.topExpenseCategories.contains { $0.name == "其他" && $0.amountCents == 500 })
    }

    // MARK: - 余额

    func testBalances() {
        let balances = AccountBalancer.balances(
            initials: ["现金": 10_000, "微信": 0, "银行卡": 100_000],
            entries: monthEntries)
        XCTAssertEqual(balances["现金"], 10_000)
        XCTAssertEqual(balances["微信"], -500, "0 − 支出 1000 + 转入 500")
        XCTAssertEqual(balances["银行卡"], 101_500, "100,000 + 收入 2000 − 转出 500")
    }

    func testExcludedFromStatsStillAffectsBalance() {
        let entries = [
            LedgerEntry(type: .expense, amountCents: 300, categoryName: "人情",
                        transactionDate: date(9, 5), excludeFromStats: true, accountName: "现金"),
        ]
        let balances = AccountBalancer.balances(initials: ["现金": 1000], entries: entries)
        XCTAssertEqual(balances["现金"], 700, "不计入统计只影响报表，钱确实动过")
    }

    func testBalancesOrderedAndUnknownAccountsAppended() {
        let result = AccountBalancer.balances(
            initials: ["微信": 100],
            entries: [LedgerEntry(type: .expense, amountCents: 100, categoryName: "餐饮",
                                  transactionDate: date(9, 2), accountName: "新账户")],
            order: ["微信", "现金"])
        XCTAssertEqual(result.map(\.name), ["微信", "现金", "新账户"])
        XCTAssertEqual(result.first { $0.name == "新账户" }?.balanceCents, -100)
    }

    func testAccountFlowsIgnoreTransfersAndRespectRange() {
        let flows = AccountBalancer.accountFlows(name: "微信", entries: monthEntries)
        XCTAssertEqual(flows.expense, 1000)
        XCTAssertEqual(flows.income, 0, "转账转入不算该账户收入")

        let oct = AccountBalancer.accountFlows(
            name: "微信",
            entries: monthEntries + [LedgerEntry(type: .expense, amountCents: 700, categoryName: "购物",
                                                 transactionDate: date(10, 2), accountName: "微信")],
            from: date(10, 1, 0), to: date(11, 1, 0))
        XCTAssertEqual(oct.expense, 700)
        XCTAssertEqual(oct.income, 0)
    }

    // MARK: - 展示

    func testTransferAmountFormatting() {
        XCTAssertEqual(MoneyFormatter.transaction(cents: 500, type: .transfer), "¥5.00")
    }

    func testTransferRawValueRoundTrip() {
        XCTAssertEqual(TxnType(rawValue: "transfer"), .transfer)
        XCTAssertEqual(TxnType.transfer.rawValue, "transfer")
    }
}
