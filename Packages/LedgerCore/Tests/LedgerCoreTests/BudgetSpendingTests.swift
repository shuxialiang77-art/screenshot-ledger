import XCTest
@testable import LedgerCore

/// Stage 43 大额支出不进预算：预算考核口径聚合（budgetSpending）。
/// 语义基线：大额要进统计（花在哪如实反映），只是不参与预算考核；
/// excludeFromStats ⊃ excludeFromBudget（「不计入统计」的账目两者皆不计入）。
final class BudgetSpendingTests: XCTestCase {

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

    private func entry(_ type: TxnType, _ cents: Int64, category: String? = nil,
                       date: Date, excludeFromStats: Bool = false, excludeFromBudget: Bool = false,
                       isRefund: Bool = false, relatedID: UUID? = nil,
                       id: UUID = UUID()) -> LedgerEntry {
        LedgerEntry(id: id, type: type, amountCents: cents, categoryName: category,
                    transactionDate: date, isRefund: isRefund, relatedID: relatedID,
                    excludeFromStats: excludeFromStats, excludeFromBudget: excludeFromBudget)
    }

    // MARK: 基本口径

    func testMarkedExpenseOutOfBudgetSpentButInStats() {
        let entries = [
            entry(.expense, 300_000, category: "装修", date: date(11, 2), excludeFromBudget: true),
            entry(.expense, 100_000, category: "餐饮", date: date(11, 3)),
        ]
        let budget = LedgerAggregator.budgetSpending(of: entries, year: 2026, month: 11, calendar: calendar)
        XCTAssertEqual(budget.grossExpenseCents, 100_000, "大额标记不进预算已花")
        XCTAssertEqual(budget.netExpenseCents, 100_000)
        XCTAssertEqual(budget.excludedCount, 1)
        XCTAssertEqual(budget.excludedCents, 300_000)

        let stats = LedgerAggregator.monthSummary(of: entries, year: 2026, month: 11, calendar: calendar)
        XCTAssertEqual(stats.totalExpenseCents, 400_000, "统计口径不变：大额仍计入")
        XCTAssertEqual(stats.topExpenseCategories.first?.name, "装修", "分类排行仍含大额")
    }

    func testUnmarkedEntriesMatchMonthSummaryExactly() {
        // 无标记时预算口径与统计口径完全一致（老用户数字不跳变的守恒断言）。
        let entries = [
            entry(.expense, 6800, category: "订阅", date: date(11, 1)),
            entry(.expense, 900, category: "餐饮", date: date(11, 2)),
            entry(.expense, 900, category: "餐饮", date: date(11, 5)),
            entry(.income, 1_200_000, category: "工资", date: date(11, 10)),
        ]
        let budget = LedgerAggregator.budgetSpending(of: entries, year: 2026, month: 11, calendar: calendar)
        let stats = LedgerAggregator.monthSummary(of: entries, year: 2026, month: 11, calendar: calendar)
        XCTAssertEqual(budget.grossExpenseCents, stats.totalExpenseCents)
        XCTAssertEqual(budget.netExpenseCents, stats.netExpenseCents)
        XCTAssertEqual(budget.byCategory.map(\.name), stats.topExpenseCategories.map(\.name))
        XCTAssertEqual(budget.byCategory.map(\.amountCents), stats.topExpenseCategories.map(\.amountCents))
        XCTAssertEqual(budget.excludedCount, 0)
    }

    func testCategoryBudgetExcludesMarkedExpense() {
        let entries = [
            entry(.expense, 300_000, category: "购物", date: date(11, 2), excludeFromBudget: true),
            entry(.expense, 50_000, category: "购物", date: date(11, 3)),
            entry(.expense, 20_000, category: "餐饮", date: date(11, 4)),
        ]
        let budget = LedgerAggregator.budgetSpending(of: entries, year: 2026, month: 11, calendar: calendar)
        XCTAssertEqual(budget.byCategory.first?.name, "购物")
        XCTAssertEqual(budget.byCategory.first?.amountCents, 50_000, "分类预算口径不含大额标记")
        XCTAssertEqual(budget.byCategory.count, 2)
    }

    // MARK: 与 excludeFromStats 叠加

    func testStatsExclusionSupersedesBudgetExclusion() {
        let entries = [
            // 既是「不计入统计」又标了大额 → 整体排除，不重复计入大额提示
            entry(.expense, 50_000, category: "人情", date: date(11, 2),
                  excludeFromStats: true, excludeFromBudget: true),
            entry(.expense, 300_000, category: "装修", date: date(11, 3), excludeFromBudget: true),
            entry(.expense, 80_000, category: "餐饮", date: date(11, 4)),
        ]
        let budget = LedgerAggregator.budgetSpending(of: entries, year: 2026, month: 11, calendar: calendar)
        XCTAssertEqual(budget.grossExpenseCents, 80_000)
        XCTAssertEqual(budget.excludedCount, 1, "「不计入统计」的账目不再计入大额提示")
        XCTAssertEqual(budget.excludedCents, 300_000)
        XCTAssertEqual(budget.byCategory.first?.name, "餐饮")
    }

    // MARK: 撤标还原

    func testUnmarkingRestoresBudgetSpending() {
        let marked = [
            entry(.expense, 300_000, category: "装修", date: date(11, 2), excludeFromBudget: true),
            entry(.expense, 80_000, category: "餐饮", date: date(11, 3)),
        ]
        let unmarked = [
            entry(.expense, 300_000, category: "装修", date: date(11, 2)),
            entry(.expense, 80_000, category: "餐饮", date: date(11, 3)),
        ]
        let before = LedgerAggregator.budgetSpending(of: marked, year: 2026, month: 11, calendar: calendar)
        let after = LedgerAggregator.budgetSpending(of: unmarked, year: 2026, month: 11, calendar: calendar)
        XCTAssertEqual(before.grossExpenseCents, 80_000)
        XCTAssertEqual(after.grossExpenseCents, 380_000, "撤标后立即恢复参与预算口径")
        XCTAssertEqual(after.excludedCount, 0)
    }

    // MARK: 关联退款联动

    func testRefundOfMarkedExpenseAlsoOutOfBudget() {
        let originalID = UUID()
        let entries = [
            entry(.expense, 300_000, category: "装修", date: date(11, 2),
                  excludeFromBudget: true, id: originalID),
            entry(.income, 50_000, category: "装修", date: date(11, 8),
                  isRefund: true, relatedID: originalID),
            entry(.expense, 80_000, category: "餐饮", date: date(11, 4)),
        ]
        let budget = LedgerAggregator.budgetSpending(of: entries, year: 2026, month: 11, calendar: calendar)
        XCTAssertEqual(budget.grossExpenseCents, 80_000)
        XCTAssertEqual(budget.linkedRefundCents, 0, "原支出不在考核集，其退款同步跳过（不虚低）")
        XCTAssertEqual(budget.netExpenseCents, 80_000)

        let stats = LedgerAggregator.monthSummary(of: entries, year: 2026, month: 11, calendar: calendar)
        XCTAssertEqual(stats.netExpenseCents, 330_000, "统计口径照常抵扣退款")
    }

    func testRefundOfUnmarkedExpenseStillDeducts() {
        let originalID = UUID()
        let entries = [
            entry(.expense, 100_000, category: "购物", date: date(11, 2), id: originalID),
            entry(.income, 30_000, category: "购物", date: date(11, 8),
                  isRefund: true, relatedID: originalID),
        ]
        let budget = LedgerAggregator.budgetSpending(of: entries, year: 2026, month: 11, calendar: calendar)
        XCTAssertEqual(budget.grossExpenseCents, 100_000)
        XCTAssertEqual(budget.linkedRefundCents, 30_000)
        XCTAssertEqual(budget.netExpenseCents, 70_000)
        XCTAssertEqual(budget.byCategory.first?.name, "购物")
        XCTAssertEqual(budget.byCategory.first?.amountCents, 70_000, "分类预算按净额")
    }

    // MARK: 边界

    func testCrossMonthEntriesNotCounted() {
        let entries = [
            entry(.expense, 100_000, category: "装修", date: date(10, 31), excludeFromBudget: true),
            entry(.expense, 200, category: "餐饮", date: date(12, 1), excludeFromBudget: true),
        ]
        let budget = LedgerAggregator.budgetSpending(of: entries, year: 2026, month: 11, calendar: calendar)
        XCTAssertEqual(budget.grossExpenseCents, 0)
        XCTAssertEqual(budget.excludedCount, 0)
        XCTAssertTrue(budget.byCategory.isEmpty)
    }

    func testEmptyEntries() {
        let budget = LedgerAggregator.budgetSpending(of: [], year: 2026, month: 11, calendar: calendar)
        XCTAssertEqual(budget.grossExpenseCents, 0)
        XCTAssertEqual(budget.netExpenseCents, 0)
        XCTAssertEqual(budget.excludedCount, 0)
        XCTAssertTrue(budget.byCategory.isEmpty)
    }
}
