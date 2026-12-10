import XCTest
@testable import LedgerCore

/// 储蓄池 / 主计划迁移 / 实际累计曲线 / 里程碑 / 储蓄能力参考 / 消费节律（主计划轮）。
final class SavingsPoolTests: XCTestCase {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func plan(_ id: String, created: Date, start: Date? = nil, primary: Bool = false,
                      initial: Int64 = 0, records: Int = 0, name: String = "计划") -> SavingsPlanSnapshot {
        SavingsPlanSnapshot(id: UUID(uuidString: id)!, name: name, createdAt: created,
                            startDate: start ?? created, isPrimary: primary,
                            initialCents: initial, contributionCount: records)
    }

    private let idA = "00000000-0000-0000-0000-00000000000A"
    private let idB = "00000000-0000-0000-0000-00000000000B"
    private let idC = "00000000-0000-0000-0000-00000000000C"

    // MARK: 储蓄池

    func testPoolCentsSumsInitialAndAllContributions() {
        let pool = SavingsPoolMath.poolCents(initialCents: 2_000_000, contributions: [
            SavingsContributionEntry(date: date(2026, 1, 5), amountCents: 500_000),
            SavingsContributionEntry(date: date(2025, 12, 5), amountCents: 200_000),   // 区间外也是真钱
            SavingsContributionEntry(date: date(2026, 2, 5), amountCents: -100),       // 脏数据忽略
        ])
        XCTAssertEqual(pool, 2_700_000)
        XCTAssertEqual(SavingsPoolMath.poolCents(initialCents: -5, contributions: []), 0)
        XCTAssertEqual(SavingsPoolMath.poolCents(initialCents: Int64.max, contributions: [
            SavingsContributionEntry(date: Date(), amountCents: 1)]), Int64.max)
    }

    // MARK: ensurePrimary（幂等、绝不动钱）

    func testEnsurePrimaryEmptyAndAlreadyOne() {
        XCTAssertEqual(SavingsPoolMigration.ensurePrimaryActions(plans: []), [])
        let plans = [plan(idA, created: date(2026, 1, 1), primary: true), plan(idB, created: date(2026, 2, 1))]
        XCTAssertEqual(SavingsPoolMigration.ensurePrimaryActions(plans: plans), [])
    }

    func testEnsurePrimaryPicksEarliestCreatedWithUUIDTieBreak() {
        let plans = [plan(idC, created: date(2026, 3, 1), initial: 999, records: 5),
                     plan(idB, created: date(2026, 1, 1)),
                     plan(idA, created: date(2026, 1, 1))]
        let actions = SavingsPoolMigration.ensurePrimaryActions(plans: plans)
        XCTAssertEqual(actions, [.setPrimary(UUID(uuidString: idA)!)] as [SavingsPoolAction], "同 createdAt 按 uuid 升序；不移动任何记录/资金")
    }

    func testEnsurePrimaryResolvesDuplicatesKeepingEarliest() {
        let plans = [plan(idA, created: date(2026, 2, 1), primary: true),
                     plan(idB, created: date(2026, 1, 1), primary: true),
                     plan(idC, created: date(2026, 3, 1), primary: true)]
        let actions = SavingsPoolMigration.ensurePrimaryActions(plans: plans)
        XCTAssertEqual(actions, [.clearPrimary(UUID(uuidString: idA)!), .clearPrimary(UUID(uuidString: idC)!)] as [SavingsPoolAction])
    }

    func testEnsurePrimaryIdempotentAfterApplying() {
        var plans = [plan(idA, created: date(2026, 1, 1)), plan(idB, created: date(2026, 2, 1))]
        let first = SavingsPoolMigration.ensurePrimaryActions(plans: plans)
        XCTAssertEqual(first.count, 1)
        plans[0] = plan(idA, created: date(2026, 1, 1), primary: true)
        XCTAssertEqual(SavingsPoolMigration.ensurePrimaryActions(plans: plans), [])
    }

    // MARK: 切换主计划：记录随储蓄池转移

    func testSwitchPrimaryMovesContributionsToNewPrimary() {
        let a = UUID(uuidString: idA)!, b = UUID(uuidString: idB)!
        let plans = [plan(idA, created: date(2026, 1, 1), primary: true, records: 3),
                     plan(idB, created: date(2026, 2, 1))]
        XCTAssertEqual(SavingsPoolMigration.switchPrimaryActions(plans: plans, to: b),
                       [.clearPrimary(a), .moveContributions(from: a, to: b), .setPrimary(b)] as [SavingsPoolAction])
    }

    /// 储蓄池整体转移：旧主计划的初始本金也要随主计划搬走（并到新主本金上）。
    func testSwitchPrimaryAlsoTransfersInitial() {
        let a = UUID(uuidString: idA)!, b = UUID(uuidString: idB)!
        let plans = [plan(idA, created: date(2026, 1, 1), primary: true, initial: 2_000_000, records: 3),
                     plan(idB, created: date(2026, 2, 1), initial: 500_000)]
        XCTAssertEqual(SavingsPoolMigration.switchPrimaryActions(plans: plans, to: b),
                       [.clearPrimary(a), .moveInitial(from: a, to: b),
                        .moveContributions(from: a, to: b), .setPrimary(b)] as [SavingsPoolAction])
    }

    func testSwitchPrimaryWithoutContributionsSkipsMove() {
        let a = UUID(uuidString: idA)!, b = UUID(uuidString: idB)!
        let plans = [plan(idA, created: date(2026, 1, 1), primary: true), plan(idB, created: date(2026, 2, 1))]
        XCTAssertEqual(SavingsPoolMigration.switchPrimaryActions(plans: plans, to: b),
                       [.clearPrimary(a), .setPrimary(b)] as [SavingsPoolAction])
    }

    func testSwitchPrimaryNoOps() {
        let a = UUID(uuidString: idA)!
        let plans = [plan(idA, created: date(2026, 1, 1), primary: true, records: 2), plan(idB, created: date(2026, 2, 1))]
        XCTAssertEqual(SavingsPoolMigration.switchPrimaryActions(plans: plans, to: a), [], "已是主计划")
        XCTAssertEqual(SavingsPoolMigration.switchPrimaryActions(plans: plans, to: UUID(uuidString: idC)!), [], "目标不存在")
        // 无主计划（异常态）→ 只设主，不移动
        let noPrimary = [plan(idA, created: date(2026, 1, 1), records: 2), plan(idB, created: date(2026, 2, 1))]
        XCTAssertEqual(SavingsPoolMigration.switchPrimaryActions(plans: noPrimary, to: UUID(uuidString: idB)!),
                       [.setPrimary(UUID(uuidString: idB)!)] as [SavingsPoolAction])
    }

    // MARK: 旧版独立资金并入（仅用户确认后）

    func testMergeLegacyFundsConvertsInitialAndMovesRecords() {
        let primary = plan(idA, created: date(2026, 1, 1), primary: true)
        let backup = plan(idB, created: date(2025, 6, 1), start: date(2025, 6, 1), initial: 1_000_000,
                          records: 2, name: "旧的三年定期")
        let actions = SavingsPoolMigration.mergeLegacyFundsActions(backup: backup, primary: primary)
        XCTAssertEqual(actions.count, 2)
        XCTAssertEqual(actions[0], SavingsPoolAction.moveContributions(from: backup.id, to: primary.id))
        guard case let .convertInitialToContribution(planID, toPrimary, amount, convertDate, note) = actions[1] else {
            return XCTFail("应生成本金转记录动作")
        }
        XCTAssertEqual(planID, backup.id)
        XCTAssertEqual(toPrimary, primary.id)
        XCTAssertEqual(amount, 1_000_000)
        XCTAssertEqual(convertDate, date(2025, 6, 1))
        XCTAssertTrue(note.contains("旧的三年定期"))
        XCTAssertTrue(SavingsPoolMigration.hasLegacyFunds(backup))
    }

    func testMergeLegacyFundsNoOps() {
        let primary = plan(idA, created: date(2026, 1, 1), primary: true)
        let clean = plan(idB, created: date(2026, 2, 1))
        XCTAssertEqual(SavingsPoolMigration.mergeLegacyFundsActions(backup: clean, primary: primary), [])
        XCTAssertFalse(SavingsPoolMigration.hasLegacyFunds(clean))
        // 目标不是主 / 备用其实是主 → 拒绝
        let notPrimary = plan(idC, created: date(2026, 3, 1))
        let rich = plan(idB, created: date(2026, 2, 1), initial: 100, records: 1)
        XCTAssertEqual(SavingsPoolMigration.mergeLegacyFundsActions(backup: rich, primary: notPrimary), [])
        XCTAssertEqual(SavingsPoolMigration.mergeLegacyFundsActions(backup: primary, primary: primary), [])
    }

    // MARK: 实际累计曲线

    func testActualSeriesCumulativeWithinRangeOnly() {
        let anchor = date(2026, 1, 1, hour: 0)
        let records = [
            SavingsContributionEntry(date: date(2026, 1, 20), amountCents: 5_000),
            SavingsContributionEntry(date: date(2026, 2, 3), amountCents: 3_000),
            SavingsContributionEntry(date: date(2025, 12, 31), amountCents: 99_900),   // 开始前，不计
            SavingsContributionEntry(date: date(2026, 2, 10), amountCents: -1),       // 脏数据
        ]
        let series = SavingsActualSeries.cumulative(anchor: anchor, totalMonths: 12, initialCents: 10_000,
                                                    contributions: records, asOf: date(2026, 3, 15),
                                                    calendar: calendar)
        XCTAssertEqual(series.map(\.monthIndex), [0, 1, 2])
        XCTAssertEqual(series.map(\.cumulativeCents), [15_000, 18_000, 18_000])
    }

    func testActualSeriesBoundaries() {
        let anchor = date(2026, 1, 1, hour: 0)
        // 未开始 → 空
        XCTAssertTrue(SavingsActualSeries.cumulative(anchor: anchor, totalMonths: 12, initialCents: 100,
                                                     contributions: [], asOf: date(2025, 12, 31),
                                                     calendar: calendar).isEmpty)
        // 已结束 → 钳到规划期末（12 个点），结束后的记录不计
        let late = [SavingsContributionEntry(date: date(2027, 3, 1), amountCents: 1_000)]
        let ended = SavingsActualSeries.cumulative(anchor: anchor, totalMonths: 12, initialCents: 100,
                                                   contributions: late, asOf: date(2027, 6, 1), calendar: calendar)
        XCTAssertEqual(ended.count, 12)
        XCTAssertEqual(ended.last?.cumulativeCents, 100)
        // 规划期 1 个月，当月 → 1 个点
        let one = SavingsActualSeries.cumulative(anchor: anchor, totalMonths: 1, initialCents: 0,
                                                 contributions: [SavingsContributionEntry(date: date(2026, 1, 2), amountCents: 7)],
                                                 asOf: date(2026, 1, 31), calendar: calendar)
        XCTAssertEqual(one, [SavingsActualPoint(monthIndex: 0, cumulativeCents: 7)])
    }

    // MARK: 里程碑

    func testTargetReachMonthIndex() {
        let input = SavingsInput.make(strategy: .demand, bank: .icbc, initialCents: 0, monthlyCents: 100_00, totalMonths: 12)
        let points = SavingsProjector.project(input).points
        // 活期每月 100 元：第 3 个月末总资产 ≥ 300 元（index 2）
        XCTAssertEqual(SavingsMilestones.targetReachMonthIndex(points: points, targetCents: 300_00), 2)
        XCTAssertNil(SavingsMilestones.targetReachMonthIndex(points: points, targetCents: 100_000_00), "达不到 → nil")
        XCTAssertNil(SavingsMilestones.targetReachMonthIndex(points: points, targetCents: 0))
    }

    func testMonthIndexRelativeToAnchor() {
        let anchor = date(2026, 1, 1)
        XCTAssertEqual(SavingsMilestones.monthIndex(of: date(2026, 1, 31), anchor: anchor, calendar: calendar), 0)
        XCTAssertEqual(SavingsMilestones.monthIndex(of: date(2026, 12, 1), anchor: anchor, calendar: calendar), 11)
        XCTAssertEqual(SavingsMilestones.monthIndex(of: date(2027, 1, 1), anchor: anchor, calendar: calendar), 12)
        XCTAssertEqual(SavingsMilestones.monthIndex(of: date(2025, 11, 15), anchor: anchor, calendar: calendar), -2)
        XCTAssertEqual(SavingsMilestones.depositInsuranceLimitCents, 50_000_000)
    }

    // MARK: 储蓄能力参考（收支联动）

    func testCapacityWithinAndAboveBalance() {
        let months = Array(repeating: SavingsCapacityMonth(incomeCents: 1_000_000, expenseCents: 700_000), count: 3)
        let within = SavingsCapacity.evaluate(months: months, monthlyCents: 200_000)
        XCTAssertEqual(within.monthsUsed, 3)
        XCTAssertEqual(within.averageBalanceCents, 300_000)
        XCTAssertEqual(within.verdict, .withinBalance(shareBp: 6_666))
        XCTAssertFalse(within.isVolatile)
        let text = SavingsCapacity.summaryText(within, monthlyCents: 200_000)
        XCTAssertTrue(text?.contains("66%") ?? false)
        XCTAssertTrue(text?.contains("仅供参考") ?? false)
        XCTAssertFalse(text?.contains("存不起") ?? true)

        let above = SavingsCapacity.evaluate(months: months, monthlyCents: 400_000)
        XCTAssertEqual(above.verdict, .aboveBalance(shareBp: 13_333))
        XCTAssertTrue(SavingsCapacity.summaryText(above, monthlyCents: 400_000)?.contains("高于记账结余") ?? false)
    }

    func testCapacityEdgeVerdicts() {
        // 数据不足：只有 1 个有数据的月（第 2 个月全 0 被剔除）
        let sparse = [SavingsCapacityMonth(incomeCents: 100, expenseCents: 50), SavingsCapacityMonth(incomeCents: 0, expenseCents: 0)]
        let insufficient = SavingsCapacity.evaluate(months: sparse, monthlyCents: 10)
        XCTAssertEqual(insufficient.verdict, .insufficientData)
        XCTAssertEqual(insufficient.monthsUsed, 1)
        XCTAssertEqual(insufficient.monthsSkipped, 1, "无记录月计入剔除数（幸存者偏差披露）")
        XCTAssertNil(SavingsCapacity.summaryText(insufficient, monthlyCents: 10))
        // 无收入
        let noIncome = SavingsCapacity.evaluate(months: [SavingsCapacityMonth(incomeCents: 0, expenseCents: 500),
                                                         SavingsCapacityMonth(incomeCents: 0, expenseCents: 700)], monthlyCents: 10)
        XCTAssertEqual(noIncome.verdict, .noIncome)
        XCTAssertTrue(SavingsCapacity.summaryText(noIncome, monthlyCents: 10)?.contains("没有收入记录") ?? false)
        // 负结余
        let negative = SavingsCapacity.evaluate(months: [SavingsCapacityMonth(incomeCents: 100, expenseCents: 500),
                                                         SavingsCapacityMonth(incomeCents: 100, expenseCents: 700)], monthlyCents: 10)
        XCTAssertEqual(negative.verdict, .negativeBalance)
        // 波动：结余 1000 / 5000 / 9000 → 均 5000，极差 8000 > 5000
        let volatile = SavingsCapacity.evaluate(months: [SavingsCapacityMonth(incomeCents: 10_000, expenseCents: 9_000),
                                                         SavingsCapacityMonth(incomeCents: 10_000, expenseCents: 5_000),
                                                         SavingsCapacityMonth(incomeCents: 10_000, expenseCents: 1_000)], monthlyCents: 100)
        XCTAssertTrue(volatile.isVolatile)
        XCTAssertTrue(SavingsCapacity.summaryText(volatile, monthlyCents: 100)?.contains("波动较大") ?? false)
        XCTAssertEqual(SavingsCapacity.percentText(bp: Int.max), ">999%")
        XCTAssertEqual(SavingsCapacity.percentText(bp: 123_456), ">999%")
        XCTAssertEqual(SavingsCapacity.percentText(bp: 12_050), "120%")
    }

    // MARK: 消费节律

    func testSpendingRhythmWeekdayWeekendAveragesUpToToday() {
        // 2026-10-01 周四；10-03 周六、10-04 周日；asOf 10-05 周一 → 工作日 3 天、周末 2 天
        let aggregates: [Date: DayAggregate] = [
            calendar.startOfDay(for: date(2026, 10, 1)): DayAggregate(expenseCents: 300_00, incomeCents: 0, count: 2),
            calendar.startOfDay(for: date(2026, 10, 3)): DayAggregate(expenseCents: 400_00, incomeCents: 0, count: 1),
            calendar.startOfDay(for: date(2026, 10, 20)): DayAggregate(expenseCents: 9_999_00, incomeCents: 0, count: 1), // 未来，不计
        ]
        let rhythm = LedgerAggregator.spendingRhythm(dayAggregates: aggregates, year: 2026, month: 10,
                                                     asOf: date(2026, 10, 5), calendar: calendar)
        XCTAssertEqual(rhythm?.weekdayDays, 3)
        XCTAssertEqual(rhythm?.weekendDays, 2)
        XCTAssertEqual(rhythm?.weekdayAverageCents, 100_00)
        XCTAssertEqual(rhythm?.weekendAverageCents, 200_00)
        XCTAssertEqual(rhythm?.peakDay, calendar.startOfDay(for: date(2026, 10, 3)))
        XCTAssertEqual(rhythm?.peakCents, 400_00)
        XCTAssertEqual(rhythm?.activeDays, 2)
    }

    func testSpendingRhythmHistoricalMonthAndEmpty() {
        // 2026-09：30 天，8 个周末日、22 个工作日；单笔 2200 元在 9-15（周二）
        let aggregates = [calendar.startOfDay(for: date(2026, 9, 15)): DayAggregate(expenseCents: 2_200_00, incomeCents: 0, count: 1)]
        let rhythm = LedgerAggregator.spendingRhythm(dayAggregates: aggregates, year: 2026, month: 9,
                                                     asOf: date(2026, 10, 23), calendar: calendar)
        XCTAssertEqual(rhythm?.weekdayDays, 22)
        XCTAssertEqual(rhythm?.weekendDays, 8)
        XCTAssertEqual(rhythm?.weekdayAverageCents, 100_00)
        XCTAssertEqual(rhythm?.weekendAverageCents, 0)
        // 月份还没开始 / 没有支出 → nil
        XCTAssertNil(LedgerAggregator.spendingRhythm(dayAggregates: aggregates, year: 2026, month: 11,
                                                     asOf: date(2026, 10, 23), calendar: calendar))
        XCTAssertNil(LedgerAggregator.spendingRhythm(dayAggregates: [:], year: 2026, month: 9,
                                                     asOf: date(2026, 10, 23), calendar: calendar))
    }

    /// 复审 R1：剔除无记录月必须在文案中披露（幸存者偏差）。
    func testCapacityDisclosesSkippedMonths() {
        let months = [SavingsCapacityMonth(incomeCents: 1_000_000, expenseCents: 700_000),
                      SavingsCapacityMonth(incomeCents: 900_000, expenseCents: 600_000),
                      SavingsCapacityMonth(incomeCents: 0, expenseCents: 0)]
        let reference = SavingsCapacity.evaluate(months: months, monthlyCents: 200_000)
        XCTAssertEqual(reference.monthsUsed, 2)
        XCTAssertEqual(reference.monthsSkipped, 1)
        let text = SavingsCapacity.summaryText(reference, monthlyCents: 200_000)
        XCTAssertTrue(text?.contains("1 个月没有记账记录") ?? false, text ?? "nil")
    }
}
