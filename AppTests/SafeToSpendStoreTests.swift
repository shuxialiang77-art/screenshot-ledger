import XCTest
@testable import Ledger
import LedgerCore
import SwiftData

/// Stage 44 安全可花：App 层持久化语义。
/// 三态标记（nil 推断 / true 手动计入 / false 手动旁路）——注意 false 不能归一化成 nil，
/// 「未手动标记」与「显式旁路」语义必须可区分；BackupStore v13（旧备份不触碰本机标记）。
@MainActor
final class SafeToSpendStoreTests: XCTestCase {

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

    private func makeIncome(mark: Bool?, category: String = "奖金", cents: Int64 = 800_000) -> Transaction {
        Transaction(type: .income, amountCents: cents, categoryName: category,
                    merchant: nil, note: nil,
                    transactionDate: Date(timeIntervalSince1970: 1_770_000_000),
                    source: .manual, accountName: "微信",
                    includeInSafeToSpend: mark)
    }

    // MARK: 模型层

    func testTriStatePreservedAndProjected() throws {
        let manualIn = makeIncome(mark: true)
        let manualOut = makeIncome(mark: false)
        let inferred = makeIncome(mark: nil, category: "工资")
        context.insert(manualIn)
        context.insert(manualOut)
        context.insert(inferred)
        try context.save()

        XCTAssertEqual(manualIn.includeInSafeToSpend, true)
        XCTAssertEqual(manualOut.includeInSafeToSpend, false, "显式旁路必须保持 false，不得归一化成 nil")
        XCTAssertNil(inferred.includeInSafeToSpend, "nil = 未手动标记（走分类推断）")

        let entries = [manualIn, manualOut, inferred].map(\.ledgerEntry)
        XCTAssertEqual(entries.map(\.safeToSpendMark), [true, false, nil], "投影带三态标记")
    }

    func testIncomeWithNilMarkInfersFromCategory() throws {
        // 推断链端到端：nil 标记 + 工资分类 → LedgerCore 判主线；奖金 → 旁路。
        let salary = makeIncome(mark: nil, category: "工资", cents: 1_200_000)
        let bonus = makeIncome(mark: nil, category: "奖金", cents: 800_000)
        let summary = SafeToSpend.summary(entries: [salary.ledgerEntry, bonus.ledgerEntry],
                                          bills: [], recordedKeys: [], payDay: 10,
                                          now: salary.transactionDate.addingTimeInterval(86_400),
                                          calendar: Calendar.current)
        XCTAssertEqual(summary?.incomeCents, 1_200_000, "工资推断计入")
        XCTAssertEqual(summary?.bypassIncomeCents, 800_000, "奖金推断旁路")
        let bonusOnly = SafeToSpend.summary(entries: [bonus.ledgerEntry], bills: [],
                                            recordedKeys: [], payDay: 10,
                                            now: bonus.transactionDate.addingTimeInterval(86_400),
                                            calendar: Calendar.current)
        XCTAssertEqual(bonusOnly?.incomeCents, 0, "奖金推断旁路")
        XCTAssertEqual(bonusOnly?.bypassIncomeCents, 800_000)
    }

    // MARK: BackupStore v13

    func testV13BackupRoundTripKeepsSafeToSpendMark() throws {
        let manualIn = makeIncome(mark: true)
        let manualOut = makeIncome(mark: false)
        let inferred = makeIncome(mark: nil)
        context.insert(manualIn)
        context.insert(manualOut)
        context.insert(inferred)
        try context.save()

        let all = (try? context.fetch(FetchDescriptor<Transaction>())) ?? []
        let url = try XCTUnwrap(BackupStore.export(transactions: all, budgets: [], rules: [], accounts: []))
        let backup = try XCTUnwrap(BackupStore.decode(try Data(contentsOf: url)))
        XCTAssertEqual(backup.formatVersion, BackupStore.formatVersion, "v13：安全可花标记进备份")
        XCTAssertEqual(backup.transactions.first { $0.uuid == manualIn.uuid }?.includeInSafeToSpend, true)
        XCTAssertEqual(backup.transactions.first { $0.uuid == manualOut.uuid }?.includeInSafeToSpend, false)
        XCTAssertNil(backup.transactions.first { $0.uuid == inferred.uuid }?.includeInSafeToSpend)

        let other = try LedgerStore.makeInMemoryContainer()
        let otherContext = ModelContext(other)
        BackupStore.restore(backup, context: otherContext)
        XCTAssertEqual(try XCTUnwrap(otherContext.fetchFirstIncome(uuid: manualIn.uuid)).includeInSafeToSpend, true)
        XCTAssertEqual(try XCTUnwrap(otherContext.fetchFirstIncome(uuid: manualOut.uuid)).includeInSafeToSpend, false)
        XCTAssertNil(try XCTUnwrap(otherContext.fetchFirstIncome(uuid: inferred.uuid)).includeInSafeToSpend)
    }

    func testV12BackupWithoutMarkKeepsLocalMark() throws {
        // v12 形态（无 includeInSafeToSpend 键）恢复到已有标记的库 → 本机现值保留，不抹掉标记。
        let manualOut = makeIncome(mark: false)
        let manualIn = makeIncome(mark: true)
        context.insert(manualOut)
        context.insert(manualIn)
        try context.save()

        let url = try XCTUnwrap(BackupStore.export(transactions: [manualOut, manualIn], budgets: [], rules: [], accounts: []))
        var backup = try XCTUnwrap(BackupStore.decode(try Data(contentsOf: url)))
        backup.formatVersion = 12
        for index in backup.transactions.indices { backup.transactions[index].includeInSafeToSpend = nil }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601   // BackupStore.decode 用 iso8601 解码日期

        let decoded = try XCTUnwrap(BackupStore.decode(encoder.encode(backup)), "v12 备份必须仍可解码")
        XCTAssertEqual(decoded.formatVersion, 12)
        for txn in decoded.transactions {
            XCTAssertNil(txn.includeInSafeToSpend, "降造后的 v12 备份不应携带 v13 键")
        }

        BackupStore.restore(decoded, context: context)
        try context.save()
        XCTAssertEqual(try XCTUnwrap(context.fetchFirstIncome(uuid: manualOut.uuid)).includeInSafeToSpend, false,
                       "旧备份恢复不得抹掉本机手动旁路标记")
        XCTAssertEqual(try XCTUnwrap(context.fetchFirstIncome(uuid: manualIn.uuid)).includeInSafeToSpend, true,
                       "旧备份恢复不得抹掉本机手动计入标记")
    }

    func testV12BackupIntoEmptyLedgerDefaultsToInference() throws {
        // v12 备份恢复到空库 → 新账目无标记（nil = 推断态）。
        let txn = makeIncome(mark: nil)
        context.insert(txn)
        try context.save()
        let url = try XCTUnwrap(BackupStore.export(transactions: [txn], budgets: [], rules: [], accounts: []))
        var backup = try XCTUnwrap(BackupStore.decode(try Data(contentsOf: url)))
        backup.formatVersion = 12
        for index in backup.transactions.indices { backup.transactions[index].includeInSafeToSpend = nil }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601

        let other = try LedgerStore.makeInMemoryContainer()
        let otherContext = ModelContext(other)
        BackupStore.restore(try XCTUnwrap(BackupStore.decode(encoder.encode(backup))), context: otherContext)
        XCTAssertNil(try XCTUnwrap(otherContext.fetchFirstIncome(uuid: txn.uuid)).includeInSafeToSpend)
    }
}

extension ModelContext {
    func fetchFirstIncome(uuid target: UUID) throws -> Transaction? {
        var descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.uuid == target })
        descriptor.fetchLimit = 1
        return try fetch(descriptor).first
    }
}
