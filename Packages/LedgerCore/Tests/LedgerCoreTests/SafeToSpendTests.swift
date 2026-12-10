import XCTest
@testable import LedgerCore

/// Stage 44 安全可花：发薪周期计算 + 主公式口径（主线收入 − 已花含大额 − 未来固定预留）。
/// 语义基线（docs/05 §5）：透明性第一——大额如实扣减单列、旁路收入不混入主数字、
/// 手动标记永远优先于分类推断、未来日期收支不预扣、透支负数如实返回。
final class SafeToSpendTests: XCTestCase {

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return c
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        var comps = DateComponents()
        comps.year = 2026; comps.month = month; comps.day = day; comps.hour = hour
        return calendar.date(from: comps)!
    }

    private func entry(_ type: TxnType, _ cents: Int64, category: String? = nil,
                       date: Date, excludeFromStats: Bool = false, excludeFromBudget: Bool = false,
                       isRefund: Bool = false, relatedID: UUID? = nil,
                       mark: Bool? = nil, id: UUID = UUID()) -> LedgerEntry {
        LedgerEntry(id: id, type: type, amountCents: cents, categoryName: category,
                    transactionDate: date, isRefund: isRefund, relatedID: relatedID,
                    excludeFromStats: excludeFromStats, excludeFromBudget: excludeFromBudget,
                    safeToSpendMark: mark)
    }

    private func bill(_ name: String, _ cents: Int64, monthly day: Int,
                      start: Date, effective: Date? = nil, end: Date? = nil) -> SafeToSpend.BillTemplate {
        SafeToSpend.BillTemplate(id: UUID(), name: name, amountCents: cents,
                                 rule: .monthly(day), startDate: start,
                                 endDate: end, effectiveFrom: effective ?? start)
    }

    private func summary(_ entries: [LedgerEntry], bills: [SafeToSpend.BillTemplate] = [],
                         recorded: Set<SafeToSpend.RecordedOccurrence> = [],
                         payDay: Int = 10, now: Date) -> SafeToSpend.Summary? {
        SafeToSpend.summary(entries: entries, bills: bills, recordedKeys: recorded,
                            payDay: payDay, now: now, calendar: calendar)
    }

    // MARK: - 周期计算

    func testCycleMidMonth() {
        // 12-15、发薪日 10：周期 = 12-10（含）→ 1-10（不含），剩 26 天（含今天）。
        let cycle = SafeToSpend.cycle(payDay: 10, now: date(12, 15), calendar: calendar)!
        XCTAssertEqual(calendar.startOfDay(for: cycle.start), date(12, 10, 0))
        XCTAssertEqual(calendar.startOfDay(for: cycle.end), calendar.date(from: DateComponents(year: 2027, month: 1, day: 10, hour: 0))!)
        XCTAssertEqual(cycle.daysLeft, 26)
        XCTAssertEqual(cycle.daysInCycle, 31)
    }

    func testCycleOnPaydayStartsToday() {
        // 今天就是发薪日：周期从今天开始，「含当天」。
        let cycle = SafeToSpend.cycle(payDay: 10, now: date(12, 10, 18), calendar: calendar)!
        XCTAssertEqual(calendar.startOfDay(for: cycle.start), date(12, 10, 0))
        XCTAssertEqual(cycle.daysLeft, 31)
    }

    func testCycleBeforePaydayRollsToPreviousMonth() {
        // 12-5、发薪日 10：本月中旬的发薪日还没到，周期 = 11-10 → 12-10。
        let cycle = SafeToSpend.cycle(payDay: 10, now: date(12, 5), calendar: calendar)!
        XCTAssertEqual(calendar.startOfDay(for: cycle.start), date(11, 10, 0))
        XCTAssertEqual(calendar.startOfDay(for: cycle.end), date(12, 10, 0))
        XCTAssertEqual(cycle.daysLeft, 5)
    }

    func testPaydayClampShortMonth() {
        // 31 号发薪：4 月只有 30 天 → 钳到 4-30；周期起点 3-31。
        let cycle = SafeToSpend.cycle(payDay: 31, now: date(4, 15), calendar: calendar)!
        XCTAssertEqual(calendar.startOfDay(for: cycle.start), date(3, 31, 0))
        XCTAssertEqual(calendar.startOfDay(for: cycle.end), date(4, 30, 0))
    }

    func testPaydayClampFebruary() {
        // 30 号发薪在 2 月：2026 平年 → 钳到 2-28。
        let cycle = SafeToSpend.cycle(payDay: 30, now: date(2, 10), calendar: calendar)!
        XCTAssertEqual(calendar.startOfDay(for: cycle.end), date(2, 28, 0))
        XCTAssertEqual(calendar.startOfDay(for: cycle.start), date(1, 30, 0))
    }

    func testPaydayOneOnMonthStart() {
        // 1 号发薪：周期恰好是一个自然月（12-1 → 1-1）。
        let cycle = SafeToSpend.cycle(payDay: 1, now: date(12, 20), calendar: calendar)!
        XCTAssertEqual(calendar.startOfDay(for: cycle.start), date(12, 1, 0))
        XCTAssertEqual(calendar.startOfDay(for: cycle.end), calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 0))!)
    }

    func testInvalidPaydayReturnsNil() {
        XCTAssertNil(SafeToSpend.cycle(payDay: 0, now: date(12, 10), calendar: calendar))
        XCTAssertNil(SafeToSpend.cycle(payDay: 32, now: date(12, 10), calendar: calendar))
        XCTAssertNil(SafeToSpend.cycle(payDay: -3, now: date(12, 10), calendar: calendar))
    }

    func testPaydayDateAnchoredFromMonthFirstNoDrift() {
        // 钳制日期再加一个月不得漂移：1/31 发薪，3 月的发薪日应是 3-31 而非 3-28。
        let march = SafeToSpend.paydayDate(inMonthOf: date(3, 15), payDay: 31, calendar: calendar)
        XCTAssertEqual(calendar.startOfDay(for: march), date(3, 31, 0))
    }

    // MARK: - 分类推断

    func testPayrollCategoryInference() {
        XCTAssertTrue(SafeToSpend.isPayrollCategory("工资"))
        XCTAssertTrue(SafeToSpend.isPayrollCategory("薪资"))
        XCTAssertTrue(SafeToSpend.isPayrollCategory("薪酬"))
        XCTAssertTrue(SafeToSpend.isPayrollCategory("薪金"))
        XCTAssertTrue(SafeToSpend.isPayrollCategory("年薪"))
        XCTAssertTrue(SafeToSpend.isPayrollCategory("月薪补贴"))
        XCTAssertFalse(SafeToSpend.isPayrollCategory("奖金"))
        XCTAssertFalse(SafeToSpend.isPayrollCategory("报销"))
        XCTAssertFalse(SafeToSpend.isPayrollCategory("红包"))
        XCTAssertFalse(SafeToSpend.isPayrollCategory("投资"))
        XCTAssertFalse(SafeToSpend.isPayrollCategory("其他"))
        XCTAssertFalse(SafeToSpend.isPayrollCategory(nil))
    }

    // MARK: - 主公式

    func testBasicFormulaSalaryInferredAsMainIncome() {
        let entries = [
            entry(.income, 1_200_000, category: "工资", date: date(12, 10)),
            entry(.expense, 200_000, category: "购物", date: date(12, 12)),
            entry(.expense, 21_00, category: "订阅", date: date(12, 14)),
        ]
        let s = summary(entries, now: date(12, 15))!
        XCTAssertEqual(s.incomeCents, 1_200_000, "工资类默认主线收入（无手动标记走推断）")
        XCTAssertEqual(s.spentCents, 202_100)
        XCTAssertEqual(s.bigTicketCents, 0)
        XCTAssertEqual(s.dailySpentCents, 202_100)
        XCTAssertEqual(s.reservedCents, 0)
        XCTAssertEqual(s.safeToSpendCents, 1_200_000 - 202_100)
        XCTAssertEqual(s.bypassIncomeCents, 0)
    }

    func testBonusDefaultsToBypass() {
        let entries = [
            entry(.income, 1_200_000, category: "工资", date: date(12, 10)),
            entry(.income, 800_000, category: "奖金", date: date(12, 12)),
            entry(.income, 42_000, category: "报销", date: date(12, 13)),
            entry(.expense, 100_000, category: "购物", date: date(12, 13)),
        ]
        let s = summary(entries, now: date(12, 14))!
        XCTAssertEqual(s.incomeCents, 1_200_000)
        XCTAssertEqual(s.bypassIncomeCents, 842_000, "奖金/报销默认旁路，不混进可花")
        XCTAssertEqual(s.safeToSpendCents, 1_200_000 - 100_000)
        XCTAssertEqual(s.incomes.filter { !$0.included }.count, 2, "旁路收入逐笔进明细")
        XCTAssertTrue(s.incomes.allSatisfy { $0.inferred }, "无手动标记时全部为推断态")
    }

    func testManualMarkOverridesInference() {
        let entries = [
            // 奖金手动计入；工资手动旁路——手动永远优先。
            entry(.income, 1_200_000, category: "工资", date: date(12, 10), mark: false),
            entry(.income, 800_000, category: "奖金", date: date(12, 11), mark: true),
        ]
        let s = summary(entries, now: date(12, 12))!
        XCTAssertEqual(s.incomeCents, 800_000)
        XCTAssertEqual(s.bypassIncomeCents, 1_200_000)
        XCTAssertFalse(s.incomes.first { $0.categoryName == "工资" }!.inferred)
        XCTAssertFalse(s.incomes.first { $0.categoryName == "奖金" }!.inferred)
    }

    func testBigTicketDeductedHonestlyAndListedSeparately() {
        let entries = [
            entry(.income, 1_200_000, category: "工资", date: date(12, 10)),
            entry(.expense, 360_000, category: "旅行", date: date(12, 15), excludeFromBudget: true),
            entry(.expense, 214_50, category: "餐饮", date: date(12, 16)),
        ]
        let s = summary(entries, now: date(12, 17))!
        XCTAssertEqual(s.spentCents, 381_450, "大额只是不进预算考核，可花口径照扣")
        XCTAssertEqual(s.bigTicketCents, 360_000, "大额单列让用户看到挤占")
        XCTAssertEqual(s.dailySpentCents, 21_450)
        XCTAssertEqual(s.safeToSpendCents, 1_200_000 - 381_450)
    }

    func testLinkedRefundNetsAgainstOwnBucket() {
        let originalID = UUID()
        let entries = [
            entry(.income, 1_200_000, category: "工资", date: date(12, 10)),
            // 大额原支出被退款 60 元：大额净额 = 360 − 60。
            entry(.expense, 360_000, category: "旅行", date: date(12, 11), excludeFromBudget: true, id: originalID),
            entry(.income, 6_000, category: "旅行", date: date(12, 13), isRefund: true, relatedID: originalID),
            // 日常支出被退款 10 元：日常净额 = 100 − 10。
            entry(.expense, 100_000, category: "购物", date: date(12, 12)),
        ]
        let dailyOriginalID = entries[3].id
        let refundDaily = entry(.income, 10_000, category: "购物", date: date(12, 14),
                                isRefund: true, relatedID: dailyOriginalID)
        let s = summary(entries + [refundDaily], now: date(12, 15))!
        XCTAssertEqual(s.bigTicketCents, 354_000, "大额的关联退款抵大额桶")
        XCTAssertEqual(s.dailySpentCents, 90_000, "日常的关联退款抵日常桶")
        XCTAssertEqual(s.spentCents, 444_000)
        XCTAssertEqual(s.incomes.count, 1, "关联退款不再进收入侧")
        XCTAssertEqual(s.incomeCents, 1_200_000)
    }

    func testUnlinkedRefundCountsAsIncomeWithInference() {
        // 无关联原单的退款（退款收入，relatedID = nil）按普通收入参与推断：退款分类 → 旁路。
        let entries = [
            entry(.income, 1_200_000, category: "工资", date: date(12, 10)),
            entry(.income, 5_000, category: "退款", date: date(12, 12), isRefund: true),
        ]
        let s = summary(entries, now: date(12, 13))!
        XCTAssertEqual(s.incomeCents, 1_200_000)
        XCTAssertEqual(s.bypassIncomeCents, 5_000)
    }

    func testFutureDatedIncomeAndExpenseNotCounted() {
        let entries = [
            entry(.income, 1_200_000, category: "工资", date: date(12, 10)),
            entry(.income, 800_000, category: "奖金", date: date(12, 20)),   // 未来：未到账
            entry(.expense, 360_000, category: "旅行", date: date(12, 25)),  // 未来：未发生
            entry(.expense, 100_000, category: "购物", date: date(12, 12)),
        ]
        let s = summary(entries, now: date(12, 15))!
        XCTAssertEqual(s.incomeCents, 1_200_000, "未来收入不预支")
        XCTAssertEqual(s.bypassIncomeCents, 0)
        XCTAssertEqual(s.spentCents, 100_000, "未来支出不预扣")
    }

    func testEntriesOutsideCycleIgnored() {
        let entries = [
            entry(.income, 1_200_000, category: "工资", date: date(11, 9)),   // 上周期
            entry(.income, 1_200_000, category: "工资", date: date(12, 10)),
            entry(.expense, 300_000, category: "购物", date: date(11, 15)),   // 上周期
            entry(.expense, 50_000, category: "购物", date: date(12, 12)),
        ]
        let s = summary(entries, now: date(12, 15))!
        XCTAssertEqual(s.incomeCents, 1_200_000)
        XCTAssertEqual(s.spentCents, 50_000)
    }

    func testExcludedFromStatsAndTransfersIgnored() {
        let entries = [
            entry(.income, 1_200_000, category: "工资", date: date(12, 10)),
            entry(.expense, 300_000, category: "购物", date: date(12, 11), excludeFromStats: true),
            entry(.transfer, 500_000, category: nil, date: date(12, 11)),
        ]
        let s = summary(entries, now: date(12, 12))!
        XCTAssertEqual(s.spentCents, 0, "不计入统计与转账都不参与可花口径")
        XCTAssertEqual(s.incomeCents, 1_200_000)
    }

    // MARK: - 未来固定预留

    func testMonthlyBillReservedForCycle() {
        let rent = bill("房租", 260_000, monthly: 1, start: date(11, 1))
        let entries = [
            entry(.income, 1_200_000, category: "工资", date: date(12, 10)),
        ]
        // 周期 12-10 → 1-10：1 月 1 日的房租落点未到 → 预留。
        let s = summary(entries, bills: [rent], now: date(12, 15))!
        XCTAssertEqual(s.reservedCents, 260_000)
        XCTAssertEqual(s.reservedItems.count, 1)
        XCTAssertEqual(s.reservedItems.first?.name, "房租")
        XCTAssertEqual(s.safeToSpendCents, 1_200_000 - 260_000)
    }

    func testRecordedOccurrenceNotReservedAgain() {
        let rentID = UUID()
        let rent = SafeToSpend.BillTemplate(id: rentID, name: "房租", amountCents: 260_000,
                                            rule: .monthly(10), startDate: date(11, 1),
                                            endDate: nil, effectiveFrom: date(11, 1))
        let entries = [
            entry(.income, 1_200_000, category: "工资", date: date(12, 10)),
            // 发薪日（12-10）的房租已由 processDueBills 落账 → 不重复预留。
            entry(.expense, 260_000, category: "居住", date: date(12, 10)),
        ]
        let key = SafeToSpend.RecordedOccurrence(billID: rentID, dayKey: RecurringEngine.dayKey(date(12, 10, 0), calendar: calendar))
        let s = summary(entries, bills: [rent], recorded: [key], now: date(12, 15))!
        XCTAssertEqual(s.reservedCents, 0, "已落账的发生日不重复预留")
        XCTAssertEqual(s.spentCents, 260_000, "落账后的房租按真实支出计")
    }

    func testSkippedKeysTreatedAsRecorded() {
        // 用户删除自动账单 → skippedKeys 由 App 层并入 recordedKeys，同样不预留。
        let gym = bill("健身年卡", 30_000, monthly: 20, start: date(11, 1))
        let key = SafeToSpend.RecordedOccurrence(billID: gym.id,
                                                 dayKey: RecurringEngine.dayKey(date(12, 20, 0), calendar: calendar))
        let s = summary([], bills: [gym], recorded: [key], now: date(12, 15))!
        XCTAssertEqual(s.reservedCents, 0, "用户删过的期不预留")
    }

    func testWeeklyBillReservesEachOccurrence() {
        // 周周洁（每周三）：周期 12-10 → 1-10 内落点 12-16、12-23、12-30、1-6 共 4 次。
        var cal = calendar
        cal.firstWeekday = 2
        let weekly = SafeToSpend.BillTemplate(id: UUID(), name: "保洁", amountCents: 8_000,
                                              rule: .weekly(4), startDate: date(11, 1),
                                              endDate: nil, effectiveFrom: date(11, 1))
        let s = summary([], bills: [weekly], now: date(12, 15))!
        XCTAssertEqual(s.reservedItems.count, 4, "weekly 一次周期可多次落点，逐次求和")
        XCTAssertEqual(s.reservedCents, 32_000)
    }

    func testBillWindowGuards() {
        // effectiveFrom 在周期之后（2027-01-15，注意 date() 帮手只造 2026 年）：不预留。
        var futureComps = DateComponents()
        futureComps.year = 2027; futureComps.month = 1; futureComps.day = 15
        let futureStart = calendar.date(from: futureComps)!
        let future = bill("新房租", 300_000, monthly: 1, start: futureStart, effective: futureStart)
        let s1 = summary([], bills: [future], now: date(12, 15))!
        XCTAssertEqual(s1.reservedCents, 0, "生效日未到的模板不预留")
        // endDate 早于落点：不预留。
        let ended = bill("旧订阅", 2_100, monthly: 15, start: date(10, 1), end: date(12, 1))
        let s2 = summary([], bills: [ended], now: date(12, 15))!
        XCTAssertEqual(s2.reservedCents, 0, "结束日已过的落点不预留")
    }

    // MARK: - 边界

    func testZeroIncomeCycleStillComputes() {
        let entries = [entry(.expense, 100_000, category: "购物", date: date(12, 12))]
        let s = summary(entries, now: date(12, 13))!
        XCTAssertEqual(s.incomeCents, 0)
        XCTAssertEqual(s.safeToSpendCents, -100_000, "零收入周期照算，负数如实")
    }

    func testNegativeResultNotHidden() {
        let entries = [
            entry(.expense, 1_500_000, category: "装修", date: date(12, 11), excludeFromBudget: true),
        ]
        let s = summary(entries, now: date(12, 12))!
        XCTAssertEqual(s.safeToSpendCents, -1_500_000, "透支如实为负，调用方红色直说")
    }

    func testEmptyInputs() {
        let s = summary([], now: date(12, 15))!
        XCTAssertEqual(s.safeToSpendCents, 0)
        XCTAssertTrue(s.reservedItems.isEmpty)
        XCTAssertTrue(s.incomes.isEmpty)
        XCTAssertEqual(s.bypassIncomeCents, 0)
    }

    func testUnsetPaydayReturnsNil() {
        XCTAssertNil(summary([], payDay: 0, now: date(12, 15)), "未设置发薪日 → nil（App 层隐藏功能）")
    }

    func testRefundExceedingSpendMakesSpentNegative() {
        // 上周期买的 2000 元耳机在本周期退了 100 元（原支出不在本周期）：本周期已花净额为负。
        let originalID = UUID()
        let entries = [
            entry(.expense, 200_000, category: "数码", date: date(11, 20), id: originalID),
            entry(.income, 100_000, category: "数码", date: date(12, 12), isRefund: true, relatedID: originalID),
            entry(.income, 1_200_000, category: "工资", date: date(12, 10)),
        ]
        let s = summary(entries, now: date(12, 13))!
        XCTAssertEqual(s.spentCents, -100_000, "退款大于周期内支出：净额为负（钱回来了）")
        XCTAssertEqual(s.safeToSpendCents, 1_300_000)
    }

    func testIncomeSortDeterministic() {
        let a = entry(.income, 100, category: "奖金", date: date(12, 12))
        let b = entry(.income, 900, category: "奖金", date: date(12, 12))
        let c = entry(.income, 500, category: "奖金", date: date(12, 12))
        let s1 = summary([a, b, c], now: date(12, 13))!
        let s2 = summary([c, a, b], now: date(12, 13))!
        XCTAssertEqual(s1.incomes.map(\.id), s2.incomes.map(\.id), "输入打乱结果稳定（同键金额降序兜底）")
    }
}
