import XCTest
@testable import LedgerCore

/// 小组件快照：构建、渲染期口径、配置存储（Stage 38）。
final class WidgetSnapshotTests: XCTestCase {

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return c
    }

    /// 2026-12-07（周一），12 月共 31 天。
    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        var comps = DateComponents()
        comps.year = 2026; comps.month = month; comps.day = day; comps.hour = hour
        return calendar.date(from: comps)!
    }

    private var now: Date { date(12, 7) }

    private func makeEntries() -> [LedgerEntry] {
        [
            LedgerEntry(type: .expense, amountCents: 6660, categoryName: "话费",
                        transactionDate: date(12, 7, 9), merchantName: "中国移动"),
            LedgerEntry(type: .expense, amountCents: 3370, categoryName: "餐饮",
                        transactionDate: date(12, 7, 12), merchantName: "美团外卖"),
            LedgerEntry(type: .expense, amountCents: 1280, categoryName: "交通",
                        transactionDate: date(12, 7, 15), merchantName: "滴滴出行"),
            LedgerEntry(type: .expense, amountCents: 1000, categoryName: "餐饮",
                        transactionDate: date(12, 7, 16), merchantName: "瑞幸咖啡"),
            // 昨天与前几日
            LedgerEntry(type: .expense, amountCents: 27427, categoryName: "购物",
                        transactionDate: date(12, 6, 10), merchantName: "京东"),
            LedgerEntry(type: .expense, amountCents: 31275, categoryName: "交通",
                        transactionDate: date(12, 4), merchantName: "加油"),
            LedgerEntry(type: .expense, amountCents: 8620, categoryName: "餐饮",
                        transactionDate: date(11, 30, 18), merchantName: "盒马"), // 跨月（近14日内）
            // 不计入统计 / 收入 / 转账：不进明细、不进日金额
            LedgerEntry(type: .expense, amountCents: 99999, categoryName: "垫付",
                        transactionDate: date(12, 7), excludeFromStats: true),
            LedgerEntry(type: .income, amountCents: 500_000, categoryName: "退款",
                        transactionDate: date(12, 7)),
            LedgerEntry(type: .transfer, amountCents: 100_000, categoryName: nil,
                        transactionDate: date(12, 7)),
        ]
    }

    private func build(entries: [LedgerEntry]? = nil,
                       budget: Int64? = 800_000,
                       netExpenseMode: Bool = false,
                       recentDayCount: Int = 14,
                       detailLimit: Int = 5) -> WidgetSnapshot {
        WidgetSnapshotBuilder.build(entries: entries ?? makeEntries(),
                                    monthlyBudgetCents: budget,
                                    now: now,
                                    calendar: calendar,
                                    netExpenseMode: netExpenseMode,
                                    weekStartMonday: true,
                                    recentDayCount: recentDayCount,
                                    detailLimit: detailLimit)
    }

    // MARK: - 构建

    func testMonthAggregates() {
        let snapshot = build()
        XCTAssertEqual(snapshot.monthKey, "2026-12")
        XCTAssertEqual(snapshot.year, 2026)
        XCTAssertEqual(snapshot.month, 12)
        // 12 月毛支出 = 66.60 + 33.70 + 12.80 + 10.00 + 274.27 + 312.75（垫付已剔除；11/30 属上月）
        XCTAssertEqual(snapshot.monthExpenseCents, 71_012)
        XCTAssertEqual(snapshot.monthIncomeCents, 500_000)
    }

    func testDailyMapOnlyCountsExpenses() {
        let snapshot = build()
        XCTAssertEqual(snapshot.dailyExpenseByDay[7], 12_310)   // 今日 66.60+33.70+12.80+10.00
        XCTAssertEqual(snapshot.dailyExpenseByDay[6], 27_427)
        XCTAssertEqual(snapshot.dailyExpenseByDay[4], 31_275)
        XCTAssertEqual(snapshot.dailyExpenseByDay[5], 0)        // 无消费日 = 0（月历网格需要整月覆盖）
    }

    func testRecentDaysCoversSpanAndCrossesMonth() {
        let snapshot = build(recentDayCount: 14)
        XCTAssertEqual(snapshot.recentDays.count, 14)
        XCTAssertEqual(snapshot.recentDays.first?.dayKey, "2026-11-24")
        XCTAssertEqual(snapshot.recentDays.last?.dayKey, "2026-12-07")
        // 11-30 的支出在近 14 日序列里
        let nov30 = snapshot.recentDays.first { $0.dayKey == "2026-11-30" }
        XCTAssertEqual(nov30?.expenseCents, 8_620)
    }

    func testDetailFiltersSortsAndLimits() {
        let snapshot = build(detailLimit: 3)
        XCTAssertEqual(snapshot.detailDayKey, "2026-12-07")
        XCTAssertEqual(snapshot.detail.count, 3) // 上限生效（今日支出 4 笔）
        // 金额降序；垫付（不计入统计）、收入、转账都不在
        XCTAssertEqual(snapshot.detail.map(\.amountCents), [6_660, 3_370, 1_280])
        XCTAssertEqual(snapshot.detail.first?.merchantName, "中国移动")
        XCTAssertTrue(snapshot.detail.allSatisfy(\.isExpense))
    }

    // MARK: - 渲染期口径

    func testMonthSpentFollowsNetExpenseMode() {
        // 无退款时两种口径一致
        XCTAssertEqual(WidgetMath.monthSpentCents(of: build(netExpenseMode: false)),
                       WidgetMath.monthSpentCents(of: build(netExpenseMode: true)))
        // 有关联退款时净口径更小
        var refunded = makeEntries()
        let original = LedgerEntry(type: .expense, amountCents: 6_660, categoryName: "话费",
                                   transactionDate: date(12, 3), merchantName: "中国移动")
        refunded.append(original)
        refunded.append(LedgerEntry(type: .income, amountCents: 6_660, categoryName: "退款",
                                    transactionDate: date(12, 5),
                                    isRefund: true, relatedID: original.id))
        let gross = WidgetMath.monthSpentCents(of: build(entries: refunded, netExpenseMode: false))
        let net = WidgetMath.monthSpentCents(of: build(entries: refunded, netExpenseMode: true))
        XCTAssertEqual(gross - net, 6_660)
    }

    // MARK: - 预算考核口径（Stage 43 大额不进预算）

    func testBudgetSpentExcludesMarkedExpenseInSnapshot() {
        var entries = makeEntries()
        entries.append(LedgerEntry(type: .expense, amountCents: 1_288_000, categoryName: "购物",
                                   transactionDate: date(12, 5), merchantName: "苏宁易购",
                                   excludeFromBudget: true))
        let snapshot = build(entries: entries, netExpenseMode: false)
        XCTAssertEqual(snapshot.budgetGrossSpentCents, 71_012, "快照预算口径不含大额标记")
        XCTAssertEqual(snapshot.monthExpenseCents, 71_012 + 1_288_000, "统计口径照常计入")
        XCTAssertEqual(WidgetMath.monthSpentCents(of: snapshot), 71_012)
        // 今日可花与预算进度都走预算口径
        XCTAssertEqual(WidgetMath.spendableTodayCents(of: snapshot, now: now, calendar: calendar)!,
                       (800_000 - 71_012) / 25)
    }

    func testV2SnapshotWithoutBudgetKeysFallsBackToFullScope() throws {
        // v2 旧快照 JSON（无预算口径键）解码后回落全口径字段——升级过渡期组件不空窗。
        // 日期策略与 WidgetSnapshotStore 同源（默认 deferredToDate，不设 iso8601）。
        var snapshot = build(netExpenseMode: true)
        snapshot.budgetNetSpentCents = nil
        snapshot.budgetGrossSpentCents = nil
        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: data)
        XCTAssertNil(decoded.budgetNetSpentCents)
        XCTAssertEqual(WidgetMath.monthSpentCents(of: decoded), decoded.monthNetExpenseCents)
    }

    func testSnapshotDecodeKeepsBudgetSpentFields() throws {
        let snapshot = build(netExpenseMode: false)
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self,
                                               from: JSONEncoder().encode(snapshot))
        XCTAssertEqual(decoded.budgetGrossSpentCents, snapshot.budgetGrossSpentCents)
        XCTAssertEqual(WidgetMath.monthSpentCents(of: decoded), snapshot.budgetGrossSpentCents!)
    }

    func testTodayAndYesterdayFromDailyMap() {
        let snapshot = build()
        XCTAssertEqual(WidgetMath.todayExpenseCents(of: snapshot, now: now, calendar: calendar), 12_310)
        XCTAssertEqual(WidgetMath.yesterdayExpenseCents(of: snapshot, now: now, calendar: calendar), 27_427)
    }

    func testMidnightRolloverRecomputesWithoutNewSnapshot() {
        // 快照在 12-07 生成；现在已是 12-08 零点后。渲染期重算应得到「新一天」的数字。
        let snapshot = build()
        let nextDay = date(12, 8, 1)
        XCTAssertEqual(WidgetMath.todayExpenseCents(of: snapshot, now: nextDay, calendar: calendar), 0)
        XCTAssertEqual(WidgetMath.yesterdayExpenseCents(of: snapshot, now: nextDay, calendar: calendar), 12_310)
    }

    func testMonthBoundaryIsStale() {
        let snapshot = build()
        let nextMonth = date(1, 3, 10)
        XCTAssertTrue(WidgetMath.isStaleMonth(snapshot, now: nextMonth, calendar: calendar))
        XCTAssertFalse(WidgetMath.isStaleMonth(snapshot, now: now, calendar: calendar))
        // 翻篇后今日/可花一律返回空态口径
        XCTAssertEqual(WidgetMath.todayExpenseCents(of: snapshot, now: nextMonth, calendar: calendar), 0)
        XCTAssertNil(WidgetMath.spendableTodayCents(of: snapshot, now: nextMonth, calendar: calendar))
    }

    func testSpendableTodayMatchesHomeAllowance() {
        // 预算 800_000 分，12 月已花 71_012 分，剩 25 天（12/7...12/31）
        let snapshot = build()
        XCTAssertEqual(WidgetMath.spendableTodayCents(of: snapshot, now: now, calendar: calendar),
                       (800_000 - 71_012) / 25)
    }

    func testSpendableNegativeWhenOverspent() {
        let snapshot = build(budget: 10_000) // 预算 ¥100 < 已花 ¥710.12
        let spendable = WidgetMath.spendableTodayCents(of: snapshot, now: now, calendar: calendar)
        XCTAssertTrue(spendable! < 0)
        XCTAssertEqual(spendable!, (10_000 - 71_012) / 25)
        // 进度可 > 1，由视图 clamp
        XCTAssertGreaterThan(WidgetMath.budgetProgress(of: snapshot, now: now, calendar: calendar)!, 1)
    }

    func testNoBudgetHidesSpendable() {
        let snapshot = build(budget: nil)
        XCTAssertNil(WidgetMath.spendableTodayCents(of: snapshot, now: now, calendar: calendar))
        XCTAssertNil(WidgetMath.budgetProgress(of: snapshot, now: now, calendar: calendar))
    }

    func testFirstOfMonthYesterdayIsZero() {
        let snapshot = build()
        let first = date(12, 1)
        XCTAssertEqual(WidgetMath.yesterdayExpenseCents(of: snapshot, now: first, calendar: calendar), 0)
    }

    // MARK: - 紧凑金额

    func testCompactMoney() {
        XCTAssertEqual(WidgetMoney.compact(cents: 8_600), "86")
        XCTAssertEqual(WidgetMoney.compact(cents: 123_400), "1234")
        XCTAssertEqual(WidgetMoney.compact(cents: 1_234_500), "1.2w")
        XCTAssertEqual(WidgetMoney.compact(cents: 100_000), "1000")
        XCTAssertEqual(WidgetMoney.compact(cents: 12_345_000), "12.3w")
        XCTAssertEqual(WidgetMoney.compact(cents: 9_999_990_000), "10000w")
        XCTAssertEqual(WidgetMoney.compact(cents: 1_000_000_000), "1000w")
    }

    // MARK: - 配置存储

    func testConfigRoundTripWithCustomSuite() {
        let name = "widget-config-tests-\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: name)!
        defer { suite.removePersistentDomain(forName: name) }

        // 未写入前读出默认值（App Group 缺失/键缺失都不炸）
        XCTAssertEqual(WidgetConfigStore.load(suite: suite), .default)

        var config = WidgetConfig.default
        config.formatMedium = .b
        config.formatLarge = .b
        config.privacyMask = true
        WidgetConfigStore.save(config, suite: suite)
        XCTAssertEqual(WidgetConfigStore.load(suite: suite), config)

        // 无 suite：静默降级
        XCTAssertEqual(WidgetConfigStore.load(suite: nil), .default)
        WidgetConfigStore.save(config, suite: nil) // 不 crash 即通过
    }

    func testSnapshotStoreDegradesOrRoundTrips() throws {
        // 无 App Group 容器的环境：write 返回 false、load 返回 nil，绝不 crash；
        // macOS 会为任意 group id 生成容器目录 → 走真实 round-trip（顺手验证编码稳定）。
        let snapshot = build()
        guard WidgetSnapshotStore.write(snapshot) else {
            XCTAssertNil(WidgetSnapshotStore.load())
            return
        }
        XCTAssertEqual(WidgetSnapshotStore.load(), snapshot)
        // 清掉测试写的快照文件（只删这一个文件，不动容器目录）
        if let url = WidgetSnapshotStore.fileURL() {
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: - dayKey 稳定性

    func testDayKeyFormatting() {
        XCTAssertEqual(WidgetDayKey.string(from: now, calendar: calendar), "2026-12-07")
        XCTAssertEqual(WidgetDayKey.monthKey(of: now, calendar: calendar), "2026-12")
        XCTAssertEqual(WidgetDayKey.string(from: date(3, 1), calendar: calendar), "2026-03-01")
        XCTAssertEqual(WidgetDayKey.date(from: "2026-12-07", calendar: calendar), date(12, 7, 0))
        XCTAssertNil(WidgetDayKey.date(from: "bogus", calendar: calendar))
    }

    // MARK: - 本周（v2 小 A / 中尺寸）

    /// 2026-12：1 日是周二；周一起始时第 1 周 = 11/30–12/6，第 2 周 = 12/7–13。
    private func makeWeekEntries() -> [LedgerEntry] {
        [
            // 本周：周一 1000，周二 1500，周三 500
            LedgerEntry(type: .expense, amountCents: 1000, categoryName: "餐饮", transactionDate: date(12, 7, 9)),
            LedgerEntry(type: .expense, amountCents: 1500, categoryName: "餐饮", transactionDate: date(12, 8, 9)),
            LedgerEntry(type: .expense, amountCents: 500, categoryName: "餐饮", transactionDate: date(12, 9, 9)),
            // 本周收入（周三）
            LedgerEntry(type: .income, amountCents: 32_000, categoryName: "退款", transactionDate: date(12, 9, 10)),
            // 上周：周一 3000、周二 4000、周六（12/6）2500——周六不在「同期」窗口（同期只算头 N 天）
            LedgerEntry(type: .expense, amountCents: 3000, categoryName: "餐饮", transactionDate: date(11, 30, 9)),
            LedgerEntry(type: .expense, amountCents: 4000, categoryName: "餐饮", transactionDate: date(12, 1, 9)),
            LedgerEntry(type: .expense, amountCents: 2500, categoryName: "购物", transactionDate: date(12, 6, 9)),
            // 上上周的周日（11/29）8000：周日起始口径下属「上上周」不参与
            LedgerEntry(type: .expense, amountCents: 8000, categoryName: "购物", transactionDate: date(11, 29, 9)),
            // 上上周（不在近 14 日内，也不该被算进上周同期）
            LedgerEntry(type: .expense, amountCents: 99_000, categoryName: "数码", transactionDate: date(11, 23, 9)),
        ]
    }

    private func buildWeekSnapshot(now: Date) -> WidgetSnapshot {
        WidgetSnapshotBuilder.build(entries: makeWeekEntries(),
                                    monthlyBudgetCents: nil,
                                    now: now,
                                    calendar: calendar,
                                    netExpenseMode: false,
                                    weekStartMonday: true,
                                    recentDayCount: 14,
                                    detailLimit: 5)
    }

    func testWeekIntervalMondayStart() {
        let (start, end) = WidgetMath.weekInterval(of: date(12, 9), weekStartMonday: true, calendar: calendar)
        XCTAssertEqual(start, date(12, 7, 0))
        XCTAssertEqual(end, date(12, 14, 0))
    }

    func testWeekIntervalSundayStart() {
        // 周日起始：12/9（周三）所在周从周日 12/6 开始
        let (start, end) = WidgetMath.weekInterval(of: date(12, 9), weekStartMonday: false, calendar: calendar)
        XCTAssertEqual(start, date(12, 6, 0))
        XCTAssertEqual(end, date(12, 13, 0))
    }

    func testWeekTitleAndRange() {
        XCTAssertEqual(WidgetMath.weekTitle(of: date(12, 9), weekStartMonday: true, calendar: calendar), "12月第2周")
        XCTAssertEqual(WidgetMath.weekRangeText(of: date(12, 9), weekStartMonday: true, calendar: calendar),
                       "12/7 – 12/13")
    }

    func testWeekExpenseIncomeAndSamePeriod() {
        // 周三视角：本周至今 = 1000+1500+500；上周同期（周一~周三）= 3000+4000；周六 2500 不在同期窗口
        let snapshot = buildWeekSnapshot(now: date(12, 9))
        XCTAssertEqual(WidgetMath.weekExpenseCents(of: snapshot, now: date(12, 9), weekStartMonday: true, calendar: calendar), 3000)
        XCTAssertEqual(WidgetMath.weekIncomeCents(of: snapshot, now: date(12, 9), weekStartMonday: true, calendar: calendar), 32_000)
        XCTAssertEqual(WidgetMath.lastWeekSamePeriodCents(of: snapshot, now: date(12, 9), weekStartMonday: true, calendar: calendar), 7000)
        XCTAssertEqual(WidgetMath.weekOverWeekPercent(of: snapshot, now: date(12, 9), weekStartMonday: true, calendar: calendar), -57)
        // 周一日视角：同期只含上周周一
        XCTAssertEqual(WidgetMath.lastWeekSamePeriodCents(of: snapshot, now: date(12, 7), weekStartMonday: true, calendar: calendar), 3000)
        // 周日起始口径：12/9 的本周 = 12/6–12/12，至今 = 2500(周六)+1000+1500+500
        XCTAssertEqual(WidgetMath.weekExpenseCents(of: snapshot, now: date(12, 9), weekStartMonday: false, calendar: calendar), 5500)
        // 周日起始的上周同期（11/29–12/5 头 4 天）= 8000(11/29)+3000+4000
        XCTAssertEqual(WidgetMath.lastWeekSamePeriodCents(of: snapshot, now: date(12, 9), weekStartMonday: false, calendar: calendar), 15_000)
    }

    func testWeekOverWeekNilWhenSamePeriodZero() {
        let entries = [LedgerEntry(type: .expense, amountCents: 1000, categoryName: "餐饮",
                                   transactionDate: date(12, 7, 9))]
        let snapshot = WidgetSnapshotBuilder.build(entries: entries, monthlyBudgetCents: nil,
                                                   now: date(12, 7), calendar: calendar,
                                                   netExpenseMode: false, weekStartMonday: true)
        XCTAssertNil(WidgetMath.weekOverWeekPercent(of: snapshot, now: date(12, 7), weekStartMonday: true, calendar: calendar))
    }

    func testWeekIncomeNilForV1SnapshotWithoutIncomeField() {
        // v1 旧快照的 recentDays 无 incomeCents 键 → 解码为 nil → 周收入返回 nil（视图隐藏，不误当 0）
        let json = """
        [{"dayKey":"2026-12-07","expenseCents":1000},{"dayKey":"2026-12-08","expenseCents":2000}]
        """
        let days = try! JSONDecoder().decode([WidgetDayAmount].self, from: Data(json.utf8))
        XCTAssertNil(days[0].incomeCents)
        var snapshot = buildWeekSnapshot(now: date(12, 9))
        snapshot.recentDays = days
        XCTAssertNil(WidgetMath.weekIncomeCents(of: snapshot, now: date(12, 9), weekStartMonday: true, calendar: calendar))
    }

    func testWeekDailyAverage() {
        let snapshot = buildWeekSnapshot(now: date(12, 9))
        // 3000 ÷ 3 天
        XCTAssertEqual(WidgetMath.weekDailyAverageCents(of: snapshot, now: date(12, 9), weekStartMonday: true, calendar: calendar), 1000)
    }

    // MARK: - 燃尽预估（大 B）

    func testMonthBurnForecast() {
        var snapshot = build() // 12-07 视角，毛支出 71_012，预算 800_000
        snapshot.netExpenseMode = false
        let forecast = WidgetMath.monthBurnForecast(of: snapshot, now: now, calendar: calendar)
        XCTAssertNotNil(forecast)
        // 71_012 / 7 天 × 31 天 = 314_481（整除截断）
        XCTAssertEqual(forecast?.forecastCents, 71_012 / 7 * 31)
        XCTAssertEqual(forecast?.overBudgetCents, 71_012 / 7 * 31 - 800_000) // 负 = 预算内
        // 未设预算：预估照给，超支额为 nil
        XCTAssertNil(WidgetMath.monthBurnForecast(of: build(budget: nil), now: now, calendar: calendar)?.overBudgetCents)
    }

    // MARK: - 月周柱（大 A）

    func testMonthWeekBars() {
        var snapshot = build()
        snapshot.dailyExpenseByDay = [1: 100, 5: 50, 8: 200, 9: 300, 14: 400]
        // 12-09（周三）视角：第 1 周（12/1–6）= 150；第 2 周（12/7–13，当前）= 500；第 3 周（14–20）未来
        let bars = WidgetMath.monthWeekBars(of: snapshot, now: date(12, 9), weekStartMonday: true, calendar: calendar)
        let week1 = bars.first { $0.index == 1 }
        let week2 = bars.first { $0.index == 2 }
        let week3 = bars.first { $0.index == 3 }
        XCTAssertEqual(week1?.cents, 150)
        XCTAssertFalse(week1!.isCurrent, "第 1 周已过")
        XCTAssertEqual(week2?.cents, 500)
        XCTAssertTrue(week2!.isCurrent)
        XCTAssertTrue(week3!.isFuture, "第 3 周未到")
    }

    // MARK: - 周翻篇刷新

    func testNextWeekStart() {
        // 周一 12:00 → 下周一 00:00
        XCTAssertEqual(WidgetMath.nextWeekStart(after: date(12, 7, 12), weekStartMonday: true, calendar: calendar),
                       date(12, 14, 0))
        // 周日 23:00 → 明天 00:00（周一起始）
        XCTAssertEqual(WidgetMath.nextWeekStart(after: date(12, 13, 23), weekStartMonday: true, calendar: calendar),
                       date(12, 14, 0))
    }

    // MARK: - 配置兼容（v1 → v2）

    func testConfigDecodeLegacyJSONWithoutTheme() throws {
        let legacy = Data(#"{"formatSmall":"b","formatMedium":"b","formatLarge":"a","privacyMask":true}"#.utf8)
        let config = try JSONDecoder().decode(WidgetConfig.self, from: legacy)
        XCTAssertEqual(config.formatSmall, .b)
        XCTAssertTrue(config.privacyMask)
        XCTAssertEqual(config.theme, "clean")
        // 新配置带 theme 的 round-trip
        var themed = WidgetConfig.default
        themed.theme = "parchment"
        let data = try JSONEncoder().encode(themed)
        XCTAssertEqual(try JSONDecoder().decode(WidgetConfig.self, from: data).theme, "parchment")
    }

    // MARK: - 区间收支（小 C）

    private func makeRangeEntries() -> [LedgerEntry] {
        let rentID = UUID()
        return [
            // 区间 12/1–12/7 内：房租 1000 + 购物 500，工资收入 4000
            LedgerEntry(id: rentID, type: .expense, amountCents: 100_000, categoryName: "居住",
                        transactionDate: date(12, 1)),
            LedgerEntry(type: .expense, amountCents: 50_000, categoryName: "购物",
                        transactionDate: date(12, 5)),
            LedgerEntry(type: .income, amountCents: 400_000, categoryName: "工资",
                        transactionDate: date(12, 5)),
            // 区间内的关联退款：抵扣原支出（净口径用）
            LedgerEntry(type: .income, amountCents: 20_000, categoryName: "购物",
                        transactionDate: date(12, 6), isRefund: true, relatedID: rentID),
            // 区间外：11/30 与 12/8 不进区间聚合
            LedgerEntry(type: .expense, amountCents: 9_999, categoryName: "餐饮",
                        transactionDate: date(11, 30)),
            LedgerEntry(type: .expense, amountCents: 8_888, categoryName: "餐饮",
                        transactionDate: date(12, 8)),
        ]
    }

    private func buildRangeSnapshot(netExpenseMode: Bool,
                                    start: Date? = nil,
                                    end: Date? = nil) -> WidgetSnapshot {
        WidgetSnapshotBuilder.build(entries: makeRangeEntries(),
                                    monthlyBudgetCents: nil,
                                    now: date(12, 7),
                                    calendar: calendar,
                                    netExpenseMode: netExpenseMode,
                                    weekStartMonday: true,
                                    customRangeStart: start ?? date(12, 1),
                                    customRangeEnd: end ?? date(12, 7))
    }

    func testRangeAggregatesTitleAndDailyAverage() {
        let snapshot = buildRangeSnapshot(netExpenseMode: false)
        let range = snapshot.range
        XCTAssertNotNil(range)
        XCTAssertEqual(range?.title, "12月1日 - 12月7日")
        XCTAssertEqual(range?.expenseCents, 150_000)      // 毛：1000+500（区间外两笔不在内）
        XCTAssertEqual(range?.incomeCents, 420_000)       // 统计页口径：收入列含退款行（工资 4000 + 退款 200）
        XCTAssertEqual(range?.dayCount, 7)
        XCTAssertEqual(WidgetMath.rangeDailyAverageCents(of: snapshot), 150_000 / 7)
        XCTAssertEqual(WidgetMath.rangeBalanceCents(of: snapshot), 270_000)
        XCTAssertEqual(WidgetMath.rangeSpendPercent(of: snapshot), 36)    // 35.7 → 36
    }

    func testRangeExpenseFollowsNetExpenseMode() {
        // 净口径：毛支出 1500 − 关联退款 200 = 1300
        let snapshot = buildRangeSnapshot(netExpenseMode: true)
        XCTAssertEqual(snapshot.range?.expenseCents, 130_000)
        // 首尾交换（end < start）应与正序一致（dayRange 语义）
        let swapped = buildRangeSnapshot(netExpenseMode: true, start: date(12, 7), end: date(12, 1))
        XCTAssertEqual(swapped.range?.expenseCents, 130_000)
        XCTAssertEqual(swapped.range?.dayCount, 7)
    }

    func testRangeDailyAllowance() {
        // 结束日 12/31，今天 12/7 → 剩余 25 天（含今天）；结余 270000 ÷ 25 = 10800
        let snapshot = buildRangeSnapshot(netExpenseMode: false)
        // builder 端 endKey = 用户选中结束日
        XCTAssertEqual(snapshot.range?.endKey, "2026-12-07")
        // 结束日=今天 → 剩余 1 天
        XCTAssertEqual(WidgetMath.rangeDailyAllowanceCents(of: snapshot, now: date(12, 7), calendar: calendar), 270_000)

        var future = snapshot
        future.range = WidgetRangeBrief(title: "12月1日 - 12月31日",
                                        expenseCents: 150_000, incomeCents: 400_000, dayCount: 31,
                                        endKey: "2026-12-31")
        XCTAssertEqual(WidgetMath.rangeDailyAllowanceCents(of: future, now: date(12, 7), calendar: calendar), 10_000)

        // 区间已结束（结束日 < 今天）→ nil
        var past = future
        past.range = WidgetRangeBrief(title: "12月1日 - 12月31日",
                                      expenseCents: 150_000, incomeCents: 400_000, dayCount: 31,
                                      endKey: "2026-12-06")
        XCTAssertNil(WidgetMath.rangeDailyAllowanceCents(of: past, now: date(12, 7), calendar: calendar))
        // 结余 ≤ 0 → nil
        var noBalance = future
        noBalance.range = WidgetRangeBrief(title: "12月1日 - 12月31日",
                                           expenseCents: 400_000, incomeCents: 400_000, dayCount: 31,
                                           endKey: "2026-12-31")
        XCTAssertNil(WidgetMath.rangeDailyAllowanceCents(of: noBalance, now: date(12, 7), calendar: calendar))
        // 旧结构缺 endKey → nil（视图隐藏该行）
        var noEndKey = future
        noEndKey.range = WidgetRangeBrief(title: "12月1日 - 12月7日",
                                          expenseCents: 150_000, incomeCents: 400_000, dayCount: 7)
        XCTAssertNil(WidgetMath.rangeDailyAllowanceCents(of: noEndKey, now: date(12, 7), calendar: calendar))
    }

    func testRangeSpendRatioOver100Percent() {
        // 花得比收入多：支出 450_000（含退款净口径）vs 收入 400_000 → 113%（环满、真实百分比）
        let overspent = [
            LedgerEntry(type: .expense, amountCents: 450_000, categoryName: "数码",
                        transactionDate: date(12, 3)),
            LedgerEntry(type: .income, amountCents: 400_000, categoryName: "工资",
                        transactionDate: date(12, 5)),
        ]
        let snapshot = WidgetSnapshotBuilder.build(entries: overspent, monthlyBudgetCents: nil,
                                                   now: date(12, 7), calendar: calendar,
                                                   netExpenseMode: false, weekStartMonday: true,
                                                   customRangeStart: date(12, 1),
                                                   customRangeEnd: date(12, 7))
        XCTAssertEqual(WidgetMath.rangeSpendRatio(of: snapshot) ?? 0, 1.125, accuracy: 0.0001)
        XCTAssertEqual(WidgetMath.rangeSpendPercent(of: snapshot), 113)
        XCTAssertEqual(WidgetMath.rangeBalanceCents(of: snapshot), -50_000)
    }

    func testRangeHelpersNilWithoutRangeOrIncome() {
        // 未设自定义区间
        let noRange = build(budget: nil)
        XCTAssertNil(noRange.range)
        XCTAssertNil(WidgetMath.rangeSpendRatio(of: noRange))
        XCTAssertNil(WidgetMath.rangeSpendPercent(of: noRange))
        // 有支出、零收入：环画满（ratio 1），百分比无稳定值 → nil
        var snapshot = buildRangeSnapshot(netExpenseMode: false)
        snapshot.range = WidgetRangeBrief(title: "12月1日 - 12月7日",
                                          expenseCents: 50_000, incomeCents: 0, dayCount: 7)
        XCTAssertEqual(WidgetMath.rangeSpendRatio(of: snapshot), 1.0)
        XCTAssertNil(WidgetMath.rangeSpendPercent(of: snapshot))
        XCTAssertEqual(WidgetMath.rangeBalanceCents(of: snapshot), -50_000)
    }

    func testLegacySnapshotDecodeWithoutRangeField() throws {
        // v1 快照 JSON（无 range 键、recentDays 无 incomeCents）解码不失败，range = nil
        let legacy = Data(#"""
        {"version":1,"monthKey":"2026-11","year":2026,"month":11,
         "monthExpenseCents":100,"monthNetExpenseCents":100,"monthIncomeCents":0,
         "dailyExpenseByDay":{"1":100},"recentDays":[{"dayKey":"2026-11-01","expenseCents":100}],
         "detailDayKey":"2026-11-01","detailTotalCount":0,"detail":[],"topCategories":[],
         "netExpenseMode":false,"weekStartMonday":true,
         "generatedAt":"2026-11-01T12:00:00Z"}
        """#.utf8)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let snapshot = try decoder.decode(WidgetSnapshot.self, from: legacy)
        XCTAssertNil(snapshot.range)
        XCTAssertNil(WidgetMath.rangeSpendRatio(of: snapshot))
    }
}
