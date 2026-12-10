import XCTest
@testable import LedgerCore

/// 覆盖核对单测（docs/05 §2.4 验收清单）。
final class CoverageCheckTests: XCTestCase {

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return c
    }

    private func date(_ year: Int, _ month: Int, _ day: Int,
                      _ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        var comps = DateComponents()
        comps.year = year; comps.month = month; comps.day = day
        comps.hour = hour; comps.minute = minute; comps.second = second
        return calendar.date(from: comps)!
    }

    private func line(id: Int,
                      platform: PayPlatform = .wechat,
                      cents: Int64,
                      merchant: String? = "星巴克",
                      hash: String? = nil,
                      at d: Date,
                      typeDomain: TxnType = .expense) -> CoverageCheck.BillLine {
        CoverageCheck.BillLine(id: id, platform: platform, amountCents: cents,
                               merchant: merchant, contentHash: hash, date: d,
                               typeDomain: typeDomain)
    }

    private func entry(id: Int,
                       type: TxnType = .expense,
                       platform: PayPlatform = .wechat,
                       cents: Int64,
                       merchantKey: String? = "星巴克",
                       hash: String? = nil,
                       at d: Date,
                       excludeFromStats: Bool = false) -> CoverageCheck.LedgerEntry {
        CoverageCheck.LedgerEntry(id: id, type: type, platform: platform, amountCents: cents,
                                  merchantKey: merchantKey, contentHash: hash, date: d,
                                  excludeFromStats: excludeFromStats)
    }

    // MARK: 三层匹配

    /// 精确匹配：行内容哈希命中已导入账目（同一账单复跑场景）。
    func testExactContentHashMatch() {
        let report = CoverageCheck.check(
            billLines: [line(id: 0, cents: 3850, hash: "abc123", at: date(2026, 11, 1, 10, 0))],
            ledger: [entry(id: 0, cents: 999, hash: "other",
                           at: date(2026, 11, 1, 9, 0)),
                     entry(id: 1, cents: 999999, hash: "abc123",
                           at: date(2026, 11, 1, 10, 0))],
            billPlatform: .wechat)
        XCTAssertEqual(report.coveredLineIDs, [0])
        XCTAssertTrue(report.missingLineIDs.isEmpty)
    }

    /// 弱匹配：字段相等 + 时间差在容忍窗内（精确分钟指纹相等的超集）。
    func testWeakFingerprintMatch() {
        // 同一分钟（旧精确指纹语义）
        let sameMinute = CoverageCheck.check(
            billLines: [line(id: 0, cents: 3850, at: date(2026, 11, 1, 14, 32, 10))],
            ledger: [entry(id: 0, cents: 3850, at: date(2026, 11, 1, 14, 32, 40))],
            billPlatform: .wechat)
        XCTAssertEqual(sameMinute.coveredLineIDs, [0])
        // 相邻分钟跨桶（旧指纹会漏判，时间窗命中）
        let adjacentMinute = CoverageCheck.check(
            billLines: [line(id: 0, cents: 3850, at: date(2026, 11, 1, 14, 32, 59))],
            ledger: [entry(id: 0, cents: 3850, at: date(2026, 11, 1, 14, 33, 30))],
            billPlatform: .wechat)
        XCTAssertEqual(adjacentMinute.coveredLineIDs, [0])
        // 超窗不匹配
        let outsideWindow = CoverageCheck.check(
            billLines: [line(id: 0, cents: 3850, at: date(2026, 11, 1, 14, 32))],
            ledger: [entry(id: 0, cents: 3850, at: date(2026, 11, 1, 14, 40))],
            billPlatform: .wechat)
        XCTAssertEqual(outsideWindow.missingLineIDs, [0])
    }

    /// 现场指纹匹配：手动账（无内容哈希列）按 平台|金额|商户key|时间 字段比对命中。
    func testManualEntryFieldMatch() {
        let report = CoverageCheck.check(
            billLines: [line(id: 0, cents: 2500, merchant: "瑞幸咖啡(万象城店)",
                             at: date(2026, 11, 3, 8, 30))],
            ledger: [entry(id: 0, cents: 2500, merchantKey: Dedupe.merchantKey("瑞幸咖啡"),
                           at: date(2026, 11, 3, 8, 30))],
            billPlatform: .wechat)
        XCTAssertEqual(report.coveredLineIDs, [0])
    }

    /// 商户 key 归一化后匹配：括号分店内容不阻断覆盖判定。
    func testMerchantKeyNormalizationBridgesMatch() {
        let report = CoverageCheck.check(
            billLines: [line(id: 0, cents: 3500, merchant: "瑞幸咖啡",
                             at: date(2026, 11, 3, 8, 30))],
            ledger: [entry(id: 0, cents: 3500, merchantKey: "瑞幸咖啡",
                           at: date(2026, 11, 3, 8, 31))],
            billPlatform: .wechat)
        XCTAssertEqual(report.coveredLineIDs, [0])
    }

    /// 部分退款行（净额）对净额账目匹配；对按原额记的账目不匹配（保守列候选）。
    func testPartialRefundNetAmountMatch() {
        // 账单净额 74.41 vs 账本净额 74.41 → 覆盖
        let netMatch = CoverageCheck.check(
            billLines: [line(id: 0, cents: 7441, merchant: "美团平台商户",
                             at: date(2026, 11, 5, 12, 0))],
            ledger: [entry(id: 0, cents: 7441, merchantKey: "美团平台商户",
                           at: date(2026, 11, 5, 12, 0))],
            billPlatform: .wechat)
        XCTAssertEqual(netMatch.coveredLineIDs, [0])
        // 账本按原额 74.99 记（截图链路常见）→ 净额对不上，列候选由用户确认
        let fullAmountLedger = CoverageCheck.check(
            billLines: [line(id: 0, cents: 7441, merchant: "美团平台商户",
                             at: date(2026, 11, 5, 12, 0))],
            ledger: [entry(id: 0, cents: 7499, merchantKey: "美团平台商户",
                           at: date(2026, 11, 5, 12, 0))],
            billPlatform: .wechat)
        XCTAssertEqual(fullAmountLedger.missingLineIDs, [0])
    }

    /// 跨零点时间差容忍：23:58 的扣款与次日 00:02 的记录是同一笔。
    func testCrossMidnightTolerance() {
        let across = CoverageCheck.check(
            billLines: [line(id: 0, cents: 1200, merchant: "桶装水",
                             at: date(2026, 11, 30, 23, 58, 30))],
            ledger: [entry(id: 0, cents: 1200, merchantKey: "桶装水",
                           at: date(2026, 12, 1, 0, 2, 0))],
            billPlatform: .wechat)
        XCTAssertEqual(across.coveredLineIDs, [0])
        // 超窗（>5 分钟）跨零点不算
        let tooFar = CoverageCheck.check(
            billLines: [line(id: 0, cents: 1200, merchant: "桶装水",
                             at: date(2026, 11, 30, 23, 55))],
            ledger: [entry(id: 0, cents: 1200, merchantKey: "桶装水",
                           at: date(2026, 12, 1, 0, 6))],
            billPlatform: .wechat)
        XCTAssertEqual(tooFar.missingLineIDs, [0])
    }

    /// 字段不等不覆盖：金额、商户、平台任一不同都列候选。
    func testFieldMismatchStaysMissing() {
        let ledger = [entry(id: 0, cents: 5000, merchantKey: "盒马",
                            at: date(2026, 11, 6, 18, 0))]
        // 金额不同
        XCTAssertEqual(CoverageCheck.check(
            billLines: [line(id: 0, cents: 5001, merchant: "盒马", at: date(2026, 11, 6, 18, 0))],
            ledger: ledger, billPlatform: .wechat).missingLineIDs, [0])
        // 商户不同
        XCTAssertEqual(CoverageCheck.check(
            billLines: [line(id: 0, cents: 5000, merchant: "永辉", at: date(2026, 11, 6, 18, 0))],
            ledger: ledger, billPlatform: .wechat).missingLineIDs, [0])
        // 平台不同
        XCTAssertEqual(CoverageCheck.check(
            billLines: [line(id: 1, platform: .alipay, cents: 5000, merchant: "盒马",
                             at: date(2026, 11, 6, 18, 0))],
            ledger: ledger, billPlatform: .alipay).missingLineIDs, [1])
    }

    // MARK: 候选判定与会话记忆

    /// 缺失候选判定 + 会话内记忆（用户删过的行不再反复出现）。
    func testMissingCandidatesAndDismissedMemory() {
        let report = CoverageCheck.check(
            billLines: [line(id: 0, cents: 1000, at: date(2026, 11, 7, 9, 0)),
                        line(id: 1, cents: 2000, at: date(2026, 11, 7, 10, 0)),
                        line(id: 2, cents: 3000, at: date(2026, 11, 7, 11, 0))],
            ledger: [entry(id: 0, cents: 1000, merchantKey: "星巴克", at: date(2026, 11, 7, 9, 0))],
            billPlatform: .wechat)
        XCTAssertEqual(report.coveredLineIDs, [0])
        XCTAssertEqual(report.missingLineIDs, [1, 2])
        // 用户删除/跳过 id=1 后复跑：id=1 不再出现在候选里，id=2 保留
        let rerun = CoverageCheck.check(
            billLines: [line(id: 0, cents: 1000, at: date(2026, 11, 7, 9, 0)),
                        line(id: 1, cents: 2000, at: date(2026, 11, 7, 10, 0)),
                        line(id: 2, cents: 3000, at: date(2026, 11, 7, 11, 0))],
            ledger: [entry(id: 0, cents: 1000, merchantKey: "星巴克", at: date(2026, 11, 7, 9, 0))],
            billPlatform: .wechat,
            dismissedLineIDs: [1])
        XCTAssertEqual(rerun.missingLineIDs, [2])
        // 唯一账目已被行0匹配消费 → 方向二为 0（账期内该平台支出 1 − 已匹配 1）
        XCTAssertEqual(rerun.ledgerOnlyCount, 0)
    }

    /// 一条账目只被一行账单消费：账单内重复行的第二行仍列为候选（提交时文件内去重兜底）。
    func testOneEntryConsumedByOneLine() {
        let report = CoverageCheck.check(
            billLines: [line(id: 0, cents: 4500, at: date(2026, 11, 8, 12, 0)),
                        line(id: 1, cents: 4500, at: date(2026, 11, 8, 12, 0))],
            ledger: [entry(id: 0, cents: 4500, merchantKey: "星巴克",
                           at: date(2026, 11, 8, 12, 0))],
            billPlatform: .wechat)
        XCTAssertEqual(report.coveredLineIDs, [0])
        XCTAssertEqual(report.missingLineIDs, [1])
    }

    // MARK: 方向二汇总（用户拍板：单向补漏 + 一行汇总）

    func testLedgerOnlySummaryCount() {
        let start = date(2026, 11, 1, 0, 0)
        let end = date(2026, 11, 30, 23, 59)
        let billLines = [
            line(id: 0, cents: 1000, merchant: "星巴克", at: date(2026, 11, 2, 10, 0)),   // 覆盖
            line(id: 1, cents: 2000, merchant: "盒马", at: date(2026, 11, 3, 10, 0)),     // 覆盖
            line(id: 2, cents: 3000, merchant: "永辉", at: date(2026, 11, 4, 10, 0)),     // 缺失候选
        ]
        let ledger = [
            entry(id: 0, cents: 1000, merchantKey: "星巴克", at: date(2026, 11, 2, 10, 0)),  // 被行0匹配
            entry(id: 1, cents: 2000, merchantKey: "盒马", at: date(2026, 11, 3, 10, 0)),    // 被行1匹配
            entry(id: 2, cents: 1600, merchantKey: "菜市场", at: date(2026, 11, 4, 8, 0)),  // 账期内、账单没有 → 计入
            entry(id: 3, cents: 9900, merchantKey: "房租", at: date(2026, 11, 2, 10, 30)),  // 账期内、账单没有 → 计入
            // 以下四条都不该计入汇总：
            entry(id: 4, type: .income, cents: 500000, merchantKey: "工资", at: date(2026, 11, 10, 9, 0)), // 收入
            entry(id: 5, type: .transfer, cents: 20000, merchantKey: "理财", at: date(2026, 11, 11, 9, 0)), // 转账
            entry(id: 6, platform: .alipay, cents: 800, merchantKey: "公交", at: date(2026, 11, 12, 9, 0)), // 他平台
            entry(id: 7, cents: 4500, merchantKey: "电商", at: date(2026, 12, 15, 9, 0)),   // 账期外
            entry(id: 8, cents: 300, merchantKey: "零钱理财", at: date(2026, 11, 13, 9, 0),
                  excludeFromStats: true),                                                  // 不计收支
        ]
        let report = CoverageCheck.check(billLines: billLines, ledger: ledger,
                                         billPlatform: .wechat, timeTolerance: 60)
        XCTAssertEqual(report.coveredCount, 2)
        XCTAssertEqual(report.missingCount, 1)
        XCTAssertEqual(report.ledgerOnlyCount, 2)
        _ = (start, end) // 账期由账单行日期推导，此处仅示意
    }

    /// 文件内重复行（同内容哈希）**先匹配后折叠**（arena 复审采纳①）：
    /// 账本两笔真实同额交易时，第二行必须命中第二笔账目，而不是被折叠吞掉、把它错算进方向二。
    func testIntraFileDuplicateMatchesSecondEntryBeforeFolding() {
        let report = CoverageCheck.check(
            billLines: [line(id: 0, cents: 1590, hash: "h1", at: date(2026, 11, 9, 12, 30)),
                        line(id: 1, cents: 1590, hash: "h1", at: date(2026, 11, 9, 12, 30))],
            ledger: [entry(id: 0, cents: 1590, at: date(2026, 11, 9, 12, 30)),
                     entry(id: 1, cents: 1590, at: date(2026, 11, 9, 12, 31))],
            billPlatform: .wechat)
        XCTAssertEqual(report.coveredLineIDs, [0, 1], "两行各自命中两笔账目")
        XCTAssertEqual(report.missingLineIDs, [])
        XCTAssertEqual(report.ledgerOnlyCount, 0, "第二笔账目被行1消费，不得计入方向二")
        XCTAssertEqual(report.coveredMatchKinds[0], .fieldWindow, "账目未带哈希 → 字段+时间窗命中")
        XCTAssertEqual(report.coveredMatchKinds[1], .fieldWindow)
    }

    /// 无账目可匹配时文件内重复行才折叠：归覆盖组不进候选（commit 文件内去重必拦）。
    func testIntraFileDuplicateLineNotCandidate() {
        let report = CoverageCheck.check(
            billLines: [line(id: 0, cents: 1590, hash: "h1", at: date(2026, 11, 9, 12, 30)),
                        line(id: 1, cents: 1590, hash: "h1", at: date(2026, 11, 9, 12, 30))],
            ledger: [],
            billPlatform: .wechat)
        XCTAssertEqual(report.coveredLineIDs, [1])     // 第二行=文件内重复 → 覆盖组
        XCTAssertEqual(report.missingLineIDs, [0])     // 首行仍按缺失正常判定（账本为空）
        XCTAssertEqual(report.ledgerOnlyCount, 0)
        XCTAssertEqual(report.coveredMatchKinds[1], .intraFileDuplicate)
    }

    /// 匹配确定性（arena 复审采纳②）：同窗多账目取时间差最小者。
    /// 账目 A=11:59（距行 150s）、B=12:04（距行 120s），容忍窗 200s：
    /// 最近优先 → 行1 消费 B；行2（11:59:30）只能消费 A；若按数组顺序先消费 A，行2 将无账目可用。
    func testNearestTimeCandidateWins() {
        let report = CoverageCheck.check(
            billLines: [line(id: 0, cents: 1590, at: date(2026, 11, 9, 12, 2)),
                        line(id: 1, cents: 1590, at: date(2026, 11, 9, 11, 59, 30))],
            ledger: [entry(id: 0, cents: 1590, at: date(2026, 11, 9, 11, 59)),
                     entry(id: 1, cents: 1590, at: date(2026, 11, 9, 12, 4))],
            billPlatform: .wechat,
            timeTolerance: 200)
        XCTAssertEqual(report.coveredLineIDs, [0, 1])
        XCTAssertTrue(report.missingLineIDs.isEmpty, "最近优先选中 B 给行1，A 留给行2")
        XCTAssertEqual(report.coveredMatchKinds[0], .fieldWindow)
    }

    /// 收支方向进匹配键（arena 复审采纳④）：收入行不覆盖支出账目，转账行只对转账账目。
    func testTypeDomainSeparatesDirections() {
        let expenseEntry = entry(id: 0, type: .expense, cents: 8888,
                                 merchantKey: "朋友", at: date(2026, 11, 7, 9, 15))
        // 收入账单行 vs 支出账目：同平台同额同商户同时刻也不得覆盖
        let incomeLine = CoverageCheck.check(
            billLines: [line(id: 0, cents: 8888, merchant: "朋友",
                             at: date(2026, 11, 7, 9, 15), typeDomain: .income)],
            ledger: [expenseEntry], billPlatform: .wechat)
        XCTAssertEqual(incomeLine.missingLineIDs, [0])
        // 转账行只对转账账目
        let transferHit = CoverageCheck.check(
            billLines: [line(id: 0, cents: 10000, merchant: "自己",
                             at: date(2026, 11, 9, 20, 5), typeDomain: .transfer)],
            ledger: [entry(id: 0, type: .transfer, cents: 10000, merchantKey: "自己",
                           at: date(2026, 11, 9, 20, 5))],
            billPlatform: .wechat)
        XCTAssertEqual(transferHit.coveredLineIDs, [0])
        // 不计收支行（ignored）落在支出域，正常覆盖支出账目
        let ignoredHit = CoverageCheck.check(
            billLines: [line(id: 0, cents: 10000, merchant: "自己",
                             at: date(2026, 11, 9, 20, 5), typeDomain: .expense)],
            ledger: [entry(id: 0, type: .expense, cents: 10000, merchantKey: "自己",
                           at: date(2026, 11, 9, 20, 5), excludeFromStats: true)],
            billPlatform: .wechat)
        XCTAssertEqual(ignoredHit.coveredLineIDs, [0])
    }

    // MARK: 边界与幂等

    /// 空账单：三元全零，不崩溃。
    func testEmptyBill() {
        let report = CoverageCheck.check(billLines: [], ledger: [
            entry(id: 0, cents: 1000, merchantKey: "星巴克", at: date(2026, 11, 1, 9, 0)),
        ], billPlatform: .wechat)
        XCTAssertEqual(report, CoverageCheck.Report(coveredLineIDs: [], missingLineIDs: [],
                                                    ledgerOnlyCount: 0))
    }

    /// 空账本：全部列为缺失候选，方向二为 0。
    func testEmptyLedger() {
        let report = CoverageCheck.check(billLines: [
            line(id: 0, cents: 1000, at: date(2026, 11, 1, 9, 0)),
            line(id: 1, cents: 2000, at: date(2026, 11, 2, 9, 0)),
        ], ledger: [], billPlatform: .wechat)
        XCTAssertEqual(report.coveredCount, 0)
        XCTAssertEqual(report.missingCount, 2)
        XCTAssertEqual(report.ledgerOnlyCount, 0)
    }

    /// 幂等：补录后复跑，缺失数相应减少，方向二汇总同步收窄。
    func testIdempotentRerunAfterBackfill() {
        let billLines = [
            line(id: 0, cents: 1000, merchant: "星巴克", at: date(2026, 11, 2, 10, 0)),
            line(id: 1, cents: 2000, merchant: "盒马", at: date(2026, 11, 3, 10, 0)),
            line(id: 2, cents: 3000, merchant: "永辉", at: date(2026, 11, 4, 10, 0)),
        ]
        let ledgerBefore = [
            entry(id: 0, cents: 1000, merchantKey: "星巴克", at: date(2026, 11, 2, 10, 0)),
        ]
        let first = CoverageCheck.check(billLines: billLines, ledger: ledgerBefore,
                                        billPlatform: .wechat)
        XCTAssertEqual(first.coveredCount, 1)
        XCTAssertEqual(first.missingCount, 2)
        XCTAssertEqual(first.ledgerOnlyCount, 0)

        // 模拟补录行1落账（带内容哈希与字段，同 commit 口径）
        let ledgerAfter = ledgerBefore + [
            entry(id: 1, cents: 2000, merchantKey: "盒马", hash: "backfilled-1",
                  at: date(2026, 11, 3, 10, 0)),
        ]
        let second = CoverageCheck.check(billLines: billLines, ledger: ledgerAfter,
                                         billPlatform: .wechat)
        XCTAssertEqual(second.coveredCount, 2)
        XCTAssertEqual(second.missingCount, 1)
        XCTAssertEqual(second.ledgerOnlyCount, 0)
    }
}
