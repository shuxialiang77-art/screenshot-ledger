import XCTest
import SwiftData
@testable import Ledger
import LedgerCore

/// 储蓄计划 App 层 smoke（Stage 18）：容器含 SavingsPlan、模型 ↔ 引擎输入装配正确。
final class SavingsPlanStoreTests: XCTestCase {

    private func makeContext() throws -> ModelContext {
        let container = try LedgerStore.makeInMemoryContainer()
        return ModelContext(container)
    }

    func testPlanRoundTripAndEngineInput() throws {
        let context = try makeContext()
        let anchor = LedgerStore.SavingsPlans.monthAnchor(Date())
        context.insert(SavingsPlan(name: "每月存 5000", monthlyCents: 500_000,
                                   initialCents: 2_000_000, startDate: anchor,
                                   totalMonths: 36, strategy: .rollingLadder, tier: .cityRural))
        try context.save()

        let plans = try context.fetch(LedgerStore.SavingsPlans.plans())
        XCTAssertEqual(plans.count, 1)
        let plan = try XCTUnwrap(plans.first)
        XCTAssertEqual(plan.strategy, .rollingLadder)
        XCTAssertEqual(plan.tier, .cityRural)
        // 引擎输入按档位与策略装配：新单 1 年期利率、滚存 3 年期利率（快照在 init 时写入）
        let input = plan.input
        XCTAssertEqual(input.newDepositRateBp, BankTier.cityRural.rateBp(term: .y1))
        XCTAssertEqual(input.rolloverRateBp, BankTier.cityRural.rateBp(term: .y3))
        XCTAssertEqual(input.totalMonths, 36)
        // 投影可跑且不变量成立
        let projection = SavingsProjector.project(input)
        XCTAssertEqual(projection.points.count, 36)
        XCTAssertEqual(projection.totalPrincipalCents, 2_000_000 + 500_000 * 36)
    }

    /// Arena R2 P1-6：利率快照锁定。档位参考值未来变化不影响已存计划的计算依据；
    /// 用户在编辑页保存 = 主动确认按新参考利率重算（refreshRateSnapshot）。
    func testRateSnapshotLocksHistoricalPlan() throws {
        let context = try makeContext()
        let plan = SavingsPlan(name: "快照", monthlyCents: 500_000, initialCents: 0,
                               startDate: Date(), totalMonths: 36,
                               strategy: .monthlySlip1Y, tier: .stateOwned)
        context.insert(plan)
        try context.save()

        let originalNewBp = plan.newDepositRateBpSnapshot
        XCTAssertEqual(originalNewBp, BankTier.stateOwned.rateBp(term: .y1))
        // 模拟"App 更新后档位利率变化"：只改档位标记，不刷新快照
        plan.tierRaw = BankTier.cityRural.rawValue
        XCTAssertEqual(plan.input.newDepositRateBp, originalNewBp,
                       "历史计划应继续使用创建时的利率快照")
        XCTAssertEqual(plan.input.demandRateBp, BankTier.stateOwned.demandRateBp)
        // 用户编辑保存 = 确认按新档位重算
        plan.tier = .cityRural
        plan.refreshRateSnapshot()
        XCTAssertEqual(plan.input.newDepositRateBp, BankTier.cityRural.rateBp(term: .y1))
        XCTAssertEqual(plan.demandRateBpSnapshot, BankTier.cityRural.demandRateBp)
    }

    func testMonthAnchorIsFirstDayOfMonth() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        var components = DateComponents()
        components.year = 2026
        components.month = 10
        components.day = 22
        components.hour = 15
        let date = calendar.date(from: components)!
        let anchor = LedgerStore.SavingsPlans.monthAnchor(date, calendar: calendar)
        XCTAssertEqual(calendar.component(.day, from: anchor), 1)
        XCTAssertEqual(calendar.component(.month, from: anchor), 10)
        XCTAssertEqual(calendar.component(.hour, from: anchor), 0)
    }

    func testDeletePlan() throws {
        let context = try makeContext()
        let plan = SavingsPlan(name: "临时", monthlyCents: 100_000, initialCents: 0,
                               startDate: Date(), totalMonths: 12,
                               strategy: .demand, tier: .stateOwned)
        context.insert(plan)
        try context.save()
        XCTAssertEqual(try context.fetch(LedgerStore.SavingsPlans.plans()).count, 1)
        LedgerStore.SavingsPlans.delete(plan, context: context)
        XCTAssertEqual(try context.fetch(LedgerStore.SavingsPlans.plans()).count, 0)
    }

    // MARK: - 细化轮：具体银行与旧档兼容

    func testBankRatesAndSnapshotPriority() throws {
        let context = try makeContext()
        let plan = SavingsPlan(name: "中信十二存单", monthlyCents: 500_000, initialCents: 0,
                               startDate: Date(), totalMonths: 36,
                               strategy: .monthlySlip1Y, tier: .stateOwned,
                               bank: .citic, targetCents: 20_000_000)
        context.insert(plan)
        try context.save()

        XCTAssertEqual(plan.bank, .citic)
        XCTAssertEqual(plan.targetCents, 20_000_000)
        // 快照按中信官网利率写入：1 年 1.15%、活期 0.05%
        XCTAssertEqual(plan.newDepositRateBpSnapshot, SavingsBank.citic.rateBp(term: .y1))
        XCTAssertEqual(plan.input.newDepositRateBp, 115)
        XCTAssertEqual(plan.input.demandRateBp, 5)

        // 静态利率表变化（改银行标记）不刷新快照 → 历史计划不被静默重定价
        plan.bank = .psbc
        XCTAssertEqual(plan.input.newDepositRateBp, 115, "未主动保存时应沿用快照")
        // 用户编辑保存 = 确认按邮储利率重算
        plan.refreshRateSnapshot()
        XCTAssertEqual(plan.input.newDepositRateBp, SavingsBank.psbc.rateBp(term: .y1))
    }

    func testLegacyPlanWithoutBankKeepsTierRates() throws {
        let context = try makeContext()
        // 模拟旧版计划：无 bankRaw，利率快照按旧档位写入
        let plan = SavingsPlan(name: "旧计划", monthlyCents: 300_000, initialCents: 0,
                               startDate: Date(), totalMonths: 36,
                               strategy: .monthlySlip1Y, tier: .jointStock)
        context.insert(plan)
        try context.save()

        XCTAssertNil(plan.bank)
        XCTAssertTrue(plan.rateSourceName.contains("旧版档"))
        XCTAssertEqual(plan.input.newDepositRateBp, BankTier.jointStock.rateBp(term: .y1))
        // 编辑时用户选择具体银行 → 保存后按银行
        plan.bank = .cib
        plan.refreshRateSnapshot()
        XCTAssertEqual(plan.input.newDepositRateBp, SavingsBank.cib.rateBp(term: .y1))
    }

    // MARK: - 实际存入记录与执行进度

    private func fixedDate(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    func testContributionCRUDAndProgress() throws {
        let context = try makeContext()
        let anchor = fixedDate(2026, 1, 1)
        let plan = SavingsPlan(name: "进度", monthlyCents: 500_000, initialCents: 0,
                               startDate: anchor, totalMonths: 12,
                               strategy: .monthlySlip1Y, tier: .stateOwned, bank: .cmb)
        context.insert(plan)
        context.insert(SavingsContribution(planUUID: plan.uuid, amountCents: 500_000,
                                           contributionDate: fixedDate(2026, 1, 5)))
        context.insert(SavingsContribution(planUUID: plan.uuid, amountCents: 200_000,
                                           contributionDate: fixedDate(2026, 2, 8)))
        context.insert(SavingsContribution(planUUID: plan.uuid, amountCents: 300_000,
                                           contributionDate: fixedDate(2026, 2, 20)))
        try context.save()

        var records = LedgerStore.SavingsPlans.contributions(of: plan.uuid, context: context)
        XCTAssertEqual(records.count, 3)
        // 新的在前
        XCTAssertEqual(records.first?.amountCents, 300_000)

        // 进度：2 月底看——累计计划 100 万、实际 100 万、完成率 100%
        let entries = records.map { SavingsContributionEntry(date: $0.contributionDate,
                                                             amountCents: $0.amountCents) }
        let progress = SavingsProgressCalculator.calculate(anchor: anchor, totalMonths: 12,
                                                           monthlyCents: 500_000,
                                                           contributions: entries,
                                                           asOf: fixedDate(2026, 2, 28))
        XCTAssertEqual(progress.completionBp, 10_000)

        // 编辑一笔：2 月 8 日的 20 万改成 15 万 → 累计 95 万
        let edited = records.first { $0.amountCents == 200_000 }!
        edited.amountCents = 150_000
        try context.save()
        records = LedgerStore.SavingsPlans.contributions(of: plan.uuid, context: context)
        let updatedProgress = SavingsProgressCalculator.calculate(
            anchor: anchor, totalMonths: 12, monthlyCents: 500_000,
            contributions: records.map { SavingsContributionEntry(date: $0.contributionDate,
                                                                  amountCents: $0.amountCents) },
            asOf: fixedDate(2026, 2, 28))
        XCTAssertEqual(updatedProgress.actualToDateCents, 950_000)

        // 删除一笔 → 只剩 2 笔
        context.delete(records[0])
        try context.save()
        XCTAssertEqual(LedgerStore.SavingsPlans.contributions(of: plan.uuid, context: context).count, 2)
    }

    func testDeletePlanCascadesContributions() throws {
        let context = try makeContext()
        let plan = SavingsPlan(name: "级联", monthlyCents: 100_000, initialCents: 0,
                               startDate: Date(), totalMonths: 12,
                               strategy: .demand, tier: .stateOwned)
        context.insert(plan)
        context.insert(SavingsContribution(planUUID: plan.uuid, amountCents: 100_000,
                                           contributionDate: Date()))
        context.insert(SavingsContribution(planUUID: plan.uuid, amountCents: 50_000,
                                           contributionDate: Date()))
        try context.save()
        XCTAssertEqual(LedgerStore.SavingsPlans.contributions(of: plan.uuid, context: context).count, 2)

        LedgerStore.SavingsPlans.delete(plan, context: context)
        XCTAssertEqual(LedgerStore.SavingsPlans.contributions(of: plan.uuid, context: context).count, 0,
                       "删除计划必须级联清理存入记录，不留孤儿")
    }

    // MARK: - 备份 v5（含银行/目标/存入记录）与 v4 兼容

    func testBackupRoundTripWithContributions() throws {
        let context = try makeContext()
        let anchor = fixedDate(2026, 1, 1)
        let plan = SavingsPlan(name: "备份", monthlyCents: 500_000, initialCents: 1_000_000,
                               startDate: anchor, totalMonths: 24,
                               strategy: .rollingLadder, tier: .stateOwned,
                               bank: .ccb, targetCents: 15_000_000)
        context.insert(plan)
        context.insert(SavingsContribution(planUUID: plan.uuid, amountCents: 500_000,
                                           contributionDate: fixedDate(2026, 1, 6), note: "工资日"))
        try context.save()

        let url = try XCTUnwrap(BackupStore.export(transactions: [], budgets: [], rules: [],
                                                    accounts: [], recurringBills: [],
                                                    savingsPlans: [plan],
                                                    savingsContributions: LedgerStore.SavingsPlans.contributions(of: plan.uuid, context: context)))
        let data = try Data(contentsOf: url)
        let backup = try XCTUnwrap(BackupStore.decode(data))
        XCTAssertEqual(backup.formatVersion, BackupStore.formatVersion, "导出格式随数据升版（v12 大额不进预算；v11 商户归一映射；v10 专项集合）")
        XCTAssertEqual(backup.savingsPlans?.first?.bank, SavingsBank.ccb.rawValue)
        XCTAssertEqual(backup.savingsPlans?.first?.targetCents, 15_000_000)
        XCTAssertEqual(backup.savingsContributions?.count, 1)

        // 恢复到新容器：计划（含银行/目标/快照）与存入记录齐全
        let restoreContext = try makeContext()
        BackupStore.restore(backup, context: restoreContext)
        let plans = try restoreContext.fetch(LedgerStore.SavingsPlans.plans())
        XCTAssertEqual(plans.count, 1)
        XCTAssertEqual(plans[0].bank, .ccb)
        XCTAssertEqual(plans[0].targetCents, 15_000_000)
        XCTAssertEqual(plans[0].newDepositRateBpSnapshot, SavingsBank.ccb.rateBp(term: .y1))
        let records = LedgerStore.SavingsPlans.contributions(of: plans[0].uuid, context: restoreContext)
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records[0].note, "工资日")
    }

    func testBackupV4WithoutNewFieldsStillRestores() throws {
        // 手工构造 v4 JSON：储蓄计划无 bank/targetCents 键、无 savingsContributions 键
        let json = """
        {"formatVersion":4,"exportedAt":"2026-09-01T08:00:00Z",
         "transactions":[],"budgets":[],"merchantRules":[],
         "savingsPlans":[{"uuid":"11111111-2222-3333-4444-555555555555",
           "name":"旧计划","monthlyCents":300000,"initialCents":0,
           "startDate":"2026-01-01T00:00:00Z","totalMonths":36,
           "strategy":"monthlySlip1Y","tier":"stateOwned",
           "createdAt":"2026-01-01T00:00:00Z","updatedAt":"2026-01-01T00:00:00Z"}]}
        """
        let backup = try XCTUnwrap(BackupStore.decode(Data(json.utf8)))
        XCTAssertEqual(backup.formatVersion, 4)

        let context = try makeContext()
        BackupStore.restore(backup, context: context)
        let plans = try context.fetch(LedgerStore.SavingsPlans.plans())
        XCTAssertEqual(plans.count, 1)
        XCTAssertNil(plans[0].bank, "v4 计划恢复后保持旧档位，不静默换成具体银行")
        XCTAssertNil(plans[0].targetCents)
        XCTAssertEqual(plans[0].input.newDepositRateBp, BankTier.stateOwned.rateBp(term: .y1))
    }

    func testBackupRestoreSkipsOrphanContributions() throws {
        // 备份里的存入记录指向不存在的计划 → 恢复时跳过（孤儿防护）
        let json = """
        {"formatVersion":5,"exportedAt":"2026-09-01T08:00:00Z",
         "transactions":[],"budgets":[],"merchantRules":[],
         "savingsContributions":[{"uuid":"99999999-8888-7777-6666-555555555555",
           "planUUID":"00000000-0000-0000-0000-000000000000","amountCents":100000,
           "contributionDate":"2026-01-05T00:00:00Z","createdAt":"2026-01-05T00:00:00Z"}]}
        """
        let backup = try XCTUnwrap(BackupStore.decode(Data(json.utf8)))
        let context = try makeContext()
        BackupStore.restore(backup, context: context)
        let all = try context.fetch(FetchDescriptor<SavingsContribution>())
        XCTAssertEqual(all.count, 0, "指向不存在计划的存入记录应被跳过")
    }

    /// Arena 复审 R1 P0-6a：同一份 v5 备份导入两次，记录按 uuid 幂等更新，不翻倍。
    func testBackupDoubleRestoreIsIdempotent() throws {
        let context = try makeContext()
        let anchor = fixedDate(2026, 1, 1)
        let plan = SavingsPlan(name: "幂等", monthlyCents: 500_000, initialCents: 0,
                               startDate: anchor, totalMonths: 12,
                               strategy: .monthlySlip1Y, tier: .stateOwned, bank: .icbc)
        context.insert(plan)
        context.insert(SavingsContribution(planUUID: plan.uuid, amountCents: 500_000,
                                           contributionDate: fixedDate(2026, 1, 6)))
        try context.save()
        let url = try XCTUnwrap(BackupStore.export(transactions: [], budgets: [], rules: [],
                                                    accounts: [], recurringBills: [],
                                                    savingsPlans: [plan],
                                                    savingsContributions: LedgerStore.SavingsPlans.contributions(of: plan.uuid, context: context)))
        let backup = try XCTUnwrap(BackupStore.decode(Data(contentsOf: url)))

        let target = try makeContext()
        BackupStore.restore(backup, context: target)
        BackupStore.restore(backup, context: target)
        XCTAssertEqual(try target.fetch(LedgerStore.SavingsPlans.plans()).count, 1, "计划按 uuid 幂等")
        XCTAssertEqual(LedgerStore.SavingsPlans.contributions(of: plan.uuid, context: target).count, 1,
                       "同一备份导入两次，存入记录不得翻倍")
    }

    /// Arena 复审 R1 P1-1：修改月额冻结历史基准，进度按「旧基数 + 新月额 × 之后月数」计算。
    func testMonthlyChangeFreezesBaseline() throws {
        let context = try makeContext()
        let anchor = fixedDate(2026, 1, 1)
        let plan = SavingsPlan(name: "改月额", monthlyCents: 500_000, initialCents: 0,
                               startDate: anchor, totalMonths: 12,
                               strategy: .monthlySlip1Y, tier: .stateOwned, bank: .cmb)
        context.insert(plan)
        try context.save()

        // 4 月起月额从 5000 改为 2000（已开始 4 个月）：冻结 5000×4 = 20 万
        //（顺序与编辑表单 save() 一致：先改月额，再以旧值调 freeze）
        plan.monthlyCents = 200_000
        plan.freezeBaselineIfNeeded(previousMonthlyCents: 500_000, monthsElapsed: 4)
        try context.save()
        XCTAssertNotNil(plan.baselinePlannedCents)

        // 5 月末：累计计划 = 200 万分（冻结 1–4 月 4×50万）+ 20万 × 5 月这 1 个月 = 220 万；
        // 若无冻结则为 20万×5 = 100 万，若全按旧月额则为 250 万——口径居中且历史不被改写
        let progress = SavingsProgressCalculator.calculate(
            anchor: anchor, totalMonths: 12, monthlyCents: plan.monthlyCents,
            contributions: [], asOf: fixedDate(2026, 5, 31),
            baseline: plan.progressBaseline)
        XCTAssertEqual(progress.plannedToDateCents, 2_200_000)
        XCTAssertEqual(progress.plannedThisMonthCents, 200_000)

        // 月额未变时不冻结
        let untouched = SavingsPlan(name: "未改", monthlyCents: 300_000, initialCents: 0,
                                    startDate: anchor, totalMonths: 12,
                                    strategy: .demand, tier: .stateOwned)
        untouched.freezeBaselineIfNeeded(previousMonthlyCents: 300_000, monthsElapsed: 5)
        XCTAssertNil(untouched.baselinePlannedCents)
        // 未开始（elapsed=0）也不冻结
        untouched.freezeBaselineIfNeeded(previousMonthlyCents: 100_000, monthsElapsed: 0)
        XCTAssertNil(untouched.baselinePlannedCents)
    }

    // MARK: - 主计划轮：储蓄池 / 主备用方案 / 备份 v6

    /// 旧库无主标记 → 最早创建者为主；重复执行幂等；不移动任何记录。
    func testEnsurePrimaryPicksEarliestAndIsIdempotent() throws {
        let context = try makeContext()
        let older = SavingsPlan(name: "较早", monthlyCents: 100_000, initialCents: 0,
                                startDate: Date(), totalMonths: 12,
                                strategy: .demand, tier: .stateOwned)
        older.createdAt = fixedDate(2025, 6, 1)
        let newer = SavingsPlan(name: "较晚", monthlyCents: 100_000, initialCents: 0,
                                startDate: Date(), totalMonths: 12,
                                strategy: .demand, tier: .stateOwned)
        newer.createdAt = fixedDate(2026, 1, 1)
        context.insert(older)
        context.insert(newer)
        context.insert(SavingsContribution(planUUID: newer.uuid, amountCents: 100_000,
                                           contributionDate: fixedDate(2026, 1, 5)))
        try context.save()

        XCTAssertTrue(LedgerStore.SavingsPlans.ensurePrimary(context: context))
        XCTAssertEqual(older.isPrimaryPlan, true, "最早创建者成为主计划")
        XCTAssertEqual(newer.isPrimaryPlan, false)
        // 幂等：再跑一次无改动
        XCTAssertFalse(LedgerStore.SavingsPlans.ensurePrimary(context: context))
        // 记录没动
        XCTAssertEqual(LedgerStore.SavingsPlans.contributions(of: newer.uuid, context: context).count, 1)
    }

    /// 切主计划：记录（储蓄池）随主计划转移，池子金额不变。
    func testMakePrimaryMovesContributionsToNewPrimary() throws {
        let context = try makeContext()
        let primary = SavingsPlan(name: "主", monthlyCents: 500_000, initialCents: 2_000_000,
                                  startDate: Date(), totalMonths: 12,
                                  strategy: .monthlySlip1Y, tier: .stateOwned, bank: .icbc)
        primary.isPrimary = true
        let backupPlan = SavingsPlan(name: "备", monthlyCents: 300_000, initialCents: 0,
                                     startDate: Date(), totalMonths: 24,
                                     strategy: .threeYearLock, tier: .stateOwned, bank: .cmb)
        context.insert(primary)
        context.insert(backupPlan)
        context.insert(SavingsContribution(planUUID: primary.uuid, amountCents: 500_000,
                                           contributionDate: fixedDate(2026, 1, 5)))
        try context.save()

        XCTAssertEqual(LedgerStore.SavingsPlans.poolCents(context: context), 2_500_000)
        LedgerStore.SavingsPlans.makePrimary(backupPlan, context: context)
        XCTAssertTrue(backupPlan.isPrimaryPlan)
        XCTAssertFalse(primary.isPrimaryPlan)
        // 记录转移：原计划 0 笔、新主 1 笔；池子金额不变（同一笔钱）
        XCTAssertEqual(LedgerStore.SavingsPlans.contributions(of: primary.uuid, context: context).count, 0)
        let moved = LedgerStore.SavingsPlans.contributions(of: backupPlan.uuid, context: context)
        XCTAssertEqual(moved.count, 1)
        XCTAssertEqual(LedgerStore.SavingsPlans.poolCents(context: context), 2_500_000)
    }

    /// 删除主计划并指定继任：先切主（记录转移）再删旧主，历史一笔不丢。
    func testDeletePrimaryPromotesSuccessorKeepsRecords() throws {
        let context = try makeContext()
        let primary = SavingsPlan(name: "旧主", monthlyCents: 500_000, initialCents: 1_000_000,
                                  startDate: Date(), totalMonths: 12,
                                  strategy: .demand, tier: .stateOwned)
        primary.isPrimary = true
        let successor = SavingsPlan(name: "继任", monthlyCents: 500_000, initialCents: 0,
                                    startDate: Date(), totalMonths: 12,
                                    strategy: .demand, tier: .stateOwned)
        context.insert(primary)
        context.insert(successor)
        context.insert(SavingsContribution(planUUID: primary.uuid, amountCents: 700_000,
                                           contributionDate: fixedDate(2026, 2, 5)))
        try context.save()

        LedgerStore.SavingsPlans.deletePrimary(primary, promoting: successor, context: context)
        XCTAssertEqual(try context.fetch(LedgerStore.SavingsPlans.plans()).count, 1)
        XCTAssertTrue(successor.isPrimaryPlan)
        let records = LedgerStore.SavingsPlans.contributions(of: successor.uuid, context: context)
        XCTAssertEqual(records.count, 1, "存入历史随储蓄池转移到继任主计划")
        XCTAssertEqual(LedgerStore.SavingsPlans.poolCents(context: context), 1_700_000)
    }

    /// 旧版备用方案独立资金并入：记录改挂主计划、本金转为一条可见记录并清零该方案本金。
    func testMergeLegacyFundsMovesRecordsAndConvertsInitial() throws {
        let context = try makeContext()
        let primary = SavingsPlan(name: "主", monthlyCents: 200_000, initialCents: 0,
                                  startDate: Date(), totalMonths: 12,
                                  strategy: .demand, tier: .stateOwned)
        primary.isPrimary = true
        let legacy = SavingsPlan(name: "旧计划", monthlyCents: 0, initialCents: 800_000,
                                 startDate: fixedDate(2025, 6, 1), totalMonths: 24,
                                 strategy: .threeYearLock, tier: .stateOwned)
        context.insert(primary)
        context.insert(legacy)
        context.insert(SavingsContribution(planUUID: legacy.uuid, amountCents: 300_000,
                                           contributionDate: fixedDate(2025, 7, 2), note: "旧记录"))
        try context.save()

        LedgerStore.SavingsPlans.mergeLegacyFunds(of: legacy, context: context)
        // 记录改挂主计划：旧计划 0 笔，主计划 1 条旧记录 + 1 条本金转记录
        XCTAssertEqual(LedgerStore.SavingsPlans.contributions(of: legacy.uuid, context: context).count, 0)
        let merged = LedgerStore.SavingsPlans.contributions(of: primary.uuid, context: context)
        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(legacy.initialCents, 0, "并入后旧计划本金清零")
        let converted = merged.first { $0.amountCents == 800_000 }
        XCTAssertNotNil(converted)
        XCTAssertTrue(converted?.note?.contains("旧计划") ?? false, "本金转记录备注注明来源")
        XCTAssertEqual(LedgerStore.SavingsPlans.poolCents(context: context), 1_100_000)
    }

    /// v6 备份携带主标记；v5 备份无主标记 → 恢复后 ensurePrimary 以最早者为主。
    func testBackupV6CarriesIsPrimaryAndRestoreEnsuresPrimary() throws {
        let context = try makeContext()
        let primary = SavingsPlan(name: "主", monthlyCents: 100_000, initialCents: 0,
                                  startDate: Date(), totalMonths: 12,
                                  strategy: .demand, tier: .stateOwned)
        primary.isPrimary = true
        primary.createdAt = fixedDate(2026, 1, 1)
        let backupPlan = SavingsPlan(name: "备", monthlyCents: 100_000, initialCents: 0,
                                     startDate: Date(), totalMonths: 12,
                                     strategy: .demand, tier: .stateOwned)
        backupPlan.createdAt = fixedDate(2025, 1, 1)
        context.insert(primary)
        context.insert(backupPlan)
        try context.save()

        let url = try XCTUnwrap(BackupStore.export(transactions: [], budgets: [], rules: [],
                                                    accounts: [], recurringBills: [],
                                                    savingsPlans: [primary, backupPlan],
                                                    savingsContributions: []))
        let backup = try XCTUnwrap(BackupStore.decode(Data(contentsOf: url)))
        XCTAssertEqual(backup.savingsPlans?.count, 2)

        // 恢复到新容器：主标记随 uuid 走，不因 createdAt 被改写
        let target = try makeContext()
        BackupStore.restore(backup, context: target)
        let restored = try target.fetch(LedgerStore.SavingsPlans.plans())
        XCTAssertEqual(restored.count, 2)
        let restoredPrimary = restored.first { $0.isPrimaryPlan }
        XCTAssertEqual(restoredPrimary?.name, "主")

        // v5 旧备份（手工构造，无 isPrimary 键）→ 恢复后最早的为主
        let v5JSON = """
        {"formatVersion":5,"exportedAt":"2026-01-01T08:00:00Z",
         "transactions":[],"budgets":[],"merchantRules":[],
         "savingsPlans":[{"uuid":"11111111-2222-3333-4444-555555555555",
           "name":"五号","monthlyCents":100000,"initialCents":0,
           "startDate":"2026-01-01T00:00:00Z","totalMonths":12,
           "strategy":"demand","tier":"stateOwned",
           "createdAt":"2025-01-01T00:00:00Z","updatedAt":"2025-01-01T00:00:00Z"},
          {"uuid":"22222222-2222-3333-4444-555555555555",
           "name":"六号","monthlyCents":100000,"initialCents":0,
           "startDate":"2026-01-01T00:00:00Z","totalMonths":12,
           "strategy":"demand","tier":"stateOwned",
           "createdAt":"2026-01-01T00:00:00Z","updatedAt":"2026-01-01T00:00:00Z"}]}
        """
        let v5 = try XCTUnwrap(BackupStore.decode(Data(v5JSON.utf8)))
        let v5Target = try makeContext()
        BackupStore.restore(v5, context: v5Target)
        let v5Plans = try v5Target.fetch(LedgerStore.SavingsPlans.plans())
        let v5Primary = v5Plans.first { $0.isPrimaryPlan }
        XCTAssertEqual(v5Primary?.name, "五号", "v5 备份无主标记 → 最早创建者为主")
    }

    /// 备用方案的情景输入：初始本金替换为主计划储蓄池实时值（同一笔钱不重复计算）。
    func testScenarioInputUsesPool() throws {
        let context = try makeContext()
        let primary = SavingsPlan(name: "主", monthlyCents: 500_000, initialCents: 2_000_000,
                                  startDate: Date(), totalMonths: 12,
                                  strategy: .monthlySlip1Y, tier: .stateOwned, bank: .icbc)
        primary.isPrimary = true
        let scenario = SavingsPlan(name: "备", monthlyCents: 300_000, initialCents: 0,
                                   startDate: Date(), totalMonths: 12,
                                   strategy: .threeYearLock, tier: .stateOwned, bank: .icbc)
        context.insert(primary)
        context.insert(scenario)
        context.insert(SavingsContribution(planUUID: primary.uuid, amountCents: 400_000,
                                           contributionDate: fixedDate(2026, 1, 5)))
        try context.save()

        let pool = LedgerStore.SavingsPlans.poolCents(context: context)
        XCTAssertEqual(pool, 2_400_000)
        let input = scenario.scenarioInput(poolCents: pool)
        XCTAssertEqual(input.initialCents, 2_400_000, "备用方案用储蓄池做模拟起点")
        XCTAssertEqual(input.monthlyCents, 300_000)
        XCTAssertEqual(input.newDepositRateBp, SavingsBank.icbc.rateBp(term: .y3))
        // 主计划自身的 input 不变
        XCTAssertEqual(primary.input.initialCents, 2_000_000)
    }

    /// 复审 R1：重复切换主计划幂等——储蓄池金额与存入记录数守恒，不产生重复转移。
    func testSwitchPrimaryTwiceIsIdempotent() throws {
        let context = try makeContext()
        let primary = SavingsPlan(name: "主", monthlyCents: 500_000, initialCents: 2_000_000,
                                  startDate: Date(), totalMonths: 12,
                                  strategy: .monthlySlip1Y, tier: .stateOwned, bank: .icbc)
        primary.isPrimary = true
        let backupPlan = SavingsPlan(name: "备", monthlyCents: 300_000, initialCents: 500_000,
                                     startDate: Date(), totalMonths: 24,
                                     strategy: .threeYearLock, tier: .stateOwned, bank: .cmb)
        context.insert(primary)
        context.insert(backupPlan)
        context.insert(SavingsContribution(planUUID: primary.uuid, amountCents: 400_000,
                                           contributionDate: fixedDate(2026, 1, 5)))
        try context.save()

        LedgerStore.SavingsPlans.makePrimary(backupPlan, context: context)
        XCTAssertEqual(LedgerStore.SavingsPlans.poolCents(context: context), 2_900_000,
                       "切换后池 = 旧主本金 200 万 + 旧主记录 40 万 + 备用旧本金 50 万（一并计入，UI 弹窗已披露）")
        // 重复切到同一目标：无动作、无变化
        LedgerStore.SavingsPlans.makePrimary(backupPlan, context: context)
        XCTAssertEqual(LedgerStore.SavingsPlans.poolCents(context: context), 2_900_000)
        XCTAssertEqual(LedgerStore.SavingsPlans.contributions(of: backupPlan.uuid, context: context).count, 1)
        // 切回旧主：池守恒、记录随池转移
        LedgerStore.SavingsPlans.makePrimary(primary, context: context)
        XCTAssertTrue(primary.isPrimaryPlan)
        XCTAssertFalse(backupPlan.isPrimaryPlan)
        XCTAssertEqual(LedgerStore.SavingsPlans.poolCents(context: context), 2_900_000, "切回后池守恒")
        XCTAssertEqual(LedgerStore.SavingsPlans.contributions(of: primary.uuid, context: context).count, 1)
        XCTAssertEqual(LedgerStore.SavingsPlans.contributions(of: backupPlan.uuid, context: context).count, 0)
        XCTAssertEqual(backupPlan.initialCents, 0, "备用方案本金已随切换并入池，不留重复计算")
        XCTAssertEqual(primary.initialCents, 2_500_000)
    }

    /// 复审 R1：切换主计划 → 导出 v6 → 恢复到新库：主标记、记录归属与池金额完全一致。
    func testSwitchPrimaryThenBackupRoundTripConsistent() throws {
        let context = try makeContext()
        let primary = SavingsPlan(name: "甲", monthlyCents: 500_000, initialCents: 2_000_000,
                                  startDate: Date(), totalMonths: 12,
                                  strategy: .demand, tier: .stateOwned)
        primary.isPrimary = true
        let backupPlan = SavingsPlan(name: "乙", monthlyCents: 300_000, initialCents: 0,
                                     startDate: Date(), totalMonths: 24,
                                     strategy: .demand, tier: .stateOwned)
        context.insert(primary)
        context.insert(backupPlan)
        context.insert(SavingsContribution(planUUID: primary.uuid, amountCents: 700_000,
                                           contributionDate: fixedDate(2026, 2, 5)))
        try context.save()
        LedgerStore.SavingsPlans.makePrimary(backupPlan, context: context)

        let url = try XCTUnwrap(BackupStore.export(transactions: [], budgets: [], rules: [],
                                                    accounts: [], recurringBills: [],
                                                    savingsPlans: try context.fetch(LedgerStore.SavingsPlans.plans()),
                                                    savingsContributions: (try? context.fetch(FetchDescriptor<SavingsContribution>())) ?? []))
        let backup = try XCTUnwrap(BackupStore.decode(Data(contentsOf: url)))
        let target = try makeContext()
        BackupStore.restore(backup, context: target)

        let restored = try target.fetch(LedgerStore.SavingsPlans.plans())
        XCTAssertEqual(restored.count, 2)
        XCTAssertEqual(restored.first { $0.isPrimaryPlan }?.name, "乙", "主标记随 uuid 恢复")
        let restoredYi = restored.first { $0.name == "乙" }
        XCTAssertEqual(restoredYi?.initialCents, 2_000_000, "转移后的本金随恢复保留")
        XCTAssertEqual(LedgerStore.SavingsPlans.contributions(of: restoredYi!.uuid, context: target).count, 1)
        XCTAssertEqual(LedgerStore.SavingsPlans.poolCents(context: target), 2_700_000, "恢复后池守恒")
    }
}
