import XCTest
@testable import LedgerCore

/// 账单报告构建器：事实口径（笔数/天数/转账）与统计口径（净支出/收入/结余/Top）分离。
/// 预期均为独立推算的业务结果（手算数字），不是与被调实现互相比对。
final class BillReportTests: XCTestCase {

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

    private func expense(_ cents: Int64, _ y: Int, _ m: Int, _ d: Int,
                         _ hour: Int = 12, _ minute: Int = 0,
                         category: String? = "餐饮", refund: Bool = false,
                         related: UUID? = nil, excluded: Bool = false) -> LedgerEntry {
        LedgerEntry(type: .expense, amountCents: cents, categoryName: category,
                    transactionDate: date(y, m, d, hour, minute), isRefund: refund,
                    relatedID: related, excludeFromStats: excluded)
    }

    // MARK: 周期边界与无效区间

    func testInvalidRangeReturnsNil() {
        XCTAssertNil(BillReportBuilder.build(entries: [], from: date(2026, 5, 1), to: date(2026, 5, 1), calendar: cal))
        XCTAssertNil(BillReportBuilder.build(entries: [], from: date(2026, 5, 2), to: date(2026, 5, 1), calendar: cal))
    }

    /// 起点包含、终点排除：5 月 1 日 0 点入账计入，6 月 1 日 0 点整（= end）不计入。
    func testHalfOpenIntervalBoundaries() {
        var cal0 = cal
        cal0.timeZone = tz
        let start = date(2026, 5, 1, 0, 0)
        let end = date(2026, 6, 1, 0, 0)
        let entries = [
            expense(1000, 2026, 5, 1, category: "餐饮"),  // 12:00 计入
            expense(2000, 2026, 5, 31, 23, 59),           // 月末最后一分钟计入
            expense(3000, 2026, 6, 1, category: "餐饮"),  // 12:00 不计入
        ]
        let report = BillReportBuilder.build(entries: entries, from: start, to: end, calendar: cal0)!
        XCTAssertEqual(report.totalCount, 2)
        XCTAssertEqual(report.netExpenseCents, 3000)
        // 与聚合器同区间结果一致（边界语义不漂移）
        let summary = LedgerAggregator.rangeSummary(of: entries, from: start, to: end, calendar: cal0)
        XCTAssertEqual(report.netExpenseCents, summary.netExpenseCents)
    }

    /// 恰好等于 start 的时刻计入、恰好等于 end 的时刻排除（可表示的端点时刻直测）。
    func testExactEndpointInstants() {
        let start = date(2026, 5, 1, 0, 0)
        let end = date(2026, 6, 1, 0, 0)
        let atStart = LedgerEntry(type: .expense, amountCents: 111, categoryName: "餐饮",
                                  transactionDate: start) // 恰好 = start
        let atEnd = LedgerEntry(type: .expense, amountCents: 222, categoryName: "餐饮",
                                transactionDate: end)     // 恰好 = end
        let report = BillReportBuilder.build(entries: [atStart, atEnd], from: start, to: end, calendar: cal)!
        XCTAssertEqual(report.totalCount, 1, "恰等于 end 的账目不应计入")
        XCTAssertEqual(report.grossExpenseCents, 111)
    }

    // MARK: 事实口径

    func testRecordedDaysCountsDistinctDays() {
        let entries = [
            expense(1000, 2026, 5, 1),
            expense(2000, 2026, 5, 1),            // 同日第二笔：不增加天数
            expense(3000, 2026, 5, 2),
            expense(4000, 2026, 6, 2),            // 跨月仍在年区间内
            expense(5000, 2027, 1, 2),            // 跨年，年区间外
        ]
        let year = BillReportBuilder.yearRange(year: 2026, calendar: cal)!
        let report = BillReportBuilder.build(entries: entries, from: year.start, to: year.end, calendar: cal)!
        XCTAssertEqual(report.totalCount, 4)
        XCTAssertEqual(report.recordedDays, 3)      // 5/1、5/2、6/2
        XCTAssertEqual(report.netExpenseCents, 10000)
    }

    func testTransferCountedInFactsNotInStats() {
        let transfer = LedgerEntry(type: .transfer, amountCents: 50_000, categoryName: nil,
                                   transactionDate: date(2026, 5, 3),
                                   accountName: "现金", toAccountName: "银行卡")
        let entries = [transfer, expense(1000, 2026, 5, 3)]
        let month = BillReportBuilder.monthRange(year: 2026, month: 5, calendar: cal)!
        let report = BillReportBuilder.build(entries: entries, from: month.start, to: month.end, calendar: cal)!
        XCTAssertEqual(report.totalCount, 2)          // 事实口径含转账
        XCTAssertEqual(report.recordedDays, 1)        // 同日
        XCTAssertEqual(report.transferCount, 1)
        XCTAssertEqual(report.transferCents, 50_000)
        XCTAssertEqual(report.netExpenseCents, 1000)  // 统计口径不含转账
        XCTAssertEqual(report.totalIncomeCents, 0)
        XCTAssertEqual(report.rawBalanceCents, -1000)
        XCTAssertEqual(report.netModeBalanceCents, -1000)
        XCTAssertFalse(report.isEmpty)
    }

    /// 只有转账或只有不计入统计账目的周期 → 不是空报告（票面出事实报告而非空态）。
    func testTransferOnlyPeriodIsNotEmptyReport() {
        let transfer = LedgerEntry(type: .transfer, amountCents: 10_000, categoryName: nil,
                                   transactionDate: date(2026, 5, 3),
                                   accountName: "现金", toAccountName: "银行卡")
        let excluded = expense(9_999, 2026, 5, 4, excluded: true)
        let month = BillReportBuilder.monthRange(year: 2026, month: 5, calendar: cal)!
        let report = BillReportBuilder.build(entries: [transfer, excluded], from: month.start, to: month.end, calendar: cal)!
        XCTAssertFalse(report.isEmpty)
        XCTAssertEqual(report.totalCount, 2)
        XCTAssertEqual(report.transferCount, 1)
        XCTAssertEqual(report.netExpenseCents, 0)     // 不计入统计的账目不进金额
        XCTAssertEqual(report.topExpenseCategories.count, 0)
    }

    // MARK: 统计口径（退款抵扣与 Top）

    func testLinkedRefundDeductsCategoryAndNetExpense() {
        let originalID = UUID()
        let original = LedgerEntry(id: originalID, type: .expense, amountCents: 10_000, categoryName: "数码",
                                   transactionDate: date(2026, 5, 2))
        let refund = LedgerEntry(type: .income, amountCents: 4_000, categoryName: "数码",
                                 transactionDate: date(2026, 5, 10), isRefund: true, relatedID: originalID)
        let month = BillReportBuilder.monthRange(year: 2026, month: 5, calendar: cal)!
        let report = BillReportBuilder.build(entries: [original, refund], from: month.start, to: month.end, calendar: cal)!
        XCTAssertEqual(report.grossExpenseCents, 10_000)
        XCTAssertEqual(report.netExpenseCents, 6_000)
        XCTAssertEqual(report.linkedRefundCents, 4_000)
        XCTAssertEqual(report.totalIncomeCents, 4_000)  // 聚合器口径：关联退款计入总收入
        XCTAssertEqual(report.netModeIncomeCents, 0)    // 净模式从收入侧同时扣除
        XCTAssertEqual(report.rawBalanceCents, -6_000)
        XCTAssertEqual(report.netModeBalanceCents, -6_000)  // 两口径结余一致（无双重抵扣）
        XCTAssertEqual(report.topExpenseCategories.first?.name, "数码")
        XCTAssertEqual(report.topExpenseCategories.first?.amountCents, 6_000)
    }

    func testTopCategoriesCappedAtFiveWithOriginalShareDenominator() {
        var entries: [LedgerEntry] = []
        let amounts: [Int64] = [50_000, 40_000, 30_000, 20_000, 10_000, 5_000] // 6 类
        for (index, cents) in amounts.enumerated() {
            entries.append(expense(cents, 2026, 5, 1, category: "类\(index)"))
        }
        let month = BillReportBuilder.monthRange(year: 2026, month: 5, calendar: cal)!
        let report = BillReportBuilder.build(entries: entries, from: month.start, to: month.end, calendar: cal)!
        XCTAssertEqual(report.topExpenseCategories.count, 5)
        XCTAssertEqual(report.topExpenseCategories.map(\.name), ["类0", "类1", "类2", "类3", "类4"])
        // share 分母保持全部分类总额（155_000），不因截取前 5 重新归一化
        let first = report.topExpenseCategories[0]
        XCTAssertEqual(first.share, 50_000.0 / 155_000.0, accuracy: 0.0001)
    }

    func testEmptyRangeIsEmptyReport() {
        let month = BillReportBuilder.monthRange(year: 2026, month: 5, calendar: cal)!
        let report = BillReportBuilder.build(entries: [], from: month.start, to: month.end, calendar: cal)!
        XCTAssertTrue(report.isEmpty)
        XCTAssertEqual(report.recordedDays, 0)
        XCTAssertEqual(report.rawBalanceCents, 0)
    }
}
