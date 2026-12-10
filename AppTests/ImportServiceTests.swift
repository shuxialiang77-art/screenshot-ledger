import XCTest
@testable import Ledger
import LedgerCore
import SwiftData

/// T7 账单导入落库：ImportService 解析→查重→提交（隔离 context，一次 save）。
/// 全部使用合成 CSV（结构仿微信导出），无真实账单。
@MainActor
final class ImportServiceTests: XCTestCase {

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

    /// 合成微信格式 CSV（说明行 + 表头 + 数据行），与 App/Fixtures/sample-wechat.csv 同构但独立。
    private func makeCSV(_ rows: [String]) -> Data {
        let header = "微信支付账单明细（合成测试样例）\n"
            + "交易时间,交易类型,交易对方,商品,收/支,金额(元),支付方式,当前状态,备注\n"
        return Data((header + rows.joined(separator: "\n") + "\n").utf8)
    }

    private let rowA = "2026-01-05 12:30:00,商户消费,瑞幸咖啡,拿铁,支出,15.90,零钱,支付成功,"
    private let rowB = "2026-01-06 18:40:00,微信红包,朋友,红包,收入,88.88,零钱,支付成功,生日快乐"

    func testParseMarkAndCommitImportsRows() async throws {
        let preview = try await ImportService.parseAndMark(
            data: makeCSV([rowA, rowB]), source: .wechat, container: container)
        XCTAssertEqual(preview.summary.rows.count, 2)
        XCTAssertEqual(preview.importableCount, 2, "空库无重复")
        XCTAssertFalse(preview.strongFlags.contains(true))
        XCTAssertFalse(preview.weakFlags.contains(true))

        let outcome = try await ImportService.commit(preview: preview, container: container)
        XCTAssertEqual(outcome.imported, 2)
        XCTAssertEqual(outcome.duplicates, 0)

        let txns = try context.fetch(FetchDescriptor<Transaction>())
        XCTAssertEqual(txns.count, 2)
        let expense = try XCTUnwrap(txns.first { $0.type == .expense })
        XCTAssertEqual(expense.amountCents, 1_590)
        XCTAssertEqual(expense.categoryName, "其他", "微信账单无分类列 → 兜底其他（分类映射按来源分类名）")
        XCTAssertEqual(expense.source, .imported)
        XCTAssertEqual(expense.accountName, "零钱")
        XCTAssertEqual(expense.platform, .wechat, "微信来源账单平台映射 wechat")
        let income = try XCTUnwrap(txns.first { $0.type == .income })
        XCTAssertEqual(income.amountCents, 8_888)
        XCTAssertEqual(income.categoryName, "其他", "同上；支付宝/钱迹有分类列的场景在 LedgerCore 分类映射测试覆盖")
    }

    func testSecondImportSkipsEverything() async throws {
        let preview1 = try await ImportService.parseAndMark(
            data: makeCSV([rowA, rowB]), source: .wechat, container: container)
        _ = try await ImportService.commit(preview: preview1, container: container)

        // 同一文件第二次导入：全部命中已存在 → 全跳过
        let preview2 = try await ImportService.parseAndMark(
            data: makeCSV([rowA, rowB]), source: .wechat, container: container)
        XCTAssertEqual(preview2.importableCount, 0, "重复导入应全部标记重复")
        let outcome2 = try await ImportService.commit(preview: preview2, container: container)
        XCTAssertEqual(outcome2.imported, 0)
        XCTAssertEqual(outcome2.duplicates, 2)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Transaction>()), 2, "库中不新增")
    }

    func testIntraFileDuplicateRowImportedOnce() async throws {
        // 同一文件内完全相同的两行 → 只插一笔
        let preview = try await ImportService.parseAndMark(
            data: makeCSV([rowA, rowA]), source: .wechat, container: container)
        XCTAssertEqual(preview.summary.rows.count, 2)
        XCTAssertTrue(preview.strongFlags.contains(true), "第二行应标记强重复（文件内哈希相同）")
        let outcome = try await ImportService.commit(preview: preview, container: container)
        XCTAssertEqual(outcome.imported, 1)
        XCTAssertEqual(outcome.duplicates, 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Transaction>()), 1)
    }

    func testCommitRechecksAgainstFreshDuplicates() async throws {
        // 预览后库里被插入了相同账目（用户恰好手动记了同一笔）→ 提交阶段重查跳过
        let preview = try await ImportService.parseAndMark(
            data: makeCSV([rowA]), source: .wechat, container: container)
        XCTAssertEqual(preview.importableCount, 1)
        // 预览与提交之间：用相同口径插一条"手工账"
        let manual = Transaction(type: .expense, amountCents: 1_590, categoryName: "餐饮",
                                 merchant: "瑞幸咖啡", transactionDate: BillImporter.fixedCalendar
                                     .date(from: DateComponents(year: 2026, month: 1, day: 5, hour: 12, minute: 30))!,
                                 source: .manual, platform: .wechat)
        context.insert(manual)
        try context.save()

        let outcome = try await ImportService.commit(preview: preview, container: container)
        XCTAssertEqual(outcome.imported, 0, "提交阶段重查应识别弱指纹命中")
        XCTAssertEqual(outcome.duplicates, 1)
    }

    func testTransferAndIgnoredKindMapping() async throws {
        let transferRow = "2026-01-10 10:00:00,转账,理财,银行卡,零钱理财,5000.00,零钱,支付成功,"
        let ignoredRow = "2026-01-11 10:00:00,转账,自己,垫付,不计收支,100.00,零钱,支付成功,"
        // 钱迹来源才有转账语义；微信不计收支行走 ignored
        let qianjiCSV = "时间,类型,分类,账户1,账户2,金额,币种,备注\n"
            + "2026-01-10 10:00:00,转账,理财,银行卡,零钱理财,5000.00,CNY,\n"
        let preview1 = try await ImportService.parseAndMark(
            data: Data(qianjiCSV.utf8), source: .qianji, container: container)
        XCTAssertEqual(preview1.summary.rows[0].kind, .transfer)
        _ = try await ImportService.commit(preview: preview1, container: container)
        let transfer = try XCTUnwrap(try context.fetch(FetchDescriptor<Transaction>()).first)
        XCTAssertEqual(transfer.type, .transfer)
        XCTAssertEqual(transfer.accountName, "银行卡")
        XCTAssertEqual(transfer.toAccountName, "零钱理财")
        XCTAssertNil(transfer.categoryName, "转账无分类")

        let preview2 = try await ImportService.parseAndMark(
            data: makeCSV([ignoredRow]), source: .wechat, container: container)
        XCTAssertEqual(preview2.summary.rows[0].kind, .ignored)
        _ = try await ImportService.commit(preview: preview2, container: container)
        let ignored = try XCTUnwrap(try context.fetch(FetchDescriptor<Transaction>())
            .first { $0.isExcludedFromStats })
        XCTAssertEqual(ignored.type, .expense, "不计收支落库为支出方向 + 不计入统计")
        XCTAssertTrue(ignored.isExcludedFromStats)
    }

    func testRestoredBackupPreservesImportedRecord() async throws {
        let preview = try await ImportService.parseAndMark(
            data: makeCSV([rowA]), source: .wechat, container: container)
        _ = try await ImportService.commit(preview: preview, container: container)

        // 备份导出 → 恢复到新库：导入记录（含查重指纹）完整保留（换手机不丢账的落库前提）
        let txns = try context.fetch(FetchDescriptor<Transaction>())
        let url = BackupStore.export(transactions: txns, budgets: [], rules: [], accounts: [])
        let backup = try XCTUnwrap(BackupStore.decode(Data(contentsOf: url!)))
        let fresh = try LedgerStore.makeInMemoryContainer()
        let freshContext = ModelContext(fresh)
        BackupStore.restore(backup, context: freshContext)
        let restored = try freshContext.fetch(FetchDescriptor<Transaction>())
        XCTAssertEqual(restored.count, 1)
        XCTAssertEqual(restored[0].contentHash, txns[0].contentHash, "恢复后查重指纹一致 → 再次导入不会重复")
        XCTAssertEqual(restored[0].source, .imported)
    }

    // MARK: 微信 xlsx（官方导出格式，zip + 串行日期）

    func testImportWechatXlsxFixtureEndToEnd() async throws {
        // App/Fixtures/sample-wechat-xlsx.xlsx：合成样例（4 数据行 = 3 可导入 + 1 退款跳过），
        // zip 由系统工具真实 deflate 压缩，覆盖 App 侧全链路（解析→查重→落库）
        let url = try XCTUnwrap(Bundle.main.url(forResource: "sample-wechat-xlsx", withExtension: "xlsx"),
                                "xlsx fixture 未打包进 App bundle")
        let data = try Data(contentsOf: url)
        let preview = try await ImportService.parseAndMark(
            data: data, source: .wechat, container: container)
        XCTAssertEqual(preview.summary.rows.count, 3, "退款行解析阶段跳过")
        XCTAssertEqual(preview.summary.skipped.count, 1)
        XCTAssertEqual(preview.importableCount, 3)

        let outcome = try await ImportService.commit(preview: preview, container: container)
        XCTAssertEqual(outcome.imported, 3)
        XCTAssertEqual(outcome.duplicates, 0)

        let txns = try context.fetch(FetchDescriptor<Transaction>())
        XCTAssertEqual(txns.count, 3)
        let income = try XCTUnwrap(txns.first { $0.type == .income })
        XCTAssertEqual(income.amountCents, 8_888, "88.88 元 → 8888 分（数值单元格）")
        XCTAssertEqual(income.categoryName, "其他")
        XCTAssertEqual(income.platform, .wechat)
        XCTAssertEqual(income.source, .imported)
        let expense = try XCTUnwrap(txns.first { $0.type == .expense })
        XCTAssertEqual(Set(txns.filter { $0.type == .expense }.map(\.amountCents)), [1_290, 8_880],
                       "两笔支出 12.9 + 88.8 元（fetch 无排序，不依赖返回顺序）")
        XCTAssertNotNil(expense.contentHash, "落库必须带行哈希（查重口径）")

        // 同文件二次导入全部判重
        let preview2 = try await ImportService.parseAndMark(
            data: data, source: .wechat, container: container)
        XCTAssertEqual(preview2.importableCount, 0)
    }

    // MARK: 预览行编辑（Stage 28：解析错误的兜底——编辑/添加/删除）

    func testEditableRowEditRecomputeAndCommit() async throws {
        let preview = try await ImportService.parseAndMark(
            data: makeCSV([rowA]), source: .wechat, container: container)
        var rows = ImportService.editableRows(from: preview.summary)
        XCTAssertEqual(rows.count, 1)

        // 编辑金额（15.90 → 20.00）：内容哈希随之变化，重算后非重复，落库按编辑后金额
        rows[0].amountCents = 2_000
        let flags = try ImportService.recomputeFlags(rows: rows, container: container)
        XCTAssertFalse(flags.strong[0] || flags.weak[0], "编辑后金额与库内不同 → 非重复")

        let outcome = try await ImportService.commit(
            rows: rows, skippedCount: preview.summary.skipped.count, container: container)
        XCTAssertEqual(outcome.imported, 1)
        let txn = try XCTUnwrap(try context.fetch(FetchDescriptor<Transaction>()).first)
        XCTAssertEqual(txn.amountCents, 2_000, "落库按编辑后的金额")
    }

    func testEditableRowAddAndDelete() async throws {
        let preview = try await ImportService.parseAndMark(
            data: makeCSV([rowA]), source: .wechat, container: container)
        var rows = ImportService.editableRows(from: preview.summary)

        // 删除解析行 + 手动补一笔（兜底路径）：只有手动行落库
        rows.removeAll()
        var added = ImportService.newEditableRow(
            source: .wechat,
            date: BillImporter.fixedCalendar.date(from: DateComponents(year: 2026, month: 1, day: 9, hour: 8))!)
        added.amountCents = 3_300
        added.merchant = "手动补记"
        added.categoryOverride = "餐饮"
        rows.append(added)

        let outcome = try await ImportService.commit(
            rows: rows, skippedCount: preview.summary.skipped.count, container: container)
        XCTAssertEqual(outcome.imported, 1)
        let txn = try XCTUnwrap(try context.fetch(FetchDescriptor<Transaction>()).first)
        XCTAssertEqual(txn.merchant, "手动补记")
        XCTAssertEqual(txn.categoryName, "餐饮", "手选分类优先于自动映射")
        XCTAssertEqual(txn.platform, .wechat)
        XCTAssertEqual(txn.source, .imported)
        XCTAssertEqual(txn.amountCents, 3_300)
    }

    func testEditableRowEditChangesDuplicateVerdict() async throws {
        // 先落一笔；同文件再解析 → 强重复；把日期改 1 分钟后 → 不再重复（哈希/指纹都变）
        let preview1 = try await ImportService.parseAndMark(
            data: makeCSV([rowA]), source: .wechat, container: container)
        _ = try await ImportService.commit(
            rows: ImportService.editableRows(from: preview1.summary), skippedCount: 0, container: container)

        let preview2 = try await ImportService.parseAndMark(
            data: makeCSV([rowA]), source: .wechat, container: container)
        var rows = ImportService.editableRows(from: preview2.summary)
        let flagsSame = try ImportService.recomputeFlags(rows: rows, container: container)
        XCTAssertTrue(flagsSame.strong[0], "未编辑时与库内相同 → 强重复")

        rows[0].date = BillImporter.fixedCalendar.date(
            from: DateComponents(year: 2026, month: 1, day: 5, hour: 12, minute: 31))!
        let flagsEdited = try ImportService.recomputeFlags(rows: rows, container: container)
        XCTAssertFalse(flagsEdited.strong[0] || flagsEdited.weak[0], "编辑时间后不再判重")
    }

    func testCommitPreviewWrapperMatchesRowsCommit() async throws {
        // 旧入口 commit(preview:) 与新 commit(rows:) 落库结果一致（兼容包装不丢语义）
        let preview = try await ImportService.parseAndMark(
            data: makeCSV([rowA, rowB]), source: .wechat, container: container)
        let outcome = try await ImportService.commit(preview: preview, container: container)
        XCTAssertEqual(outcome.imported, 2)
        XCTAssertEqual(outcome.parseSkipped, 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Transaction>()), 2)
    }
}
