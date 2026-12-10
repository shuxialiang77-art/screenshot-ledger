import XCTest
@testable import LedgerCore

/// 储蓄参考方案引擎测试（主计划轮）：硬筛 / 字典序排序 / 银行可信度优先 / 文案与确定性。
final class SavingsRecommenderTests: XCTestCase {

    private let monthly = Int64(500_000)   // 5000 元

    // MARK: 硬筛

    func testEligibleStrategiesByHorizon() {
        XCTAssertEqual(SavingsRecommender.eligibleStrategies(totalMonths: 1), [.demand])
        XCTAssertEqual(SavingsRecommender.eligibleStrategies(totalMonths: 11), [.demand])
        XCTAssertEqual(SavingsRecommender.eligibleStrategies(totalMonths: 12), [.demand, .monthlySlip1Y, .rollingLadder])
        XCTAssertEqual(SavingsRecommender.eligibleStrategies(totalMonths: 35), [.demand, .monthlySlip1Y, .rollingLadder])
        XCTAssertEqual(SavingsRecommender.eligibleStrategies(totalMonths: 36), SavingsStrategyKind.allCases)
        XCTAssertEqual(SavingsRecommender.eligibleStrategies(totalMonths: 600), SavingsStrategyKind.allCases)
    }

    // MARK: 银行排序：来源可信度 > 利率 > 固定序

    func testRankBanksPutsTrustedSourcesFirstAndEstimateLast() {
        let input = SavingsRecommendationInput(initialCents: 0, monthlyCents: monthly, totalMonths: 36)
        let ranked = SavingsRecommender.rankBanks(for: .threeYearLock, input: input)
        XCTAssertEqual(ranked.count, SavingsBank.allCases.count)
        // 其他银行参考档利率最高（3 年 1.75%）但来源为估算 → 必须最后
        XCTAssertEqual(ranked.last, .cityRural)
        // 浦发为公开报道口径 → 排在全部官网核验银行之后、估算档之前
        XCTAssertEqual(ranked[ranked.count - 2], .spdb)
        // 官网核验且利率最高的股份行（中信/兴业同率，固定序中信在前）排第一
        XCTAssertEqual(ranked.first, .citic)
        XCTAssertEqual(ranked[1], .cib)
    }

    // MARK: 推荐结果

    func testLongHorizonRecommendsYieldFirstThenLiquidityFirst() {
        let input = SavingsRecommendationInput(initialCents: 0, monthlyCents: monthly, totalMonths: 36)
        let result = SavingsRecommender.recommend(input)
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result[0].profile, .yieldFirst)
        XCTAssertEqual(result[0].strategy, .threeYearLock, "36 个月同口径下 3 年锁定利息最高")
        XCTAssertEqual(result[1].profile, .liquidityFirst)
        XCTAssertEqual(result[1].strategy, .monthlySlip1Y, "首笔到期最早且规划期后一年内可取用最多")
        // 流动性口径自洽：方案二在规划期结束后 1 年内可取用的本息应不少于方案一
        XCTAssertGreaterThanOrEqual(result[1].projection.nextYearAvailableCents,
                                    result[0].projection.nextYearAvailableCents)
        // 两方案共用同一银行；引擎选行不会选估算档
        XCTAssertEqual(result[0].bank, result[1].bank)
        XCTAssertNotEqual(result[0].bank, .cityRural)
        XCTAssertEqual(result[0].bank, .citic)
        // 同口径：方案一利息 ≥ 方案二
        XCTAssertGreaterThanOrEqual(result[0].projection.totalInterestCents, result[1].projection.totalInterestCents)
        // 文案含数字与银行名，不含误导性表达
        XCTAssertTrue(result[0].reason.contains("中信银行"))
        XCTAssertTrue(result[0].reason.contains("预计利息约"))
        for rec in result {
            for banned in ["最佳银行", "最赚钱", "保证收益", "绝对安全", "无风险"] {
                XCTAssertFalse(rec.reason.contains(banned) || rec.tradeoff.contains(banned), "文案含禁用词 \(banned)")
            }
        }
        // 引擎选了非国有大行 → 给出与工商银行的中性对比
        XCTAssertNotNil(result[0].bankAlternativeNote)
        XCTAssertTrue(result[0].bankAlternativeNote?.contains("工商银行") ?? false)
        XCTAssertTrue(result[0].bankAlternativeNote?.contains("利率不是唯一考量") ?? false)
    }

    func testMidHorizonExcludesThreeYearLockAndFallsBackToDemandAsSecond() {
        let input = SavingsRecommendationInput(initialCents: 0, monthlyCents: monthly, totalMonths: 24)
        let result = SavingsRecommender.recommend(input)
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result[0].strategy, .monthlySlip1Y)
        XCTAssertEqual(result[0].profile, .yieldFirst)
        // 阶梯滚存的 3 年滚存放不进 24 个月 → 期限匹配惩罚，不能仅因利息高排前
        XCTAssertFalse(result.contains { $0.strategy == .threeYearLock })
        XCTAssertFalse(result.contains { $0.strategy == .rollingLadder })
        XCTAssertEqual(result[1].strategy, .demand)
        XCTAssertEqual(result[1].profile, .alwaysAvailable)
        XCTAssertFalse(result[1].reason.contains("不到 1 年"))
    }

    func testShortHorizonOnlyDemand() {
        let input = SavingsRecommendationInput(initialCents: 1_000_000, monthlyCents: 0, totalMonths: 6)
        let result = SavingsRecommender.recommend(input)
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].strategy, .demand)
        XCTAssertEqual(result[0].profile, .alwaysAvailable)
        XCTAssertTrue(result[0].reason.contains("不到 1 年"))
        XCTAssertTrue(result[0].reason.contains("通知存款"))
        XCTAssertNil(result[0].bankAlternativeNote, "活期不做换行提示")
    }

    func testPreferredBankIsRespectedWithAlternativeNote() {
        let input = SavingsRecommendationInput(initialCents: 0, monthlyCents: monthly, totalMonths: 36,
                                               preferredBank: .icbc)
        let result = SavingsRecommender.recommend(input)
        XCTAssertEqual(result.count, 2)
        XCTAssertTrue(result.allSatisfy { $0.bank == .icbc })
        // 中信同口径利息更高 → 提示换行差额（差额 > 1 元）
        let note = result[0].bankAlternativeNote
        XCTAssertNotNil(note)
        XCTAssertTrue(note?.contains("中信银行") ?? false)
        XCTAssertTrue(note?.contains("多约") ?? false)
        XCTAssertTrue(note?.contains("实际以银行执行为准") ?? false)
    }

    func testPreferredTopBankHasNoAlternativeNote() {
        let input = SavingsRecommendationInput(initialCents: 0, monthlyCents: monthly, totalMonths: 36,
                                               preferredBank: .citic)
        let result = SavingsRecommender.recommend(input)
        XCTAssertNil(result[0].bankAlternativeNote, "已是排序第一的可信银行，不提换行")
    }

    func testEmptyInputsProduceNoRecommendations() {
        XCTAssertTrue(SavingsRecommender.recommend(
            SavingsRecommendationInput(initialCents: 0, monthlyCents: 0, totalMonths: 36)).isEmpty)
        XCTAssertTrue(SavingsRecommender.recommend(
            SavingsRecommendationInput(initialCents: 0, monthlyCents: monthly, totalMonths: 36,
                                       candidateBanks: [])).isEmpty)
    }

    func testDeterministicAndStable() {
        let input = SavingsRecommendationInput(initialCents: 2_000_000, monthlyCents: monthly, totalMonths: 60)
        let a = SavingsRecommender.recommend(input)
        let b = SavingsRecommender.recommend(input)
        XCTAssertEqual(a, b)
        // 候选银行子集变化不改变存法裁决（只影响银行）
        let subset = SavingsRecommendationInput(initialCents: 2_000_000, monthlyCents: monthly, totalMonths: 60,
                                                candidateBanks: [.icbc, .ccb])
        let c = SavingsRecommender.recommend(subset)
        XCTAssertEqual(c.map(\.strategy), a.map(\.strategy))
        XCTAssertEqual(c[0].bank, .icbc)
    }

    func testRecommendationProjectionMatchesComparisonSameCaliber() {
        // 推荐引擎的投影与策略对比表（同银行）必须是同一口径同一数字
        let input = SavingsRecommendationInput(initialCents: 0, monthlyCents: monthly, totalMonths: 36,
                                               preferredBank: .ccb)
        let result = SavingsRecommender.recommend(input)
        let comparison = SavingsStrategyComparison.run(initialCents: 0, monthlyCents: monthly,
                                                       totalMonths: 36, bank: .ccb)
        for rec in result {
            let entry = comparison.first { $0.strategy == rec.strategy }
            XCTAssertEqual(entry?.projection, rec.projection)
        }
    }

    func testSavingsInputMakeMatchesStrategySemantics() {
        let bank = SavingsBank.psbc
        let slip = SavingsInput.make(strategy: .monthlySlip1Y, bank: bank, initialCents: 0, monthlyCents: 100, totalMonths: 12)
        XCTAssertEqual(slip.newDepositRateBp, bank.rateBp(term: .y1))
        XCTAssertEqual(slip.rolloverRateBp, bank.rateBp(term: .y1))
        let ladder = SavingsInput.make(strategy: .rollingLadder, bank: bank, initialCents: 0, monthlyCents: 100, totalMonths: 12)
        XCTAssertEqual(ladder.newDepositRateBp, bank.rateBp(term: .y1))
        XCTAssertEqual(ladder.rolloverRateBp, bank.rateBp(term: .y3))
        let lock = SavingsInput.make(strategy: .threeYearLock, bank: bank, initialCents: 0, monthlyCents: 100, totalMonths: 12)
        XCTAssertEqual(lock.newDepositRateBp, bank.rateBp(term: .y3))
        let demand = SavingsInput.make(strategy: .demand, bank: bank, initialCents: 0, monthlyCents: 100, totalMonths: 12)
        XCTAssertEqual(demand.newDepositRateBp, 0)
        XCTAssertEqual(demand.demandRateBp, bank.demandRateBp)
    }

    func testHorizonText() {
        XCTAssertEqual(SavingsMath.horizonText(months: 6), "6 个月")
        XCTAssertEqual(SavingsMath.horizonText(months: 12), "1 年")
        XCTAssertEqual(SavingsMath.horizonText(months: 30), "2 年 6 个月")
    }

    /// 复审 R1：可信度门槛不隐藏收益差异——所选已是可信度最高银行时，
    /// 利息更高但来源可信度更低的银行要如实披露（公开报道/估算口径未纳入首选）。
    func testTrustGateDisclosesHigherInterestLowTrustBank() {
        // 工行（官网核验）与浦发（公开报道）同场：引擎选工行（可信度优先），
        // 但必须披露浦发同口径利息更高、来源未核验
        let input = SavingsRecommendationInput(initialCents: 0, monthlyCents: monthly, totalMonths: 36,
                                               candidateBanks: [.icbc, .spdb])
        let result = SavingsRecommender.recommend(input)
        XCTAssertEqual(result[0].bank, .icbc, "可信度门槛：官网核验银行排前")
        let note = result[0].bankAlternativeNote
        XCTAssertNotNil(note, "存在利息更高的公开报道口径银行时应披露")
        XCTAssertTrue(note?.contains("浦发银行") ?? false)
        XCTAssertTrue(note?.contains("未经") ?? false, "披露须说明数据未经官网核验")
        // 用户已选低可信银行、且可信银行利息并不更高时：不提示"换行"（没有更好的可信选择）
        let preferred = SavingsRecommendationInput(initialCents: 0, monthlyCents: monthly, totalMonths: 36,
                                                   preferredBank: .spdb, candidateBanks: [.icbc, .spdb])
        let preferredResult = SavingsRecommender.recommend(preferred)
        XCTAssertNil(preferredResult[0].bankAlternativeNote,
                     "自选银行已是候选中利息最高者时，无换行提示")
    }
}
