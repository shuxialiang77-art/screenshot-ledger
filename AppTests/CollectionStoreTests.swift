import XCTest
@testable import Ledger
import LedgerCore
import SwiftData
import UIKit

/// 专项集合（Stage 30）：存储操作 + 备份 v10 + 旧备份兼容 + 孤儿引用防护 + CSV 集合列。
final class CollectionStoreTests: XCTestCase {

    private var container: ModelContainer!
    private var context: ModelContext!

    override func setUpWithError() throws {
        container = try LedgerStore.makeInMemoryContainer()
        context = ModelContext(container)
    }

    override func tearDownWithError() throws {
        container = nil
        context = nil
    }

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return c
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    private func insertExpense(_ cents: Int64, collection: UUID? = nil, excluded: Bool = false,
                               month: Int = 11, day: Int = 1) -> Transaction {
        let txn = Transaction(type: .expense, amountCents: cents, categoryName: "餐饮",
                              transactionDate: date(month, day), source: .manual,
                              excludeFromStats: excluded, collectionUUID: collection)
        context.insert(txn)
        return txn
    }

    private func allTransactions() -> [Transaction] {
        (try? context.fetch(FetchDescriptor<Transaction>())) ?? []
    }

    private func makeCollection(name: String = "火星演唱会") -> SpendingCollection {
        let collection = SpendingCollection(name: name, startDate: date(11, 20), endDate: date(11, 24),
                                            budgetCents: 250_000)
        context.insert(collection)
        try? context.save()
        return collection
    }

    private func entries() -> [LedgerEntry] { allTransactions().map(\.ledgerEntry) }

    // MARK: - 存储

    func testCreateTrimsNameNormalizesDatesAndRejectsInvalidInput() {
        var draft = CollectionDraft()
        draft.name = "  火星演唱会  "
        draft.hasStartDate = true
        draft.startDate = date(11, 20)
        draft.hasEndDate = true
        draft.endDate = date(11, 24)
        draft.hasBudget = true
        draft.budgetInput = MoneyInputState(nonNegativeCents: 250_000)
        let created = LedgerStore.Collections.create(draft, context: context)
        XCTAssertEqual(created?.name, "火星演唱会")
        XCTAssertEqual(created?.startDate, Calendar.current.startOfDay(for: date(11, 20)), "落库归到当天 0 点")
        XCTAssertEqual(created?.endDate, Calendar.current.startOfDay(for: date(11, 24)))
        XCTAssertEqual(created?.budgetCents, 250_000)
        XCTAssertEqual(LedgerStore.Collections.all(context: context).count, 1)

        var invalid = CollectionDraft()
        invalid.name = "   "
        XCTAssertNil(LedgerStore.Collections.create(invalid, context: context), "空名称不落库")
        var endBeforeStart = CollectionDraft()
        endBeforeStart.name = "写反了"
        endBeforeStart.hasStartDate = true
        endBeforeStart.startDate = date(11, 24)
        endBeforeStart.hasEndDate = true
        endBeforeStart.endDate = date(11, 20)
        XCTAssertNil(LedgerStore.Collections.create(endBeforeStart, context: context))
        XCTAssertEqual(LedgerStore.Collections.all(context: context).count, 1)
    }

    func testAssignMovesOnlyEligibleExpenses() {
        let collection = makeCollection()
        let eligible = insertExpense(15_800)
        let excluded = insertExpense(2_000, excluded: true)
        let income = Transaction(type: .income, amountCents: 900, categoryName: "退款",
                                 transactionDate: date(11, 2), source: .manual, isRefund: true)
        context.insert(income)
        let transfer = Transaction(type: .transfer, amountCents: 5_000, categoryName: nil,
                                   transactionDate: date(11, 3), source: .manual,
                                   accountName: "银行卡", toAccountName: "微信")
        context.insert(transfer)
        try? context.save()

        XCTAssertEqual(LedgerStore.Collections.assign([eligible, excluded, income, transfer],
                                                       to: collection.uuid, context: context),
                       .saved(moved: 1, skipped: 3))
        XCTAssertEqual(eligible.collectionUUID, collection.uuid)
        XCTAssertNil(excluded.collectionUUID, "不计入统计的账目不进任何集合")
        XCTAssertNil(income.collectionUUID)
        XCTAssertNil(transfer.collectionUUID)

        // 再归一次 = 幂等（已在目标里的原样跳过）
        XCTAssertEqual(LedgerStore.Collections.assign([eligible], to: collection.uuid, context: context),
                       .saved(moved: 0, skipped: 0))

        // 移回日常
        XCTAssertEqual(LedgerStore.Collections.assign([eligible, income], to: nil, context: context),
                       .saved(moved: 1, skipped: 1))
        XCTAssertNil(eligible.collectionUUID)
        XCTAssertEqual(LedgerStore.Collections.expenseCount(of: collection.uuid, context: context), 0)
    }

    func testAssignToDeletedCollectionFailsWithoutChanges() {
        let txn = insertExpense(1_000)
        try? context.save()
        XCTAssertEqual(LedgerStore.Collections.assign([txn], to: UUID(), context: context), .collectionMissing)
        XCTAssertNil(txn.collectionUUID, "目标专项不存在时不得写入孤儿引用")
    }

    func testDeleteCollectionKeepsTransactionsAndReturnsThemToDaily() {
        let collection = makeCollection()
        let first = insertExpense(15_800, collection: collection.uuid)
        let second = insertExpense(2_690, collection: collection.uuid)
        let third = insertExpense(1_990)
        try? context.save()
        XCTAssertEqual(LedgerStore.Collections.expenseCount(of: collection.uuid, context: context), 2)

        XCTAssertTrue(LedgerStore.Collections.delete(collection, context: context))
        XCTAssertEqual(LedgerStore.Collections.all(context: context).count, 0)
        XCTAssertEqual(Set(allTransactions().map(\.uuid)), Set([first.uuid, second.uuid, third.uuid]),
                       "账目一笔不删")
        XCTAssertTrue(allTransactions().allSatisfy { $0.collectionUUID == nil }, "账目回到日常")
        let split = LedgerAggregator.collectionMonthSplit(of: entries(), year: 2026, month: 11, calendar: calendar)
        XCTAssertEqual(split.daily.netCents, 15_800 + 2_690 + 1_990)
        XCTAssertEqual(split.specialCents, 0)
    }

    func testEditAndPinDoNotTouchAssignments() {
        let collection = makeCollection()
        let txn = insertExpense(15_800, collection: collection.uuid)
        try? context.save()

        var draft = CollectionDraft(editing: collection, calendar: calendar)
        XCTAssertEqual(draft.name, "火星演唱会", "编辑草稿由已有专项预填")
        XCTAssertTrue(draft.hasBudget)
        draft.name = "火星演唱会（改期）"
        draft.startDate = date(12, 31)
        draft.endDate = date(12, 31)
        draft.hasBudget = false
        XCTAssertTrue(LedgerStore.Collections.update(collection, with: draft, context: context))
        XCTAssertEqual(txn.collectionUUID, collection.uuid, "改日期不移动已归类的账目")
        XCTAssertNil(collection.budgetCents)
        XCTAssertEqual(CollectionMath.status(of: collection.record, now: date(12, 30, 9), calendar: calendar), .upcoming)

        XCTAssertTrue(LedgerStore.Collections.setPinned(collection, to: false, context: context))
        XCTAssertFalse(CollectionMath.isHomeVisible(collection.record), "手动「从首页收起」恒隐藏")
        XCTAssertEqual(txn.collectionUUID, collection.uuid)
        XCTAssertTrue(LedgerStore.Collections.setPinned(collection, to: nil, context: context))
        XCTAssertTrue(CollectionMath.isHomeVisible(collection.record), "无覆盖时恒显示（2026-11-27 起无日期自动收起）")
    }

    func testLedgerEntryCarriesCollectionOnlyForExpenses() {
        let id = UUID()
        let expense = insertExpense(1_000, collection: id)
        // 脏数据：收入带了集合引用（正常流程写不进来，投影必须自愈）
        let income = Transaction(type: .income, amountCents: 100, categoryName: "退款",
                                 transactionDate: date(11, 2), source: .manual, collectionUUID: id)
        context.insert(income)
        XCTAssertEqual(expense.ledgerEntry.collectionID, id)
        XCTAssertNil(income.ledgerEntry.collectionID)
    }

    // MARK: - 备份 v10

    private func export(_ collections: [SpendingCollection]) throws -> (url: URL, backup: BackupStore.Backup) {
        let url = try XCTUnwrap(BackupStore.export(transactions: allTransactions(), budgets: [], rules: [],
                                                   accounts: [], collections: collections))
        let backup = try XCTUnwrap(BackupStore.decode(try Data(contentsOf: url)))
        return (url, backup)
    }

    /// 读取导出文件 → 以字典形式改写 → 重新解码（构造 v9 形态 / 不完整的 v10 备份）。
    private func rewritten(_ url: URL, _ edit: (NSMutableDictionary) -> Void) throws -> BackupStore.Backup {
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        let root = NSMutableDictionary(dictionary: try XCTUnwrap(object as? [String: Any]))
        edit(root)
        return try XCTUnwrap(BackupStore.decode(try JSONSerialization.data(withJSONObject: root)))
    }

    /// 账目行换成可变副本（就地替换），改动能写回 root。
    private func transactionRows(_ root: NSMutableDictionary) -> [NSMutableDictionary] {
        let rows = (root["transactions"] as? [[String: Any]]) ?? []
        let mutable = rows.map { NSMutableDictionary(dictionary: $0) }
        root["transactions"] = mutable
        return mutable
    }

    /// 去掉每笔账目的 collectionUUID 键（= v9 及更早备份的真实形态）。
    private func stripAssignments(_ root: NSMutableDictionary) {
        for txn in transactionRows(root) { txn.removeObject(forKey: "collectionUUID") }
    }

    func testBackupV10RoundTripIncludesCollectionsAndAssignments() throws {
        let collection = makeCollection()
        collection.pinnedToHome = true   // v10 三态往返断言（Arena 复审 P1-6）
        let txn = insertExpense(15_800, collection: collection.uuid)
        insertExpense(1_990)
        try? context.save()

        let (url, backup) = try export([collection])
        XCTAssertEqual(backup.formatVersion, BackupStore.formatVersion)
        XCTAssertEqual(backup.formatVersion, BackupStore.formatVersion)
        XCTAssertEqual(backup.collections?.count, 1)
        XCTAssertEqual(backup.collections?.first?.budgetCents, 250_000)
        XCTAssertEqual(backup.collections?.first?.pinnedToHome, true, "pinnedToHome 三态必须进备份")
        XCTAssertEqual(backup.transactions.first { $0.uuid == txn.uuid }?.collectionUUID, collection.uuid)
        XCTAssertTrue(BackupStore.summary(of: backup).contains("专项 1 个"))

        let other = ModelContext(try LedgerStore.makeInMemoryContainer())
        let report = BackupStore.restoreReported(backup, context: other)
        XCTAssertEqual(report.inserted, 3, "1 个专项 + 2 笔账目")
        XCTAssertEqual(report.orphanedCollectionReferences, 0)
        let restoredCollection = try XCTUnwrap((try other.fetch(FetchDescriptor<SpendingCollection>())).first)
        let restoredTxn = try XCTUnwrap((try other.fetch(FetchDescriptor<Transaction>())).first { $0.uuid == txn.uuid })
        XCTAssertEqual(restoredTxn.collectionUUID, restoredCollection.uuid)
        XCTAssertEqual(restoredCollection.name, "火星演唱会")
        XCTAssertEqual(restoredCollection.pinnedToHome, true, "pinnedToHome 往返还原")
        // 覆盖三态：false 与 nil 同样往返（nil = 自动）
        collection.pinnedToHome = false
        let (url2, backup2) = try export([collection])
        XCTAssertEqual(try XCTUnwrap(backup2.collections?.first).pinnedToHome, false)
        BackupStore.restoreReported(backup2, context: context)
        XCTAssertEqual(collection.pinnedToHome, false)
        collection.pinnedToHome = nil
        let (_, backup3) = try export([collection])
        XCTAssertNil(try XCTUnwrap(backup3.collections?.first).pinnedToHome)
        BackupStore.restoreReported(backup3, context: context)
        XCTAssertNil(collection.pinnedToHome)
        _ = url2

        // 摘要不带专项时（空列表）不出现该段
        let empty = try rewritten(url) { root in root["collections"] = [] }
        XCTAssertFalse(BackupStore.summary(of: empty).contains("专项"))
    }

    func testV9BackupRestoreKeepsExistingAssignments() throws {
        let collection = makeCollection()
        let txn = insertExpense(15_800, collection: collection.uuid)
        try? context.save()
        let (url, _) = try export([collection])

        let v9 = try rewritten(url) { root in
            root["formatVersion"] = 9
            root.removeObject(forKey: "collections")
            stripAssignments(root)
        }
        XCTAssertEqual(v9.formatVersion, 9)
        XCTAssertNil(v9.collections)
        XCTAssertNil(v9.transactions.first?.collectionUUID)
        XCTAssertFalse(BackupStore.summary(of: v9).contains("专项"))

        let report = BackupStore.restoreReported(v9, context: context)
        XCTAssertEqual(report.orphanedCollectionReferences, 0)
        XCTAssertEqual(txn.collectionUUID, collection.uuid,
                       "v9 及更早的备份没有集合字段：恢复时保留本机现值，不抹成日常")
        XCTAssertEqual(LedgerStore.Collections.all(context: context).count, 1, "旧备份不动本机已有专项")
    }

    func testV10RestoreAppliesBackupAssignments() throws {
        let collection = makeCollection()
        let txn = insertExpense(15_800, collection: collection.uuid)
        try? context.save()
        let (url, backup) = try export([collection])

        // 本机改成日常 → 用 v10 备份恢复 → 归属随备份回来
        txn.collectionUUID = nil
        try? context.save()
        BackupStore.restore(backup, context: context)
        XCTAssertEqual(txn.collectionUUID, collection.uuid, "v10 备份里有归属：按备份覆盖")

        // 备份里是日常 → 本机在专项里 → 恢复后回到日常（v10 的 nil 是明确事实，不同于旧备份的缺键）
        let dailyBackup = try rewritten(url, stripAssignments)
        XCTAssertEqual(dailyBackup.formatVersion, BackupStore.formatVersion)
        XCTAssertEqual(dailyBackup.collections?.count, 1)
        XCTAssertNil(dailyBackup.transactions.first?.collectionUUID)
        XCTAssertEqual(txn.collectionUUID, collection.uuid)
        BackupStore.restore(dailyBackup, context: context)
        XCTAssertNil(txn.collectionUUID)
        XCTAssertEqual(LedgerStore.Collections.all(context: context).count, 1)
    }

    func testOrphanCollectionReferenceIsClearedAndReported() throws {
        let collection = makeCollection()
        let orphan = insertExpense(1_000)
        let kept = insertExpense(2_000, collection: collection.uuid)
        try? context.save()
        let (url, _) = try export([collection])

        // 不完整的 v10 备份：没有 collections 段，且有一笔账目引用了谁都不认识的专项
        let backup = try rewritten(url) { root in
            root.removeObject(forKey: "collections")
            for txn in transactionRows(root) where (txn["amountCents"] as? Int) == 1_000 {
                txn["collectionUUID"] = "DEADBEEF-0000-0000-0000-000000000000"
            }
        }
        let report = BackupStore.restoreReported(backup, context: context)
        XCTAssertEqual(report.orphanedCollectionReferences, 1, "无法解析的引用如实计数")
        XCTAssertNil(orphan.collectionUUID, "解析不到专项 → 归回日常，账目本身保留")
        XCTAssertEqual(kept.collectionUUID, collection.uuid, "备份里这笔仍指向本机已有的专项")
        XCTAssertEqual(allTransactions().count, 2)
    }

    func testCSVAppendsCollectionColumnAtEnd() throws {
        let collection = makeCollection(name: "含,逗号\"引号\"")
        insertExpense(1_000, collection: collection.uuid, month: 11, day: 1)
        insertExpense(2_000, month: 11, day: 2)
        context.insert(Transaction(type: .income, amountCents: 300, categoryName: "退款",
                                   transactionDate: date(11, 3), source: .manual))
        try? context.save()

        let url = try XCTUnwrap(CSVExporter.export(
            transactions: allTransactions(),
            collectionNames: [collection.uuid: collection.name]))
        let text = try XCTUnwrap(String(data: try Data(contentsOf: url), encoding: .utf8))
        let lines = text.components(separatedBy: "\r\n")
        XCTAssertEqual(lines[0].trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}")),
                       "日期,类型,金额,分类,账户,转账对方账户,商户,备注,来源,支付平台,集合",
                       "原 10 列位置不变，集合列追加在最后")
        XCTAssertTrue(lines[1].hasSuffix(",\"含,逗号\"\"引号\"\"\""), "专项名走既有转义规则")
        XCTAssertTrue(lines[2].hasSuffix(",日常开销"))
        XCTAssertTrue(lines[3].hasSuffix(","), "收入没有集合，最后一列为空")
        XCTAssertFalse(lines[3].contains("日常开销"))

        // 老调用方不传名称表：表头同样带集合列
        let legacy = try XCTUnwrap(CSVExporter.export(transactions: allTransactions()))
        let legacyText = try XCTUnwrap(String(data: Data(contentsOf: legacy), encoding: .utf8))
        XCTAssertTrue(legacyText.contains("支付平台,集合"))
        XCTAssertTrue(legacyText.contains("未知专项"), "名称表里查不到时如实标注，不冒充日常")
    }

    /// RestoreReport 语义：默认值 = 成功零改动（saveFailed=false）。
    func testRestoreReportDefaultsSignalSuccess() {
        let report = BackupStore.RestoreReport()
        XCTAssertFalse(report.saveFailed)
        XCTAssertEqual(report.inserted, 0)
    }

    /// 专项图标必须真实存在（视图不做兜底渲染）。
    func testSFSymbolsExistOnTargetSystem() {
        for name in SpendingCollection.symbolChoices + [SpendingCollection.defaultSymbol] {
            XCTAssertNotNil(UIImage(systemName: name), "SF Symbol 不存在: \(name)")
        }
    }
}
