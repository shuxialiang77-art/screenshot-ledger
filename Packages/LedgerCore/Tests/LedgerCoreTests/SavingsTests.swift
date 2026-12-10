import XCTest
@testable import LedgerCore

/// 储蓄规划引擎测试（Stage 18）。期望值全部按公式手算：
/// 利息（分）= 本金 × 年利率bp × 月数 / 120000，half-up；
/// 投影口径：总资产 = 活期桶 + 未到期存单本金 + 未到期存单应计利息。
final class SavingsTests: XCTestCase {

    /// 公历 + 北京时间（与 App 的 RecurringCalendar 同口径）。
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        // 零点：引擎的到期日是自然日语义（无时刻分量）
        components.hour = 0
        return calendar.date(from: components)!
    }

    /// 月存 5000 元 = 500_000 分。
    private let monthly = Int64(500_000)

    // MARK: - 利息数学

    func testInterestBasic() {
        // 5 万元 × 1.25% × 3 年 = 1875.00 元 = 187_500 分
        XCTAssertEqual(SavingsMath.interest(principalCents: 5_000_000, annualRateBp: 125, months: 36), 187_500)
        // 5000 元 × 0.95% × 1 年 = 47.50 元 = 4750 分
        XCTAssertEqual(SavingsMath.interest(principalCents: 500_000, annualRateBp: 95, months: 12), 4_750)
    }

    func testInterestRoundsHalfUp() {
        // 10 元 × 0.60% × 1 月 = 0.5 分 → 进位到 1 分
        XCTAssertEqual(SavingsMath.interest(principalCents: 1_000, annualRateBp: 60, months: 1), 1)
        // 10 元 × 0.59% × 1 月 = 0.4916 分 → 0 分
        XCTAssertEqual(SavingsMath.interest(principalCents: 1_000, annualRateBp: 59, months: 1), 0)
        // 恰好整除不进位：5000 元 × 0.95% × 12 月 = 4750.0 分
        XCTAssertEqual(SavingsMath.interest(principalCents: 500_000, annualRateBp: 95, months: 12), 4_750)
    }

    func testInterestZeroInputs() {
        XCTAssertEqual(SavingsMath.interest(principalCents: 0, annualRateBp: 95, months: 12), 0)
        XCTAssertEqual(SavingsMath.interest(principalCents: 500_000, annualRateBp: 0, months: 12), 0)
        XCTAssertEqual(SavingsMath.interest(principalCents: 500_000, annualRateBp: 95, months: 0), 0)
        XCTAssertEqual(SavingsMath.interest(principalCents: -1, annualRateBp: 95, months: 12), 0)
    }

    func testInterestOverflowClamps() {
        XCTAssertEqual(SavingsMath.interest(principalCents: Int64.max / 2, annualRateBp: 100, months: 12),
                       Int64.max)
    }

    func testRateText() {
        XCTAssertEqual(SavingsMath.rateText(bp: 95), "0.95%")
        XCTAssertEqual(SavingsMath.rateText(bp: 130), "1.30%")
        XCTAssertEqual(SavingsMath.rateText(bp: 5), "0.05%")
        XCTAssertEqual(SavingsMath.rateText(bp: 100), "1%")
        XCTAssertEqual(SavingsMath.rateText(bp: 175), "1.75%")
    }

    func testYieldBp() {
        // 十二存单法首年应计 26124 分 / 本金 6_000_000 分 ≈ 43.5bp → 整数 43
        XCTAssertEqual(SavingsMath.yieldBp(interestCents: 26_124, principalCents: 6_000_000), 43)
        XCTAssertNil(SavingsMath.yieldBp(interestCents: 100, principalCents: 0))
    }

    // MARK: - 到期日（对月对日 + 月末钳制）

    func testMaturityDateSameDayNextYear() {
        XCTAssertEqual(SavingsMath.maturityDate(from: date(2026, 10, 22), months: 12, calendar: calendar),
                       date(2027, 10, 22))
    }

    func testMaturityDateClampsMonthEnd() {
        // 1月31日 + 3 个月 → 4月30日（小月钳制）
        XCTAssertEqual(SavingsMath.maturityDate(from: date(2026, 1, 31), months: 3, calendar: calendar),
                       date(2026, 4, 30))
    }

    func testMaturityDateLeapYear() {
        // 闰年：1月31日 + 1 个月 → 2月29日；平年 → 2月28日
        XCTAssertEqual(SavingsMath.maturityDate(from: date(2024, 1, 31), months: 1, calendar: calendar),
                       date(2024, 2, 29))
        XCTAssertEqual(SavingsMath.maturityDate(from: date(2025, 1, 31), months: 1, calendar: calendar),
                       date(2025, 2, 28))
    }

    func testMaturityDateCrossesYear() {
        XCTAssertEqual(SavingsMath.maturityDate(from: date(2026, 11, 15), months: 3, calendar: calendar),
                       date(2027, 2, 15))
        // 5 年期跨 4 个年份
        XCTAssertEqual(SavingsMath.maturityDate(from: date(2026, 3, 10), months: 60, calendar: calendar),
                       date(2031, 3, 10))
    }

    func testDepositTermInit() {
        XCTAssertEqual(DepositTerm(months: 36), .y3)
        XCTAssertEqual(DepositTerm(months: 3), .m3)
        XCTAssertNil(DepositTerm(months: 9))
        XCTAssertEqual(DepositTerm.y1.months, 12)
    }

    func testBankTierRateSanity() {
        // 国有大行：3 年 > 1 年 > 活期
        let tier = BankTier.stateOwned
        XCTAssertGreaterThan(tier.rateBp(term: .y3), tier.rateBp(term: .y1))
        XCTAssertGreaterThan(tier.rateBp(term: .y1), tier.demandRateBp)
        // 城商/农商行调研实测：5 年期低于 3 年期（利率倒挂），如实保留
        XCTAssertLessThan(BankTier.cityRural.rateBp(term: .y5), BankTier.cityRural.rateBp(term: .y3))
    }

    // MARK: - 投影：本金累计（Arena 方案测试场景 1–3）

    func testProjectionPrincipal12Months() {
        let input = SavingsInput(initialCents: 0, monthlyCents: monthly, totalMonths: 12,
                                 strategy: .demand, demandRateBp: 0,
                                 newDepositRateBp: 0, rolloverRateBp: 0)
        let projection = SavingsProjector.project(input)
        XCTAssertEqual(projection.points.count, 12)
        XCTAssertEqual(projection.points.last?.principalCents, 6_000_000)   // 60000 元
        XCTAssertEqual(projection.totalPrincipalCents, 6_000_000)
        XCTAssertEqual(projection.finalTotalCents, 6_000_000)               // 零利率下无利息
    }

    func testProjectionPrincipal36And60Months() {
        func principal(_ months: Int) -> Int64 {
            SavingsProjector.project(SavingsInput(initialCents: 0, monthlyCents: monthly,
                                                  totalMonths: months, strategy: .demand,
                                                  demandRateBp: 0, newDepositRateBp: 0,
                                                  rolloverRateBp: 0)).totalPrincipalCents
        }
        XCTAssertEqual(principal(36), 18_000_000)   // 180000 元
        XCTAssertEqual(principal(60), 30_000_000)   // 300000 元
    }

    // MARK: - 投影：十二存单法首年（应计口径，手算逐月利息之和）

    func testTwelveSlipFirstYearAccrual() {
        let input = SavingsInput(initialCents: 0, monthlyCents: monthly, totalMonths: 12,
                                 strategy: .monthlySlip1Y, demandRateBp: 0,
                                 newDepositRateBp: 95, rolloverRateBp: 95)
        let projection = SavingsProjector.project(input)
        let last = projection.points.last!
        // 12 张存单（已持有 11…0 个月）应计利息合计 26126 分 = 261.26 元
        // （逐月手算 half-up：396/792/1188/1583/1979/2375/2771/3167/3563/3958/4354/0）
        XCTAssertEqual(last.accruedInterestCents, 26_126)
        XCTAssertEqual(last.realizedInterestCents, 0)                       // 首张存单第 13 个月才到期
        XCTAssertEqual(last.totalCents, 6_026_126)
        XCTAssertEqual(projection.firstMaturityMonthIndex, 12)
        // 流动性：结束后 1 年内 12 张存单全部到期 → 本金 + 每张 4750 分利息
        XCTAssertEqual(projection.nextYearAvailableCents, 6_057_000)
    }

    func testTwelveSlipFirstMaturityInsideLongPlan() {
        // 回归：36 个月十二存单法，首笔到期在第 13 个月（索引 12），
        // 不能只看模拟结束后的在途存单（那样会误报为第 37 个月）。
        let input = SavingsInput(initialCents: 0, monthlyCents: monthly, totalMonths: 36,
                                 strategy: .monthlySlip1Y, demandRateBp: 5,
                                 newDepositRateBp: 95, rolloverRateBp: 95)
        let projection = SavingsProjector.project(input)
        XCTAssertEqual(projection.firstMaturityMonthIndex, 12)
    }

    func testSlipMaturesAndRollsAtMonth13() {
        let input = SavingsInput(initialCents: 0, monthlyCents: monthly, totalMonths: 13,
                                 strategy: .monthlySlip1Y, demandRateBp: 0,
                                 newDepositRateBp: 95, rolloverRateBp: 95)
        let projection = SavingsProjector.project(input)
        let last = projection.points.last!
        // 第 13 个月：首张存单到期，实现利息 4750 分，本息 504750 分滚存新 1 年期存单
        XCTAssertEqual(last.realizedInterestCents, 4_750)
        // 未到期存单 = 11 张在途月存（5500000）+ 滚存单 504750 + 当月新单 500000
        XCTAssertEqual(last.depositPrincipalCents, 6_504_750)
        // 在途月存已持有 11…1 个月，应计 = Σinterest(500000, 95, 1…11) = 26126
        XCTAssertEqual(last.accruedInterestCents, 26_126)
        XCTAssertEqual(last.totalCents, 6_504_750 + 26_126)
    }

    func testRollingLadderMaturesInto3YearSlip() {
        let input = SavingsInput(initialCents: 0, monthlyCents: monthly, totalMonths: 13,
                                 strategy: .rollingLadder, demandRateBp: 5,
                                 newDepositRateBp: 95, rolloverRateBp: 125)
        let projection = SavingsProjector.project(input)
        // 首张 1 年期存单第 13 个月（索引 12）到期后滚入 3 年期；已到期的也算「首笔到期」
        XCTAssertEqual(projection.firstMaturityMonthIndex, 12)
        let last = projection.points.last!
        XCTAssertEqual(last.realizedInterestCents, 4_750)
        XCTAssertEqual(last.depositPrincipalCents, 6_504_750)   // 同十二存单法第 13 个月的在途结构
    }

    func testThreeYearLockNoMaturityInFirst3Years() {
        let input = SavingsInput(initialCents: 0, monthlyCents: monthly, totalMonths: 12,
                                 strategy: .threeYearLock, demandRateBp: 5,
                                 newDepositRateBp: 125, rolloverRateBp: 125)
        let projection = SavingsProjector.project(input)
        // 首张 3 年期存单第 37 个月（索引 36）到期，如实报告（虽在规划期后）
        XCTAssertEqual(projection.firstMaturityMonthIndex, 36)
        // 结束后 1 年内（月 12…24）也没有 3 年期存单到期 → 可取用仅活期（0）
        XCTAssertEqual(projection.nextYearAvailableCents, 0)
    }

    func testInitialPrincipalOneOffDeposit() {
        // 一次性 2 万元、无月存：单张 1 年期存单，第 12 个月末应计 11 个月利息
        let input = SavingsInput(initialCents: 2_000_000, monthlyCents: 0, totalMonths: 12,
                                 strategy: .monthlySlip1Y, demandRateBp: 5,
                                 newDepositRateBp: 95, rolloverRateBp: 95)
        let projection = SavingsProjector.project(input)
        let last = projection.points.last!
        // (2,000,000 × 95 × 11 + 60000) / 120000 = 17417
        XCTAssertEqual(last.accruedInterestCents, 17_417)
        XCTAssertEqual(last.totalCents, 2_017_417)
        XCTAssertEqual(last.principalCents, 2_000_000)
    }

    func testDemandQuarterlySettlement() {
        // 活期按季结息（每 3 个月把整季利息计入本金，下季度才复利；Arena R2 P0-2）。
        // 手算 12 个月（bp=5，月存 500000 分）：
        // m2 结息 interest(1,000,000,5,3)=125；m5 interest(2,500,125,5,3)=313；
        // m8 interest(4,000,438,5,3)=500；m11 interest(5,500,938,5,3)=688 → 期末 6,001,626。
        let input = SavingsInput(initialCents: 0, monthlyCents: monthly, totalMonths: 12,
                                 strategy: .demand, demandRateBp: 5,
                                 newDepositRateBp: 0, rolloverRateBp: 0)
        let projection = SavingsProjector.project(input)
        XCTAssertEqual(projection.points.last!.demandCents, 6_001_626)
        // 结息只在季末发生：前两个月的余额就是纯本金累计
        XCTAssertEqual(projection.points[0].demandCents, 500_000)
        XCTAssertEqual(projection.points[1].demandCents, 1_000_000)
        XCTAssertEqual(projection.points[2].demandCents, 1_500_125)
    }

    func testAccruedIsRecomputedFromPrincipalNotMonthlyRounding() {
        // Arena R2 P0-1 口径验证：应计利息 = 本金×利率×已存整月 整体重算（half-up 一次），
        // 不是逐月舍入后累加。13 个月十二存单法在第 13 个月末：在途 11 张月存的
        // 应计 = Σ interest(500000,95,k), k=1…11 = 26,126 分（若逐月舍入累加会得到别的值）。
        let input = SavingsInput(initialCents: 0, monthlyCents: monthly, totalMonths: 13,
                                 strategy: .monthlySlip1Y, demandRateBp: 0,
                                 newDepositRateBp: 95, rolloverRateBp: 95)
        let last = SavingsProjector.project(input).points.last!
        var expected: Int64 = 0
        for k in 1...11 {
            expected += SavingsMath.interest(principalCents: monthly, annualRateBp: 95, months: k)
        }
        XCTAssertEqual(last.accruedInterestCents, expected)
        // 同一笔利息不重复计入：已实现（4750，滚入存单本金）不出现在应计里
        XCTAssertEqual(last.realizedInterestCents, 4_750)
        XCTAssertEqual(last.totalCents,
                       last.demandCents + last.depositPrincipalCents + last.accruedInterestCents)
    }

    func testNegativeAndInvalidInputsClampToZero() {
        let input = SavingsInput(initialCents: -9_999, monthlyCents: -1, totalMonths: 12,
                                 strategy: .monthlySlip1Y, demandRateBp: -50,
                                 newDepositRateBp: -95, rolloverRateBp: 95)
        let projection = SavingsProjector.project(input)
        XCTAssertEqual(projection.finalTotalCents, 0)
        XCTAssertEqual(SavingsMath.interest(principalCents: 1_000, annualRateBp: -5, months: 12), 0)
    }

    func testAllStrategiesZeroRatesEarnNothing() {
        for strategy in SavingsStrategyKind.allCases {
            let input = SavingsInput(initialCents: 1_000_000, monthlyCents: monthly, totalMonths: 24,
                                     strategy: strategy, demandRateBp: 0,
                                     newDepositRateBp: 0, rolloverRateBp: 0)
            let projection = SavingsProjector.project(input)
            XCTAssertEqual(projection.totalInterestCents, 0, "\(strategy) 零利率下不应有利息")
            XCTAssertEqual(projection.finalTotalCents, projection.totalPrincipalCents)
        }
    }

    func testBoundedInputsNeverHitOverflowClamp() {
        // 边界证明（Arena R2 P0-3 降级依据）：输入上限内的极端参数不触发溢出钳制。
        // 1 亿元本金 + 每月 1 亿元 × 600 月 × 999bp：全程远小于 Int64.max。
        let huge = Int64(10_000_000_000)
        for strategy in SavingsStrategyKind.allCases {
            let input = SavingsInput(initialCents: huge, monthlyCents: huge, totalMonths: 600,
                                     strategy: strategy, demandRateBp: 999,
                                     newDepositRateBp: 999, rolloverRateBp: 999)
            let projection = SavingsProjector.project(input)
            XCTAssertNotEqual(projection.finalTotalCents, Int64.max, "\(strategy) 触发了溢出钳制")
            XCTAssertGreaterThan(projection.totalInterestCents, 0)
            XCTAssertLessThan(projection.finalTotalCents, Int64.max / 2)
        }
    }

    // MARK: - 投影：边界与不变量

    func testZeroInputProjection() {
        var input = SavingsInput(initialCents: 0, monthlyCents: 0, totalMonths: 12,
                                 strategy: .monthlySlip1Y, demandRateBp: 5,
                                 newDepositRateBp: 95, rolloverRateBp: 95)
        var projection = SavingsProjector.project(input)
        XCTAssertEqual(projection.finalTotalCents, 0)
        XCTAssertNil(projection.firstMaturityMonthIndex)   // 没有存单就没有到期
        input.totalMonths = 0                              // 输入钳制到 1
        projection = SavingsProjector.project(input)
        XCTAssertEqual(projection.points.count, 1)
    }

    func testTotalInvariantHoldsEveryMonth() {
        // 不变量：total = demand + 存单本金 + 应计利息（每一点、每个策略）
        for strategy in SavingsStrategyKind.allCases {
            let input = SavingsInput(initialCents: 2_000_000, monthlyCents: monthly, totalMonths: 37,
                                     strategy: strategy, demandRateBp: 5,
                                     newDepositRateBp: 95, rolloverRateBp: 125)
            for point in SavingsProjector.project(input).points {
                XCTAssertEqual(point.totalCents,
                               point.demandCents + point.depositPrincipalCents + point.accruedInterestCents,
                               "\(strategy) 第 \(point.monthIndex) 月总资产加总不一致")
                XCTAssertEqual(point.principalCents,
                               2_000_000 + monthly * Int64(point.monthIndex + 1))
            }
        }
    }

    func testLargeAmountsDoNotOverflow() {
        // 单笔 5000 万元、月存 100 万元、10 年：数值仍在 Int64 安全区
        let input = SavingsInput(initialCents: 5_000_000_000, monthlyCents: 100_000_000,
                                 totalMonths: 120, strategy: .threeYearLock, demandRateBp: 5,
                                 newDepositRateBp: 125, rolloverRateBp: 125)
        let projection = SavingsProjector.project(input)
        XCTAssertEqual(projection.totalPrincipalCents, 5_000_000_000 + 100_000_000 * 120)
        XCTAssertGreaterThan(projection.finalTotalCents, projection.totalPrincipalCents)
    }

    // MARK: - 策略对比（Arena 方案测试场景 10）

    func testComparisonSameCashFlowAcrossStrategies() {
        let entries = SavingsStrategyComparison.run(initialCents: 2_000_000, monthlyCents: monthly,
                                                    totalMonths: 60, tier: .stateOwned)
        XCTAssertEqual(entries.count, SavingsStrategyKind.allCases.count)
        // 同一现金流：本金完全一致（初始 2 万 + 月存 5000 × 60 月 = 32 万元）
        for entry in entries {
            XCTAssertEqual(entry.projection.totalPrincipalCents, 32_000_000)
        }
        // 按期末总资产降序；国有行利率结构下：3 年锁定最高、活期最低、阶梯 > 十二存单
        XCTAssertEqual(entries.first?.strategy, .threeYearLock)
        XCTAssertEqual(entries.last?.strategy, .demand)
        let ladder = entries.first { $0.strategy == .rollingLadder }!
        let slips = entries.first { $0.strategy == .monthlySlip1Y }!
        XCTAssertGreaterThan(ladder.projection.finalTotalCents, slips.projection.finalTotalCents)
        // 差额字段自洽
        XCTAssertEqual(ladder.interestDelta(versus: slips),
                       ladder.projection.totalInterestCents - slips.projection.totalInterestCents)
    }

    func testComparisonLowestDemandEarnsAlmostNothing() {
        let entries = SavingsStrategyComparison.run(initialCents: 0, monthlyCents: monthly,
                                                    totalMonths: 12, tier: .stateOwned)
        let demand = entries.first { $0.strategy == .demand }!
        // 6 万元活期一年 ≈ 16 元利息（0.05%，月度近似计提）
        XCTAssertLessThan(demand.projection.totalInterestCents, 2_500)
        XCTAssertGreaterThan(demand.projection.totalInterestCents, 0)
    }

    // MARK: - 具体银行参考利率（2026-10-22 官网调研快照）

    func testBankRatesMatchOfficialSnapshot() {
        // 六大行 + 招商：0.65 / 0.85 / 0.95 / 1.05 / 1.25 / 1.30（2025-05-20 轮，官网核对）
        for bank in [SavingsBank.icbc, .ccb, .abc, .boc, .bocomm, .cmb] {
            XCTAssertEqual(bank.demandRateBp, 5)
            XCTAssertEqual(bank.rateBp(term: .m3), 65)
            XCTAssertEqual(bank.rateBp(term: .m6), 85)
            XCTAssertEqual(bank.rateBp(term: .y1), 95)
            XCTAssertEqual(bank.rateBp(term: .y2), 105)
            XCTAssertEqual(bank.rateBp(term: .y3), 125)
            XCTAssertEqual(bank.rateBp(term: .y5), 130)
            XCTAssertEqual(bank.effectiveDateText, "2025-05-20")
        }
        // 邮储：6 个月 0.86 / 1 年 0.98（官网真实差异）
        XCTAssertEqual(SavingsBank.psbc.demandRateBp, 5)
        XCTAssertEqual(SavingsBank.psbc.rateBp(term: .m3), 65)
        XCTAssertEqual(SavingsBank.psbc.rateBp(term: .m6), 86)
        XCTAssertEqual(SavingsBank.psbc.rateBp(term: .y1), 98)
        XCTAssertEqual(SavingsBank.psbc.rateBp(term: .y3), 125)
        XCTAssertEqual(SavingsBank.psbc.rateBp(term: .y5), 130)
        // 中信/兴业/浦发：0.70 / 0.95 / 1.15 / 1.20 / 1.30 / 1.35（2025-05-21 轮）
        for bank in [SavingsBank.citic, .cib, .spdb] {
            XCTAssertEqual(bank.demandRateBp, 5)
            XCTAssertEqual(bank.rateBp(term: .m3), 70)
            XCTAssertEqual(bank.rateBp(term: .m6), 95)
            XCTAssertEqual(bank.rateBp(term: .y1), 115)
            XCTAssertEqual(bank.rateBp(term: .y2), 120)
            XCTAssertEqual(bank.rateBp(term: .y3), 130)
            XCTAssertEqual(bank.rateBp(term: .y5), 135)
            XCTAssertEqual(bank.effectiveDateText, "2025-05-21")
        }
        // 城商/农商参考档：倒挂如实（5 年 1.60 < 3 年 1.75）
        XCTAssertEqual(SavingsBank.cityRural.demandRateBp, 10)
        XCTAssertEqual(SavingsBank.cityRural.rateBp(term: .y3), 175)
        XCTAssertEqual(SavingsBank.cityRural.rateBp(term: .y5), 160)
        XCTAssertLessThan(SavingsBank.cityRural.rateBp(term: .y5), SavingsBank.cityRural.rateBp(term: .y3))
        XCTAssertFalse(SavingsBank.cityRural.isSpecificBank)
    }

    func testBankSourceKindHonesty() {
        // 官网核验的银行必须标官网来源；浦发是公开报道口径、城市档是参考估算——不得伪装成官网核验。
        for bank in SavingsBank.allCases where bank.isSpecificBank && bank != .spdb {
            XCTAssertTrue(bank.sourceKind == .officialPage || bank.sourceKind == .officialAnnouncement)
            XCTAssertFalse(bank.sourceNote.isEmpty)
        }
        XCTAssertEqual(SavingsBank.spdb.sourceKind, .publicReport)
        XCTAssertEqual(SavingsBank.cityRural.sourceKind, .referenceEstimate)
    }

    func testBankRateSummaryFormat() {
        let summary = SavingsBank.icbc.rateSummary
        XCTAssertTrue(summary.contains("1年 0.95%"))
        XCTAssertTrue(summary.contains("3年 1.25%"))
        XCTAssertTrue(summary.contains("5年 1.30%"))
    }

    // MARK: - 计划执行进度（实际存入 vs 每月计划）

    private func entry(_ year: Int, _ month: Int, _ day: Int, _ cents: Int64) -> SavingsContributionEntry {
        SavingsContributionEntry(date: date(year, month, day), amountCents: cents)
    }

    func testProgressExactMonthlyCompliance() {
        // 2026-01 开始、每月计划 5000；1/2 月各存 5000，3 月进行中存 5000 → 完成率 100%
        let progress = SavingsProgressCalculator.calculate(
            anchor: date(2026, 1, 1), totalMonths: 12, monthlyCents: monthly,
            contributions: [entry(2026, 1, 5, 500_000), entry(2026, 2, 10, 500_000), entry(2026, 3, 8, 500_000)],
            asOf: date(2026, 3, 22), calendar: calendar)
        XCTAssertEqual(progress.monthsElapsed, 3)
        XCTAssertEqual(progress.plannedToDateCents, 1_500_000)
        XCTAssertEqual(progress.actualToDateCents, 1_500_000)
        XCTAssertEqual(progress.completionBp, 10_000)
        XCTAssertEqual(progress.monthDeltaCents, 0)
    }

    func testProgressPartialAndMultiplePerMonth() {
        // 同月多笔累加；2 月只存 2500 → 完成率 83.33%（8333‱）
        let progress = SavingsProgressCalculator.calculate(
            anchor: date(2026, 1, 1), totalMonths: 12, monthlyCents: monthly,
            contributions: [entry(2026, 1, 5, 200_000), entry(2026, 1, 20, 300_000), entry(2026, 2, 10, 250_000)],
            asOf: date(2026, 2, 28), calendar: calendar)
        XCTAssertEqual(progress.actualThisMonthCents, 250_000)
        XCTAssertEqual(progress.monthDeltaCents, 250_000)   // 本月还差 2500
        XCTAssertEqual(progress.actualToDateCents, 750_000)
        XCTAssertEqual(progress.completionBp, 7_500)         // 75%
        XCTAssertEqual(progress.recentCompletedMonths, 1)    // 1 月达标（2 月进行中不计）
    }

    func testProgressOverAndUnder() {
        // 超额：完成率可超 100%；缺月：不足
        let over = SavingsProgressCalculator.calculate(
            anchor: date(2026, 1, 1), totalMonths: 12, monthlyCents: monthly,
            contributions: [entry(2026, 1, 5, 600_000)], asOf: date(2026, 1, 31), calendar: calendar)
        XCTAssertEqual(over.completionBp, 12_000)
        XCTAssertEqual(over.monthDeltaCents, -100_000)       // 超额 1000 元

        let none = SavingsProgressCalculator.calculate(
            anchor: date(2026, 1, 1), totalMonths: 12, monthlyCents: monthly,
            contributions: [], asOf: date(2026, 2, 10), calendar: calendar)
        XCTAssertEqual(none.actualToDateCents, 0)
        XCTAssertEqual(none.monthsElapsed, 2)
        XCTAssertEqual(none.completionBp, 0)                  // 基准 > 0 → 0% 而非 nil
    }

    func testProgressOutOfRangeAndBoundaries() {
        // 计划开始前/结束后的记录不计进度、计入 outOfRange；asOf 在开始前 = 零进度
        let progress = SavingsProgressCalculator.calculate(
            anchor: date(2026, 1, 1), totalMonths: 6, monthlyCents: monthly,
            contributions: [entry(2025, 12, 20, 100_000), entry(2026, 1, 5, 500_000), entry(2026, 9, 1, 800_000)],
            asOf: date(2026, 2, 15), calendar: calendar)
        XCTAssertEqual(progress.actualToDateCents, 500_000)   // 只计 1 月那笔
        XCTAssertEqual(progress.outOfRangeCents, 900_000)     // 开始前 1000 + 结束后 8000
        XCTAssertEqual(progress.monthsElapsed, 2)

        let before = SavingsProgressCalculator.calculate(
            anchor: date(2026, 6, 1), totalMonths: 12, monthlyCents: monthly,
            contributions: [], asOf: date(2026, 3, 10), calendar: calendar)
        XCTAssertEqual(before.monthsElapsed, 0)
        XCTAssertEqual(before.plannedToDateCents, 0)
        XCTAssertNil(before.completionBp)                      // 基准为 0 → nil

        // 计划早已结束：月数与计划基准钳在 totalMonths，当月不再有计划额
        let after = SavingsProgressCalculator.calculate(
            anchor: date(2026, 1, 1), totalMonths: 6, monthlyCents: monthly,
            contributions: [entry(2026, 6, 5, 500_000)], asOf: date(2027, 5, 20), calendar: calendar)
        XCTAssertEqual(after.monthsElapsed, 6)
        XCTAssertEqual(after.plannedToDateCents, 3_000_000)
        XCTAssertEqual(after.plannedThisMonthCents, 0)
        XCTAssertEqual(after.actualThisMonthCents, 0)          // 2027-05 不在区间内
    }

    func testProgressRecentWindowAndZeroMonthly() {
        // 最近 3 个完结月：1 月差、2 月达、3 月达 → 2/3
        let progress = SavingsProgressCalculator.calculate(
            anchor: date(2026, 1, 1), totalMonths: 24, monthlyCents: monthly,
            contributions: [entry(2026, 1, 5, 100_000), entry(2026, 2, 5, 500_000), entry(2026, 3, 5, 500_000)],
            asOf: date(2026, 4, 10), calendar: calendar)
        XCTAssertEqual(progress.recentCompletedMonths, 2)
        XCTAssertEqual(progress.recentWindowMonths, 3)

        // 只用初始本金（monthly = 0）：无完成率、无当月基准，但记录如实累计
        let zero = SavingsProgressCalculator.calculate(
            anchor: date(2026, 1, 1), totalMonths: 12, monthlyCents: 0,
            contributions: [entry(2026, 1, 5, 300_000)], asOf: date(2026, 1, 20), calendar: calendar)
        XCTAssertNil(zero.completionBp)
        XCTAssertEqual(zero.plannedThisMonthCents, 0)
        XCTAssertEqual(zero.actualToDateCents, 300_000)
        XCTAssertEqual(zero.recentCompletedMonths, 0)
    }

    func testProgressNegativeAmountsIgnored() {
        let progress = SavingsProgressCalculator.calculate(
            anchor: date(2026, 1, 1), totalMonths: 12, monthlyCents: monthly,
            contributions: [entry(2026, 1, 5, -400_000), entry(2026, 1, 6, 500_000)],
            asOf: date(2026, 1, 31), calendar: calendar)
        XCTAssertEqual(progress.actualToDateCents, 500_000)   // 负数按脏数据忽略
        XCTAssertEqual(progress.outOfRangeCents, 0)
    }

    func testProgressOverflowClamps() {
        let huge = SavingsContributionEntry(date: date(2026, 1, 5), amountCents: Int64.max / 2)
        // 三笔 max/2：前两笔相加 = max-1，第三笔溢出 → 钳制到 max，不崩溃
        let progress = SavingsProgressCalculator.calculate(
            anchor: date(2026, 1, 1), totalMonths: 12, monthlyCents: monthly,
            contributions: [huge, huge, huge], asOf: date(2026, 1, 31), calendar: calendar)
        XCTAssertEqual(progress.actualToDateCents, Int64.max)
        XCTAssertNil(progress.completionBp)                    // 万分比乘法溢出 → nil
    }

    // MARK: - 目标反推（不计利息保守口径）

    func testTargetMathCeil() {
        // (10 万 − 1 万) / 36 = 2500 元整
        XCTAssertEqual(SavingsTargetMath.monthlyRequiredCents(targetCents: 10_000_000, initialCents: 1_000_000, months: 36), 250_000)
        // (10 万 − 0) / 36 = 2777.78 元 → 向上取整到分：277_778 分
        XCTAssertEqual(SavingsTargetMath.monthlyRequiredCents(targetCents: 10_000_000, initialCents: 0, months: 36), 277_778)
        // 1 元目标 / 36 月 = 2.78 分 → 向上取整到 3 分
        XCTAssertEqual(SavingsTargetMath.monthlyRequiredCents(targetCents: 100, initialCents: 0, months: 36), 3)
    }

    func testTargetMathEdgeCases() {
        XCTAssertEqual(SavingsTargetMath.monthlyRequiredCents(targetCents: 1_000_000, initialCents: 1_000_000, months: 12), 0)
        XCTAssertEqual(SavingsTargetMath.monthlyRequiredCents(targetCents: 500_000, initialCents: 1_000_000, months: 12), 0)
        XCTAssertNil(SavingsTargetMath.monthlyRequiredCents(targetCents: 1_000_000, initialCents: 0, months: 0))
        // 目标 = Int64.max：差值本身不溢出，公式返回数学上的向上取整（不崩溃、不陷阱）
        let huge = SavingsTargetMath.monthlyRequiredCents(targetCents: Int64.max, initialCents: 0, months: 12)
        XCTAssertEqual(huge, ((Int64.max - 1) / 12) + 1)
    }

    // MARK: - 策略说明卡

    func testStrategyGuidesComplete() {
        for kind in SavingsStrategyKind.allCases {
            let guide = kind.guide
            XCTAssertFalse(guide.oneLiner.isEmpty)
            XCTAssertFalse(guide.fitFor.isEmpty)
            XCTAssertFalse(guide.pros.isEmpty)
            XCTAssertFalse(guide.cons.isEmpty)
            XCTAssertFalse(guide.liquidity.isEmpty)
        }
        // 阶梯滚存的说明必须如实区分简化模型与传统阶梯法（Arena 6.2）
        XCTAssertTrue(SavingsStrategyKind.rollingLadder.guide.fitFor.contains("简化"))
    }

    // MARK: - 旧版三档 BankTier 历史数值锁定（golden test，Arena 复审 R1 P0-6c）

    func testLegacyTierGoldenValues() {
        // 这三档被无快照旧计划回退引用；数值一旦变动 = 静默重定价。改值必须三思并更新本测试。
        XCTAssertEqual(BankTier.stateOwned.demandRateBp, 5)
        XCTAssertEqual(BankTier.stateOwned.rateBp(term: .m3), 65)
        XCTAssertEqual(BankTier.stateOwned.rateBp(term: .m6), 85)
        XCTAssertEqual(BankTier.stateOwned.rateBp(term: .y1), 95)
        XCTAssertEqual(BankTier.stateOwned.rateBp(term: .y2), 105)
        XCTAssertEqual(BankTier.stateOwned.rateBp(term: .y3), 125)
        XCTAssertEqual(BankTier.stateOwned.rateBp(term: .y5), 130)
        XCTAssertEqual(BankTier.jointStock.demandRateBp, 5)
        XCTAssertEqual(BankTier.jointStock.rateBp(term: .y1), 115)
        XCTAssertEqual(BankTier.jointStock.rateBp(term: .y3), 130)
        XCTAssertEqual(BankTier.jointStock.rateBp(term: .y5), 135)
        XCTAssertEqual(BankTier.cityRural.demandRateBp, 10)
        XCTAssertEqual(BankTier.cityRural.rateBp(term: .y1), 130)
        XCTAssertEqual(BankTier.cityRural.rateBp(term: .y3), 175)
        XCTAssertEqual(BankTier.cityRural.rateBp(term: .y5), 160)
    }

    // MARK: - 「计划结束时全部取出」口径（Arena 复审 R1 P0-1）

    func testEarlyWithdrawalFarBelowAccruedForShortPlan() {
        // 每月 3000、8 个月、3年锁定：期末全部未到期。
        // 应计口径：按 3 年期 125bp；提前支取口径：按活期 5bp —— 排名应反转或显著缩小。
        let threeYearLock = SavingsProjector.project(SavingsInput(
            initialCents: 0, monthlyCents: 300_000, totalMonths: 8,
            strategy: .threeYearLock, demandRateBp: 5, newDepositRateBp: 125, rolloverRateBp: 125))
        let demand = SavingsProjector.project(SavingsInput(
            initialCents: 0, monthlyCents: 300_000, totalMonths: 8,
            strategy: .demand, demandRateBp: 5, newDepositRateBp: 0, rolloverRateBp: 0))
        // 应计口径下 3年锁定 > 活期
        XCTAssertGreaterThan(threeYearLock.finalTotalCents, demand.finalTotalCents)
        // 提前支取口径下 3年锁定 ≈ 本金（利息趋近 0），远小于其应计口径
        XCTAssertEqual(threeYearLock.unmaturedPrincipalCents, 300_000 * 8)
        XCTAssertLessThan(threeYearLock.earlyWithdrawalValueCents, threeYearLock.finalTotalCents)
        // 提前支取估值 = 本金 + 活期微息（5bp × 28 月·单 ≈ 3.5 元量级）
        XCTAssertGreaterThan(threeYearLock.earlyWithdrawalValueCents, 300_000 * 8)
        XCTAssertEqual(threeYearLock.latestMaturityMonthIndex, 8 + 35)   // 第 8 月开的单 + 36 月期限
    }

    func testEarlyWithdrawalEqualsTotalWhenAllMatured() {
        // 十二存单法 24 个月：期末所有存单都已到期滚存……不完全——滚存单未到期。
        // 用「恰好无在途」场景：1 年期策略、12 个月规划，期初无本金、无月存 → 无在途。
        let input = SavingsInput(initialCents: 0, monthlyCents: 0, totalMonths: 12,
                                 strategy: .monthlySlip1Y, demandRateBp: 5,
                                 newDepositRateBp: 95, rolloverRateBp: 95)
        let projection = SavingsProjector.project(input)
        XCTAssertEqual(projection.unmaturedPrincipalCents, 0)
        XCTAssertNil(projection.latestMaturityMonthIndex)
        XCTAssertEqual(projection.earlyWithdrawalValueCents, 0)
        // 无未到期存单：两口径完全相等（老用例不受影响）
        let withInitial = SavingsProjector.project(SavingsInput(
            initialCents: 1_000_000, monthlyCents: 0, totalMonths: 12,
            strategy: .demand, demandRateBp: 5, newDepositRateBp: 0, rolloverRateBp: 0))
        XCTAssertEqual(withInitial.earlyWithdrawalValueCents, withInitial.finalTotalCents)
        XCTAssertEqual(withInitial.unmaturedPrincipalCents, 0)
    }

    func testComparisonConclusionDynamic() {
        // 常规场景：3年锁定胜出 → 括注提及提前支取代价
        let entries = SavingsStrategyComparison.run(initialCents: 2_000_000, monthlyCents: monthly,
                                                    totalMonths: 60, tier: .stateOwned)
        let conclusion = SavingsStrategyComparison.conclusionText(entries: entries)
        let text = try! XCTUnwrap(conclusion)
        XCTAssertTrue(text.contains("模拟期末资产最高：3年锁定"))
        XCTAssertTrue(text.contains("提前支取按活期计息"))

        // 活期胜出（超短期 + 3年锁定亏损场景）：括注不得出现「锁定」误导
        let shortEntries = SavingsStrategyComparison.run(initialCents: 0, monthlyCents: monthly,
                                                         totalMonths: 1, tier: .stateOwned)
        if let shortBest = shortEntries.first, shortBest.strategy == .demand {
            let shortConclusion = try! XCTUnwrap(SavingsStrategyComparison.conclusionText(entries: shortEntries))
            XCTAssertTrue(shortConclusion.contains("活期"))
            XCTAssertFalse(shortConclusion.contains("代价是前 3 年"))
        }

        // 并列：全零现金流 → 所有策略结果相同
        let tieEntries = SavingsStrategyComparison.run(initialCents: 0, monthlyCents: 0,
                                                       totalMonths: 12, tier: .stateOwned)
        let tieConclusion = try! XCTUnwrap(SavingsStrategyComparison.conclusionText(entries: tieEntries))
        XCTAssertTrue(tieConclusion.contains("相差不到 1 元"))
        XCTAssertTrue(tieConclusion.contains("资金可用时间"))
    }

    // MARK: - 月额修改冻结基数（Arena 复审 R1 P1-1）

    func testBaselineFreezesPlannedToDate() {
        // 1–3 月按 5000 计划（3 个月），4 月起月额降到 2000：
        // 5 月末看：累计计划 = 15000（冻结）+ 2000 × 2 = 19000，而非 2000 × 5 = 10000
        let baseline = SavingsPlanBaseline(plannedCents: 15_000_00, monthIndex: 3)
        let progress = SavingsProgressCalculator.calculate(
            anchor: date(2026, 1, 1), totalMonths: 12, monthlyCents: 200_000,
            contributions: [], asOf: date(2026, 5, 31), calendar: calendar,
            baseline: baseline)
        XCTAssertEqual(progress.monthsElapsed, 5)
        XCTAssertEqual(progress.plannedToDateCents, 15_000_00 + 200_000 * 2)
        XCTAssertEqual(progress.plannedThisMonthCents, 200_000)

        // 冻结月数超过总月数（缩短规划期）时钳制：冻结 10 月、总长 6 → 基数封顶不再累加
        let clamped = SavingsProgressCalculator.calculate(
            anchor: date(2026, 1, 1), totalMonths: 6, monthlyCents: 500_000,
            contributions: [], asOf: date(2027, 1, 1), calendar: calendar,
            baseline: SavingsPlanBaseline(plannedCents: 3_000_000, monthIndex: 10))
        XCTAssertEqual(clamped.plannedToDateCents, 3_000_000)

        // 无冻结基数保持原口径
        let plain = SavingsProgressCalculator.calculate(
            anchor: date(2026, 1, 1), totalMonths: 12, monthlyCents: monthly,
            contributions: [], asOf: date(2026, 2, 28), calendar: calendar)
        XCTAssertEqual(plain.plannedToDateCents, monthly * 2)
    }

    /// Arena 复审 R2 P0-2：冻结的月份边界——修改当月按旧月额、次月按新月额、同月多次修改不膨胀。
    func testBaselineBoundarySemantics() {
        // 1 月起计划、月额 1000；5 月改为 2000（已开始 5 个月，冻结 5000 = 含 5 月按旧额）
        // 修改当月（5 月）查询：累计 = 5000（不重复加 5 月新月额）
        let baseline = SavingsPlanBaseline(plannedCents: 5_000_00, monthIndex: 5)
        let inMay = SavingsProgressCalculator.calculate(
            anchor: date(2026, 1, 1), totalMonths: 12, monthlyCents: 200_000,
            contributions: [], asOf: date(2026, 5, 20), calendar: calendar,
            baseline: baseline)
        XCTAssertEqual(inMay.plannedToDateCents, 5_000_00, "修改当月应只按旧月额计入")
        XCTAssertEqual(inMay.monthsElapsed, 5)
        // 次月（6 月）查询：5000 + 2000×1 = 7000
        let inJune = SavingsProgressCalculator.calculate(
            anchor: date(2026, 1, 1), totalMonths: 12, monthlyCents: 200_000,
            contributions: [], asOf: date(2026, 6, 20), calendar: calendar,
            baseline: baseline)
        XCTAssertEqual(inJune.plannedToDateCents, 7_000_00, "新月额从修改次月开始生效")
        // 7 月：5000 + 2000×2 = 9000
        let inJuly = SavingsProgressCalculator.calculate(
            anchor: date(2026, 1, 1), totalMonths: 12, monthlyCents: 200_000,
            contributions: [], asOf: date(2026, 7, 20), calendar: calendar,
            baseline: baseline)
        XCTAssertEqual(inJuly.plannedToDateCents, 9_000_00)

        // 同月连续两次修改（A=1000 → B=2000 → C=3000，都在 5 月）：
        // App 层 freeze 逻辑等价于：第二次冻结 = P0 + B×(E−E) = P0 —— 不膨胀
        let secondFreeze = SavingsPlanBaseline(
            plannedCents: baseline.plannedCents + 200_000 * Int64(max(0, 5 - 5)),
            monthIndex: 5)
        XCTAssertEqual(secondFreeze.plannedCents, 5_000_00, "同月二次修改不得把当月再次累加")
        let afterTwoChanges = SavingsProgressCalculator.calculate(
            anchor: date(2026, 1, 1), totalMonths: 12, monthlyCents: 300_000,
            contributions: [], asOf: date(2026, 6, 20), calendar: calendar,
            baseline: secondFreeze)
        XCTAssertEqual(afterTwoChanges.plannedToDateCents, 5_000_00 + 300_000, "次月按最新月额生效一次")
    }

    /// Arena 复审 R2 P1-1：并列判定的边界（差恰好 1 元=并列；差 1.01 元=不并列）。
    func testConclusionTieThreshold() {
        // 差恰好 100 分（1 元整）：并列
        let tie = [
            StrategyComparisonEntry(strategy: .threeYearLock,
                                    projection: makeProjection(interest: 100, total: 10_000_00)),
            StrategyComparisonEntry(strategy: .monthlySlip1Y,
                                    projection: makeProjection(interest: 0, total: 9_900_00)),
        ]
        let tieText = try! XCTUnwrap(SavingsStrategyComparison.conclusionText(entries: tie))
        XCTAssertTrue(tieText.contains("相差不到 1 元"))
        // 差 101 分（1.01 元）：不并列，按第一名生成括注
        let notTie = [
            StrategyComparisonEntry(strategy: .threeYearLock,
                                    projection: makeProjection(interest: 101, total: 10_000_00)),
            StrategyComparisonEntry(strategy: .monthlySlip1Y,
                                    projection: makeProjection(interest: 0, total: 9_900_00)),
        ]
        let winText = try! XCTUnwrap(SavingsStrategyComparison.conclusionText(entries: notTie))
        XCTAssertFalse(winText.contains("相差不到 1 元"))
        XCTAssertTrue(winText.contains("模拟期末资产最高：3年锁定"))
    }

    private func makeProjection(interest: Int64, total: Int64) -> SavingsProjection {
        // 只用于结论文案测试的最小投影：字段满足比较需求即可
        let points = [SavingsProjectionPoint(monthIndex: 0, principalCents: 0, demandCents: 0,
                                             depositPrincipalCents: 0, accruedInterestCents: 0,
                                             realizedInterestCents: 0, totalCents: 0)]
        return SavingsProjection(points: points, totalPrincipalCents: total - interest,
                                 finalTotalCents: total, firstMaturityMonthIndex: nil,
                                 nextYearAvailableCents: 0, unmaturedPrincipalCents: 0,
                                 latestMaturityMonthIndex: nil, earlyWithdrawalValueCents: 0)
    }
}
