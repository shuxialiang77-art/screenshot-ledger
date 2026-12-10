import XCTest
@testable import Ledger
import LedgerCore
import SwiftData

/// 定期账单端到端（Stage 17）：到期入账、幂等防重、补记、暂停恢复、编辑窗口、删除跳过标记。
/// 全部用显式 now 驱动，日期确定不漂移。
final class RecurringBillStoreTests: XCTestCase {

    private var context: ModelContext!

    override func setUpWithError() throws {
        let container = try LedgerStore.makeInMemoryContainer()
        context = ModelContext(container)
    }

    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return c
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 10) -> Date {
        cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func allTransactions() -> [Transaction] {
        (try? context.fetch(FetchDescriptor<Transaction>(
            sortBy: [SortDescriptor(\.transactionDate)]))) ?? []
    }

    private func makeBill(name: String = "房租", day: Int, start: Date, effective: Date? = nil,
                          amount: Int64 = 260_000) -> RecurringBill {
        let bill = RecurringBill(name: name, amountCents: amount, categoryName: "居住",
                                 frequency: .monthly, dayOfMonth: day,
                                 startDate: start, effectiveFrom: effective ?? start)
        context.insert(bill)
        return bill
    }

    // MARK: 到期入账

    func testDueOccurrenceGeneratesExpense() throws {
        makeBill(day: 10, start: date(2026, 10, 1))
        try context.save()
        let created = LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 10, 22),
                                                                 calendar: cal)
        XCTAssertEqual(created, 1)
        let txn = allTransactions().first
        XCTAssertEqual(txn?.type, .expense)
        XCTAssertEqual(txn?.amountCents, 260_000)
        XCTAssertEqual(txn?.source, .recurring)
        XCTAssertEqual(txn?.recurringBillName, "房租")
        XCTAssertEqual(txn?.recurringOccurrenceKey, "2026-10-10")
        // 入账时刻 = 发生日 + 处理时刻的日内时间（补记带时间语义）；只断言自然日。
        XCTAssertEqual(RecurringEngine.dayKey(txn?.transactionDate ?? Date(), calendar: cal), "2026-10-10")
        XCTAssertEqual(txn?.categoryName, "居住")
    }

    func testFutureOccurrencesAreNotGenerated() throws {
        makeBill(day: 1, start: date(2026, 10, 1))
        try context.save()
        // 9 月看 10 月 1 日的账单 → 未到期不生成
        let created = LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 9, 20))
        XCTAssertEqual(created, 0)
    }

    // MARK: 幂等

    func testRepeatedProcessingDoesNotDuplicate() throws {
        makeBill(day: 10, start: date(2026, 10, 1))
        try context.save()
        let now = date(2026, 10, 22)
        XCTAssertEqual(LedgerStore.RecurringBills.processDueBills(context: context, now: now), 1)
        XCTAssertEqual(LedgerStore.RecurringBills.processDueBills(context: context, now: now), 0)
        XCTAssertEqual(LedgerStore.RecurringBills.processDueBills(context: context, now: now), 0)
        XCTAssertEqual(allTransactions().count, 1)
    }

    // MARK: 补记（用户一个月没打开 App）

    func testCatchUpGeneratesMissedMonths() throws {
        makeBill(day: 1, start: date(2026, 8, 1))
        try context.save()
        let created = LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 10, 22))
        XCTAssertEqual(created, 3)
        let keys = allTransactions().compactMap(\.recurringOccurrenceKey)
        XCTAssertEqual(keys, ["2026-08-01", "2026-09-01", "2026-10-01"])
    }

    func testNewBillNeverBackfillsBeforeCreation() throws {
        // 开始日期在过去，但 effectiveFrom = 创建当天 → 不悄悄补 3 个月房租
        makeBill(day: 1, start: date(2026, 8, 1), effective: date(2026, 10, 22))
        try context.save()
        let created = LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 10, 22))
        XCTAssertEqual(created, 0)
    }

    // MARK: 月末钳制落库

    func testDay31LandsOnMonthEnd() throws {
        makeBill(name: "会员", day: 31, start: date(2026, 1, 31), amount: 1_500)
        try context.save()
        LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 3, 31))
        let keys = allTransactions().compactMap(\.recurringOccurrenceKey)
        XCTAssertEqual(keys, ["2026-01-31", "2026-02-28", "2026-03-31"])
    }

    // MARK: 暂停 / 恢复

    func testPauseStopsGeneration() throws {
        let bill = makeBill(day: 10, start: date(2026, 9, 1))
        try context.save()
        LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 9, 20))
        LedgerStore.RecurringBills.pause(bill, now: date(2026, 9, 25))
        try context.save()
        XCTAssertEqual(LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 12, 20)), 0)
        XCTAssertEqual(allTransactions().count, 1, "暂停期间不再生成")
    }

    func testResumeDoesNotBackfillPausedPeriod() throws {
        let bill = makeBill(day: 10, start: date(2026, 9, 1))
        try context.save()
        LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 9, 20))
        LedgerStore.RecurringBills.pause(bill, now: date(2026, 9, 25))
        LedgerStore.RecurringBills.resume(bill, now: date(2026, 11, 25))
        try context.save()
        // 恢复后窗口从 11/25 起：10/10、11/10（暂停期/窗口前）都不补，下一笔 12/10。
        XCTAssertEqual(LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 12, 20)), 1)
        let keys = allTransactions().compactMap(\.recurringOccurrenceKey)
        XCTAssertEqual(keys, ["2026-09-10", "2026-12-10"])
    }

    // MARK: 编辑

    func testScheduleEditMovesWindowForwardWithoutTouchingHistory() throws {
        let bill = makeBill(day: 10, start: date(2026, 10, 1))
        try context.save()
        LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 10, 22))
        XCTAssertEqual(allTransactions().count, 1)

        // 10/22 把扣费日改成 15 日：过去缺口不补，下一期 11/15。
        bill.rule = .monthly(15)
        LedgerStore.RecurringBills.applyScheduleEdit(bill, now: date(2026, 10, 22))
        try context.save()
        XCTAssertEqual(LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 10, 22)), 0)
        XCTAssertEqual(LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 11, 22)), 1)
        XCTAssertEqual(allTransactions().last?.recurringOccurrenceKey, "2026-11-15")
        // 历史那笔金额与发生日不变
        XCTAssertEqual(allTransactions().first?.recurringOccurrenceKey, "2026-10-10")
    }

    func testAmountEditOnlyAffectsFutureGeneratedEntries() throws {
        let bill = makeBill(day: 10, start: date(2026, 10, 1))
        try context.save()
        LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 10, 22))
        bill.amountCents = 320_000
        try context.save()
        LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 11, 22))
        let amounts = allTransactions().map(\.amountCents)
        XCTAssertEqual(amounts, [260_000, 320_000], "历史不变，未来按新金额")
    }

    // MARK: 删除

    func testDeletingGeneratedTxnMarksSkipAndDoesNotRegenerate() throws {
        let bill = makeBill(day: 10, start: date(2026, 10, 1))
        try context.save()
        LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 10, 22))
        let txn = allTransactions().first!
        LedgerStore.RecurringBills.deleteTransaction(txn, context: context)
        XCTAssertEqual(allTransactions().count, 0)
        XCTAssertEqual(bill.skippedKeys, ["2026-10-10"])
        // 反复补账都不会悄悄重生
        LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 10, 22))
        LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 10, 23))
        XCTAssertEqual(allTransactions().count, 0)
    }

    func testScheduleEditClearsSkipMarks() throws {
        // 删掉一期 → 结构编辑（改扣费日）保存 → skip 清空；新规则下的日子正常生成。
        let bill = makeBill(day: 1, start: date(2026, 10, 1))
        try context.save()
        LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 10, 22))
        LedgerStore.RecurringBills.deleteTransaction(allTransactions().first!, context: context)
        XCTAssertEqual(bill.skippedKeys?.count, 1)

        bill.rule = .monthly(10)
        LedgerStore.RecurringBills.applyScheduleEdit(bill, now: date(2026, 10, 22))
        XCTAssertNil(bill.skippedKeys)
        XCTAssertEqual(LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 10, 22)), 0,
                       "窗口已前移，改规则当天的 10/10 不回补")
        XCTAssertEqual(LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 11, 22)), 1)
        XCTAssertEqual(allTransactions().first?.recurringOccurrenceKey, "2026-11-10")
    }

    func testDeleteBillKeepsHistory() throws {
        let bill = makeBill(day: 10, start: date(2026, 10, 1))
        try context.save()
        LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 10, 22))
        let historyCount = allTransactions().count
        XCTAssertEqual(historyCount, 1)

        LedgerStore.RecurringBills.deleteBill(bill, context: context)
        let bills = (try? context.fetch(FetchDescriptor<RecurringBill>())) ?? []
        XCTAssertTrue(bills.isEmpty)
        XCTAssertEqual(allTransactions().count, historyCount, "历史交易保留")
        XCTAssertEqual(allTransactions().first?.recurringBillName, "房租", "凭冗余名仍可溯源")
    }

    // MARK: 多账单互不阻断

    func testMultipleBillsProcessIndependently() throws {
        makeBill(name: "房租", day: 1, start: date(2026, 10, 1))
        makeBill(name: "会员", day: 10, start: date(2026, 10, 1), amount: 1_500)
        try context.save()
        let created = LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 10, 22))
        XCTAssertEqual(created, 2)
        let names = allTransactions().compactMap(\.recurringBillName).sorted()
        XCTAssertEqual(names, ["会员", "房租"])
    }

    // MARK: Arena 复审轮补充（2026-10-22）

    /// 20 次连续触发只生成一笔（幂等；入口在主线程同步串行，见 processDueBills 注释）。
    func testTwentyConsecutiveTriggersGenerateExactlyOnce() throws {
        makeBill(day: 10, start: date(2026, 10, 1))
        try context.save()
        let now = date(2026, 10, 22)
        for _ in 0..<20 {
            LedgerStore.RecurringBills.processDueBills(context: context, now: now)
        }
        XCTAssertEqual(allTransactions().count, 1)
    }

    /// 备份恢复后触发补账不重复入账（Arena 点名测试 A）：模板 UUID / 发生日 key / 跳过标记随备份往返。
    func testBackupRestoreThenProcessIsIdempotent() throws {
        let bill = makeBill(day: 1, start: date(2026, 8, 1))
        try context.save()
        LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 10, 22))
        // 删掉 9 月那期，让跳过标记也进备份
        let september = allTransactions().first { $0.recurringOccurrenceKey == "2026-09-01" }!
        LedgerStore.RecurringBills.deleteTransaction(september, context: context)

        guard let url = BackupStore.export(transactions: allTransactions(), budgets: [],
                                           rules: [], accounts: [], recurringBills: [bill]),
              let data = try? Data(contentsOf: url),
              let backup = BackupStore.decode(data) else {
            return XCTFail("备份导出/解码失败")
        }

        // 全新容器恢复（模拟换机/重装）
        let freshContainer = try LedgerStore.makeInMemoryContainer()
        let freshContext = ModelContext(freshContainer)
        BackupStore.restore(backup, context: freshContext)
        let restored = (try? freshContext.fetch(FetchDescriptor<Transaction>())) ?? []
        XCTAssertEqual(restored.count, 2, "8/1 与 10/1 两笔恢复")

        // 恢复后触发补账：不得重复生成任何期（含被删的 9/1）
        let created = LedgerStore.RecurringBills.processDueBills(context: freshContext, now: date(2026, 11, 22))
        XCTAssertEqual(created, 1, "只补 11/1 新一期")
        let finalCount = (try? freshContext.fetchCount(FetchDescriptor<Transaction>())) ?? -1
        XCTAssertEqual(finalCount, 3)
        let keys = ((try? freshContext.fetch(FetchDescriptor<Transaction>())) ?? [])
            .compactMap(\.recurringOccurrenceKey).sorted()
        XCTAssertEqual(keys, ["2026-08-01", "2026-10-01", "2026-11-01"], "9/1 跳过标记随备份保留")
    }

    /// 金额修改后补记旧缺口：简单模式（方案 A）——所有未生成的期次按当前模板金额。
    func testAmountEditBeforeCatchUpAppliesNewAmountToGaps() throws {
        let bill = makeBill(day: 1, start: date(2026, 8, 1))
        try context.save()
        // 从未处理过；10/22 用户把 3000 改成 3200（只改金额不动窗口）
        bill.amountCents = 320_000
        try context.save()
        LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 10, 22))
        let amounts = allTransactions().map(\.amountCents)
        XCTAssertEqual(amounts, [320_000, 320_000, 320_000], "方案 A：缺口统一按当前模板金额")
    }

    /// 删除历史期 → 改周期结构 → 反复补账：被删的历史永不重生（Arena P0-1 回归测试）。
    func testDeletedHistoricalEntryNeverResurrectsAfterScheduleEdits() throws {
        let bill = makeBill(day: 1, start: date(2026, 8, 1))
        try context.save()
        LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 10, 22))
        let september = allTransactions().first { $0.recurringOccurrenceKey == "2026-09-01" }!
        LedgerStore.RecurringBills.deleteTransaction(september, context: context)

        // 结构编辑（清空 skip + 窗口前移），随后多次触发补账
        bill.rule = .monthly(5)
        LedgerStore.RecurringBills.applyScheduleEdit(bill, now: date(2026, 10, 22))
        try context.save()
        for day in 22...30 {
            LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 10, day))
        }
        LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 11, 22))
        let keys = allTransactions().compactMap(\.recurringOccurrenceKey).sorted()
        XCTAssertEqual(keys, ["2026-08-01", "2026-10-01", "2026-11-05"],
                       "窗口前移保证 9/1（及旧规则历史）不重生，新规则 11/5 正常生成")
    }

    // MARK: Arena 复审第 2 轮点名的两项核实

    /// 发生日 key 是创建时固化的期次身份，用户改交易日期不会让它漂移 → 不会重复入账。
    func testEditingTransactionDateKeepsOccurrenceKeyStable() throws {
        makeBill(day: 5, start: date(2026, 10, 1))
        try context.save()
        LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 10, 22))
        let txn = allTransactions().first!
        XCTAssertEqual(txn.recurringOccurrenceKey, "2026-10-05")

        // 用户把这笔自动账单的日期改成 10/6（编辑路径只动 transactionDate）
        txn.transactionDate = date(2026, 10, 6, hour: 12)
        try context.save()

        LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 10, 23))
        XCTAssertEqual(allTransactions().count, 1, "key 不随交易日期重算，10/5 不重复生成")
        XCTAssertEqual(allTransactions().first?.recurringOccurrenceKey, "2026-10-05")
    }

    /// 备份恢复到「已有同 UUID 数据」的库：按 UUID 合并更新而非重复插入（Arena 点名：非空库恢复）。
    func testRestoreIntoNonEmptyDatabaseMergesWithoutDuplicates() throws {
        let bill = makeBill(day: 1, start: date(2026, 8, 1))
        try context.save()
        LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 10, 22))
        let txns = allTransactions()
        XCTAssertEqual(txns.count, 3)

        guard let url = BackupStore.export(transactions: txns, budgets: [], rules: [],
                                           accounts: [], recurringBills: [bill]),
              let data = try? Data(contentsOf: url),
              let backup = BackupStore.decode(data) else {
            return XCTFail("备份导出/解码失败")
        }
        // 原库不动，同一备份连续恢复两次：按 uuid 合并 → 数量恒定
        BackupStore.restore(backup, context: context)
        BackupStore.restore(backup, context: context)
        let after = (try? context.fetch(FetchDescriptor<Transaction>())) ?? []
        XCTAssertEqual(after.count, 3, "同 UUID 合并更新，不产生重复交易")
        let keys = after.compactMap(\.recurringOccurrenceKey).sorted()
        XCTAssertEqual(keys, ["2026-08-01", "2026-09-01", "2026-10-01"])
        // 恢复后再触发补账也不重复
        XCTAssertEqual(LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 11, 22)), 1)
    }

    // MARK: 真机反馈修复（2026-10-22）：开始日期在未来的账单，「下次」不得早于开始日期

    /// 场景复现：扣费日每月 10 日、开始日期 2026-12-01、今天 10-22 →「下次」必须是 12-10（而非 11-10）。
    func testNextDisplayDateRespectsFutureStartDate() throws {
        let bill = makeBill(day: 10, start: date(2026, 12, 1), effective: date(2026, 10, 22))
        try context.save()
        let next = LedgerStore.RecurringBills.nextDisplayDate(of: bill, now: date(2026, 10, 22), calendar: cal)
        XCTAssertEqual(RecurringEngine.dayKey(next!, calendar: cal), "2026-12-10")

        // 引擎口径一致：12 月内首次实际入账同样在 12-10，且 11 月绝不入账
        XCTAssertEqual(LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 11, 30),
                                                                  calendar: cal), 0)
        XCTAssertEqual(LedgerStore.RecurringBills.processDueBills(context: context, now: date(2026, 12, 10),
                                                                  calendar: cal), 1)
    }

    /// 常规账单（开始日期在过去）行为不变：今天 10-22、每月 1 日 → 下次 11-01。
    func testNextDisplayDateNormalBillUnchanged() throws {
        let bill = makeBill(day: 1, start: date(2026, 8, 1), effective: date(2026, 8, 1))
        try context.save()
        let next = LedgerStore.RecurringBills.nextDisplayDate(of: bill, now: date(2026, 10, 22), calendar: cal)
        XCTAssertEqual(RecurringEngine.dayKey(next!, calendar: cal), "2026-11-01")
    }

    /// 结束日期早于下一期：不再有「下次」。
    func testNextDisplayDateNilAfterEndDate() throws {
        let bill = makeBill(day: 1, start: date(2026, 8, 1), effective: date(2026, 8, 1))
        bill.endDate = date(2026, 10, 15)
        try context.save()
        let next = LedgerStore.RecurringBills.nextDisplayDate(of: bill, now: date(2026, 10, 22), calendar: cal)
        XCTAssertNil(next)
    }
}
