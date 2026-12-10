import XCTest
@testable import Ledger
import LedgerCore
import SwiftData

/// Stage 43 大额支出不进预算：App 层持久化与恢复语义。
/// 模型新增可选列（轻量迁移安全）+ BackupStore v12（旧备份不触碰本机标记）+ 导入落库链路。
@MainActor
final class BudgetExclusionTests: XCTestCase {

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

    private func makeTxn(cents: Int64 = 1_288_000, flagged: Bool) -> Transaction {
        Transaction(type: .expense, amountCents: cents, categoryName: "购物",
                    merchant: "苏宁易购", note: "冰箱洗衣机",
                    transactionDate: Date(timeIntervalSince1970: 1_770_000_000),
                    source: .manual, excludeFromBudget: flagged,
                    accountName: "微信")
    }

    // MARK: 模型层

    func testNilNormalizationAndLedgerEntryProjection() throws {
        let flagged = makeTxn(flagged: true)
        let plain = makeTxn(flagged: false)
        context.insert(flagged)
        context.insert(plain)
        try context.save()

        XCTAssertTrue(flagged.isExcludedFromBudget)
        XCTAssertEqual(flagged.excludeFromBudget, true, "true 存 true")
        XCTAssertFalse(plain.isExcludedFromBudget)
        XCTAssertNil(plain.excludeFromBudget, "false 归一化存 nil，避免无谓非默认值")

        let entries = [flagged, plain].map(\.ledgerEntry)
        XCTAssertEqual(entries.map(\.excludeFromBudget), [true, false], "投影带预算豁免口径")
    }

    // MARK: BackupStore v12

    func testV12BackupRoundTripKeepsBudgetExclusion() throws {
        let flagged = makeTxn(flagged: true)
        let plain = makeTxn(flagged: false)
        context.insert(flagged)
        context.insert(plain)
        try context.save()

        let all = (try? context.fetch(FetchDescriptor<Transaction>())) ?? []
        let url = try XCTUnwrap(BackupStore.export(transactions: all, budgets: [], rules: [], accounts: []))
        let backup = try XCTUnwrap(BackupStore.decode(try Data(contentsOf: url)))
        XCTAssertEqual(backup.formatVersion, BackupStore.formatVersion, "v13：大额标记与安全可花标记都在备份里")
        XCTAssertEqual(backup.transactions.first { $0.uuid == flagged.uuid }?.excludeFromBudget, true)
        XCTAssertNil(backup.transactions.first { $0.uuid == plain.uuid }?.excludeFromBudget)

        let other = try LedgerStore.makeInMemoryContainer()
        let otherContext = ModelContext(other)
        BackupStore.restore(backup, context: otherContext)
        let restored = try XCTUnwrap(otherContext.fetchFirstTransaction(uuid: flagged.uuid))
        XCTAssertTrue(restored.isExcludedFromBudget, "恢复后标记保留")
        XCTAssertFalse(try XCTUnwrap(otherContext.fetchFirstTransaction(uuid: plain.uuid)).isExcludedFromBudget)
    }

    func testV11BackupWithoutBudgetKeyKeepsLocalFlag() throws {
        // v11 形态（无 excludeFromBudget 键）恢复到已有标记的库 → 本机现值保留，不抹掉标记。
        let flagged = makeTxn(flagged: true)
        context.insert(flagged)
        try context.save()

        let url = try XCTUnwrap(BackupStore.export(transactions: [flagged], budgets: [], rules: [], accounts: []))
        var backup = try XCTUnwrap(BackupStore.decode(try Data(contentsOf: url)))
        // 降造 v11：版本号回退 + 抹掉 v12 键（JSON 里本就没有该键）
        backup.formatVersion = 11
        for index in backup.transactions.indices { backup.transactions[index].excludeFromBudget = nil }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601   // BackupStore.decode 用 iso8601 解码日期
        let v11JSON = try encoder.encode(backup)

        let decoded = try XCTUnwrap(BackupStore.decode(v11JSON), "v11 备份必须仍可解码")
        XCTAssertEqual(decoded.formatVersion, 11)
        XCTAssertNil(decoded.transactions.first?.excludeFromBudget)

        BackupStore.restore(decoded, context: context)
        try context.save()
        let after = try XCTUnwrap(context.fetchFirstTransaction(uuid: flagged.uuid))
        XCTAssertTrue(after.isExcludedFromBudget, "旧备份恢复不得抹掉本机大额标记（同 v10 collectionUUID 惯例）")
    }

    func testV11BackupIntoEmptyLedgerDefaultsUnflagged() throws {
        // v11 备份恢复到空库 → 新账目无标记（解码 nil = false）。
        let txn = makeTxn(flagged: false)
        context.insert(txn)
        try context.save()
        let url = try XCTUnwrap(BackupStore.export(transactions: [txn], budgets: [], rules: [], accounts: []))
        var backup = try XCTUnwrap(BackupStore.decode(try Data(contentsOf: url)))
        backup.formatVersion = 11
        for index in backup.transactions.indices { backup.transactions[index].excludeFromBudget = nil }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601

        let other = try LedgerStore.makeInMemoryContainer()
        let otherContext = ModelContext(other)
        BackupStore.restore(try XCTUnwrap(BackupStore.decode(encoder.encode(backup))), context: otherContext)
        let restored = try XCTUnwrap(otherContext.fetchFirstTransaction(uuid: txn.uuid))
        XCTAssertFalse(restored.isExcludedFromBudget)
    }

    // MARK: 导入落库

    func testImportCommitPersistsBudgetExclusion() async throws {
        var row = ImportService.EditableRow(
            id: UUID(), sourceIndex: nil, kind: .expense, amountCents: 1_288_000,
            date: Date(timeIntervalSince1970: 1_770_000_000), merchant: "苏宁易购",
            item: nil, note: "冰箱洗衣机", accountName: nil, toAccountName: nil,
            sourceCategoryName: nil, categoryOverride: "购物",
            source: .wechat, physicalLine: 0)
        row.excludeFromBudget = true

        let outcome = try await ImportService.commit(rows: [row], skippedCount: 0, container: container)
        XCTAssertEqual(outcome.imported, 1)
        let txn = try XCTUnwrap(context.fetchFirstTransaction(merchant: "苏宁易购"))
        XCTAssertTrue(txn.isExcludedFromBudget, "导入编辑页勾选的大额标记落库")
    }

    func testImportIncomeRowIgnoresBudgetExclusion() async throws {
        var row = ImportService.EditableRow(
            id: UUID(), sourceIndex: nil, kind: .income, amountCents: 88_00,
            date: Date(timeIntervalSince1970: 1_770_000_000), merchant: "退款",
            item: nil, note: nil, accountName: nil, toAccountName: nil,
            sourceCategoryName: nil, categoryOverride: nil,
            source: .wechat, physicalLine: 0)
        row.excludeFromBudget = true   // 脏数据：收入行不该生效

        _ = try await ImportService.commit(rows: [row], skippedCount: 0, container: container)
        let txn = try XCTUnwrap(context.fetchFirstTransaction(merchant: "退款"))
        XCTAssertFalse(txn.isExcludedFromBudget, "收入无预算语义，标记不落库")
    }
}

extension ModelContext {
    func fetchFirstTransaction(uuid target: UUID) throws -> Transaction? {
        var descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.uuid == target })
        descriptor.fetchLimit = 1
        return try fetch(descriptor).first
    }

    func fetchFirstTransaction(merchant target: String) throws -> Transaction? {
        var descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.merchant == target })
        descriptor.fetchLimit = 1
        return try fetch(descriptor).first
    }
}
