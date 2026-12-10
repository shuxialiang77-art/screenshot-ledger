import XCTest
import SwiftData
@testable import Ledger
import LedgerCore

/// 快速文字的历史明细模糊学习（Stage 40）：LedgerStore.historyCategoryHint 取数 + 评分接线。
/// 评分逻辑本体在 LedgerCore.HistoryCategoryLearnerTests；这里验证 SwiftData 查询与过滤。
@MainActor
final class HistoryHintTests: XCTestCase {

    private func makeContext() throws -> ModelContext {
        ModelContext(try LedgerStore.makeInMemoryContainer())
    }

    private func insertExpense(_ context: ModelContext, merchant: String?, note: String? = nil,
                               category: String?, daysAgo: Int) {
        let day = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date())
        context.insert(Transaction(type: .expense, amountCents: 2300,
                                   categoryName: category, merchant: merchant, note: note,
                                   transactionDate: day ?? Date(), source: .manual))
    }

    func testExactMerchantFromHistory() throws {
        let context = try makeContext()
        insertExpense(context, merchant: "辣子鸡拌面", category: "餐饮", daysAgo: 3)
        XCTAssertEqual(LedgerStore.historyCategoryHint(for: "辣子鸡拌面", context: context), "餐饮")
    }

    func testContainmentFromHistory() throws {
        let context = try makeContext()
        insertExpense(context, merchant: "老王辣子鸡拌面大王", category: "餐饮", daysAgo: 3)
        XCTAssertEqual(LedgerStore.historyCategoryHint(for: "辣子鸡拌面", context: context), "餐饮")
    }

    /// 收入/转账不参与（历史候选只取支出）。
    func testIncomeRecordsIgnored() throws {
        let context = try makeContext()
        context.insert(Transaction(type: .income, amountCents: 2300,
                                   categoryName: "退款", merchant: "辣子鸡拌面",
                                   transactionDate: Date(), source: .manual))
        XCTAssertNil(LedgerStore.historyCategoryHint(for: "辣子鸡拌面", context: context))
    }

    /// 单字查询拒绝 + 无相关历史为 nil。
    func testShortQueryAndNoMatch() throws {
        let context = try makeContext()
        insertExpense(context, merchant: "老王辣子鸡拌面大王", category: "餐饮", daysAgo: 3)
        XCTAssertNil(LedgerStore.historyCategoryHint(for: "面", context: context))
        XCTAssertNil(LedgerStore.historyCategoryHint(for: "不明商户名", context: context))
    }
}
