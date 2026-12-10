import XCTest
@testable import Ledger
import LedgerCore
import SwiftData

/// Stage 41 覆盖核对服务级全链：解析 → 核对 → 补录 → 复跑缺失减少（幂等）；
/// 方向二「一行汇总」口径（账期内该平台支出、账本有而账单没有）。
/// 全部使用合成 CSV（结构仿微信导出），无真实账单。
@MainActor
final class ImportCoverageTests: XCTestCase {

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

    /// 合成微信格式 CSV（说明行 + 表头 + 数据行）。
    private func makeCSV(_ rows: [String]) -> Data {
        let header = "微信支付账单明细（合成测试样例）\n"
            + "交易时间,交易类型,交易对方,商品,收/支,金额(元),支付方式,当前状态,备注\n"
        return Data((header + rows.joined(separator: "\n") + "\n").utf8)
    }

    private let rowA = "2026-01-05 12:30:00,商户消费,瑞幸咖啡,拿铁,支出,15.90,零钱,支付成功,"
    private let rowB = "2026-01-06 18:40:00,商户消费,盒马,周末采购,支出,\"¥1,299.00\",零钱,支付成功,"
    private let rowC = "2026-01-07 09:15:00,微信红包,朋友,红包,收入,88.88,零钱,支付成功,生日快乐"

    private func reconcile(_ rows: [ImportService.EditableRow],
                           dismissed: Set<Int> = []) throws -> CoverageCheck.Report {
        try ImportService.reconcileFlagsAndCoverage(
            rows: rows, container: container, dismissedSourceIndices: dismissed).coverage
    }

    /// 全链：核对（候选+文件内重复分组）→ 只提交候选 → 复跑缺失清零。
    func testReconcileThenBackfillThenRerunShrinksMissing() async throws {
        let preview = try await ImportService.parseAndMark(
            data: makeCSV([rowA, rowB, rowC, rowA]), source: .wechat, container: container)
        XCTAssertEqual(preview.summary.rows.count, 4, "第 4 行是文件内重复，解析层不跳过")
        let rows = ImportService.editableRows(from: preview.summary)

        // 首次核对：空账本 → 3 行缺失候选 + 1 行文件内重复（覆盖组）
        let first = try reconcile(rows)
        XCTAssertEqual(first.missingCount, 3)
        XCTAssertEqual(first.coveredCount, 1, "文件内重复行归覆盖组，不抬高「补录 N 笔」")
        XCTAssertEqual(first.ledgerOnlyCount, 0, "空账本方向二为 0")

        // 只提交候选（ImportView 同口径）
        let candidates = first.missingLineIDs.sorted().map { rows[$0] }
        let outcome = try await ImportService.commit(rows: candidates, skippedCount: 0,
                                                     container: container)
        XCTAssertEqual(outcome.imported, 3)
        XCTAssertEqual(outcome.duplicates, 0, "文件内重复行不进提交集，commit 不再产生重复")

        // 复跑：缺失清零（幂等），全部归覆盖组
        let second = try reconcile(rows)
        XCTAssertEqual(second.missingCount, 0, "补录后复跑缺失数应相应减少")
        XCTAssertEqual(second.coveredCount, 4)
    }

    /// 方向二一行汇总：账期内该平台、账本有而账单没有的支出笔数。
    /// 手动账（无指纹列）按现场字段口径参与；收入/转账/他平台/不计收支/账期外不计入。
    func testLedgerOnlySummaryFiltersByTypePlatformPeriod() async throws {
        func insertManual(_ type: TxnType, cents: Int64, platform: PayPlatform,
                          at date: Date, excludeFromStats: Bool = false) {
            let txn = Transaction(type: type, amountCents: cents, categoryName: "其他",
                                  merchant: "现金小店", note: nil, transactionDate: date,
                                  source: .manual, platform: platform,
                                  excludeFromStats: excludeFromStats)
            context.insert(txn)
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        func date(_ m: Int, _ d: Int, _ h: Int, _ min: Int) -> Date {
            cal.date(from: DateComponents(year: 2026, month: m, day: d, hour: h, minute: min))!
        }
        // 账单只有 rowA（01-05 12:30）→ 账期 = 该行时刻的 min/max（单行账单账期极窄）
        let preview = try await ImportService.parseAndMark(
            data: makeCSV([rowA]), source: .wechat, container: container)
        let rows = ImportService.editableRows(from: preview.summary)

        insertManual(.expense, cents: 4200, platform: .wechat, at: date(1, 5, 12, 30))       // 计入
        insertManual(.expense, cents: 900, platform: .wechat, at: date(1, 5, 12, 30),
                     excludeFromStats: true)                                                  // 不计收支 → 不计入
        insertManual(.expense, cents: 500, platform: .alipay, at: date(1, 5, 12, 30))         // 他平台 → 不计入
        insertManual(.income, cents: 10000, platform: .wechat, at: date(1, 5, 12, 30))        // 收入 → 不计入
        insertManual(.transfer, cents: 20000, platform: .wechat, at: date(1, 5, 12, 30))      // 转账 → 不计入
        insertManual(.expense, cents: 800, platform: .wechat, at: date(2, 1, 9, 0))           // 账期外 → 不计入
        try context.save()

        let report = try reconcile(rows)
        XCTAssertEqual(report.coveredCount, 0)
        XCTAssertEqual(report.missingCount, 1)
        XCTAssertEqual(report.ledgerOnlyCount, 1, "方向二只数账期内该平台的未覆盖支出（不含不计收支）")
    }

    /// 会话内记忆：用户删除行的来源行号在复跑时不进候选。
    func testDismissedSourceIndicesExcludeCandidatesOnRerun() async throws {
        let preview = try await ImportService.parseAndMark(
            data: makeCSV([rowA, rowB, rowC]), source: .wechat, container: container)
        let rows = ImportService.editableRows(from: preview.summary)
        XCTAssertEqual(rows[0].sourceIndex, 0)

        // 用户删除了来源行 0（瑞幸）与 2（朋友）
        let report = try reconcile(rows, dismissed: [0, 2])
        XCTAssertEqual(report.missingCount, 1, "被删除的行不再进候选")
        XCTAssertFalse(report.missingLineIDs.contains(0))
        XCTAssertFalse(report.missingLineIDs.contains(2))
    }
}
