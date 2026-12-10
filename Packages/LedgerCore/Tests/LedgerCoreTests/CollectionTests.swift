import XCTest
import Foundation
@testable import LedgerCore

/// 专项集合纯逻辑测试（Stage 30）：状态 / 可见性 / 排序 / 日期文案 / 默认归属 / 候选范围 / 校验，
/// 以及按集合桶的聚合——核心断言是「日常 + 专项 = 月净支出」与既有 `monthSummary` 逐月恒等。
final class CollectionTests: XCTestCase {

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return c
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    /// 2026-11-24 09:00。
    private var now: Date { date(2026, 11, 24, 9) }

    private func record(start: Date? = nil, end: Date? = nil,
                        createdAt: Date = Date(timeIntervalSince1970: 1_700_000_000),
                        pinned: Bool? = nil, id: UUID = UUID()) -> CollectionMath.Record {
        CollectionMath.Record(id: id, name: "专项", startDate: start, endDate: end,
                              createdAt: createdAt, pinnedToHome: pinned)
    }

    private func expense(_ cents: Int64, on date: Date, category: String = "餐饮",
                         collection: UUID? = nil, excluded: Bool = false, id: UUID = UUID()) -> LedgerEntry {
        LedgerEntry(id: id, type: .expense, amountCents: cents, categoryName: category,
                    transactionDate: date, isRefund: false, excludeFromStats: excluded,
                    collectionID: collection)
    }

    /// 关联退款（类型收入）。
    private func refund(_ cents: Int64, on date: Date, of original: UUID?, selfLinked: Bool = false,
                        id: UUID = UUID()) -> LedgerEntry {
        LedgerEntry(id: id, type: .income, amountCents: cents, categoryName: "退款",
                    transactionDate: date, isRefund: true,
                    relatedID: selfLinked ? id : original)
    }

    // MARK: - 状态

    func testStatusWithoutDatesIsOngoing() {
        XCTAssertEqual(CollectionMath.status(of: record(), now: now, calendar: calendar), .ongoing)
    }

    func testStatusBoundaries() {
        let r = record(start: date(2026, 11, 20), end: date(2026, 11, 24))
        XCTAssertEqual(CollectionMath.status(of: r, now: date(2026, 11, 19, 23), calendar: calendar), .upcoming)
        XCTAssertEqual(CollectionMath.status(of: r, now: date(2026, 11, 20, 0), calendar: calendar), .ongoing)
        XCTAssertEqual(CollectionMath.status(of: r, now: date(2026, 11, 24, 23), calendar: calendar), .ongoing)
        XCTAssertEqual(CollectionMath.status(of: r, now: date(2026, 11, 25, 0), calendar: calendar), .ended)
    }

    func testStatusSingleSidedDates() {
        let startOnly = record(start: date(2026, 11, 1))
        XCTAssertEqual(CollectionMath.status(of: startOnly, now: date(2027, 6, 1), calendar: calendar), .ongoing)
        let endOnly = record(end: date(2026, 12, 31))
        XCTAssertEqual(CollectionMath.status(of: endOnly, now: now, calendar: calendar), .ongoing)
        XCTAssertEqual(CollectionMath.status(of: endOnly, now: date(2027, 1, 1), calendar: calendar), .ended)
    }

    // MARK: - 首页可见性

    /// 2026-11-27（Stage 32）取消「结束 7 天自动收起」：结束的专项自动规则下恒显示。
    func testEndedCollectionsRemainAutoVisible() {
        let justEnded = record(start: date(2026, 11, 10), end: date(2026, 11, 18))
        XCTAssertTrue(CollectionMath.isHomeVisible(justEnded))
        let longEnded = record(start: date(2025, 1, 1), end: date(2025, 1, 2))
        XCTAssertTrue(CollectionMath.isHomeVisible(longEnded))
        XCTAssertTrue(CollectionMath.isHomeVisible(record()))
    }

    func testManualOverrideWinsOverDateRule() {
        let longEnded = record(start: date(2025, 1, 1), end: date(2025, 1, 2), pinned: true)
        XCTAssertTrue(CollectionMath.isHomeVisible(longEnded))
        let ongoing = record(start: date(2026, 11, 1), pinned: false)
        XCTAssertFalse(CollectionMath.isHomeVisible(ongoing))
    }

    func testNoEndDateAlwaysVisibleAndUpcomingVisible() {
        XCTAssertTrue(CollectionMath.isHomeVisible(record(start: date(2020, 1, 1))))
        let upcoming = record(start: date(2026, 12, 20), end: date(2026, 12, 21))
        XCTAssertTrue(CollectionMath.isHomeVisible(upcoming))
    }

    // MARK: - 排序

    func testOrderedGroupsAndWithinGroup() {
        let ongoingNoEnd = record(start: date(2026, 10, 1))
        let ongoingEndsToday = record(start: date(2026, 11, 20), end: date(2026, 11, 24))
        let upcomingSoon = record(start: date(2026, 12, 1), end: date(2026, 12, 3))
        let upcomingFar = record(start: date(2026, 12, 20), end: date(2026, 12, 21))
        let endedRecent = record(start: date(2026, 11, 10), end: date(2026, 11, 18))
        let endedOldPinned = record(start: date(2026, 10, 2), end: date(2026, 10, 3), pinned: true)
        let endedOldHidden = record(start: date(2026, 10, 5), end: date(2026, 10, 6))
        let ordered = CollectionMath.ordered([endedOldHidden, upcomingFar, endedRecent, ongoingNoEnd,
                                              endedOldPinned, upcomingSoon, ongoingEndsToday],
                                             now: now, calendar: calendar)
        XCTAssertEqual(ordered.map(\.id), [ongoingEndsToday.id, ongoingNoEnd.id, upcomingSoon.id,
                                           upcomingFar.id, endedRecent.id, endedOldHidden.id, endedOldPinned.id])
        // 首页可见 = 全部（2026-11-27 起自动规则恒显示；只有手动「从首页收起」才隐藏）
        let visible = ordered.filter { CollectionMath.isHomeVisible($0) }
        XCTAssertEqual(visible.map(\.id), [ongoingEndsToday.id, ongoingNoEnd.id, upcomingSoon.id,
                                           upcomingFar.id, endedRecent.id, endedOldHidden.id,
                                           endedOldPinned.id])
    }

    func testOrderedIsDeterministicRegardlessOfInputOrder() {
        let older = record(start: date(2026, 11, 20), end: date(2026, 11, 24),
                           createdAt: date(2026, 11, 1))
        let newer = record(start: date(2026, 11, 20), end: date(2026, 11, 24),
                           createdAt: date(2026, 11, 15))
        let forward = CollectionMath.ordered([older, newer], now: now, calendar: calendar).map(\.id)
        let backward = CollectionMath.ordered([newer, older], now: now, calendar: calendar).map(\.id)
        XCTAssertEqual(forward, [newer.id, older.id], "同组同日期：新创建的在前")
        XCTAssertEqual(forward, backward)
    }

    /// 首页「时间由近到远」序（2026-11-27）：只看开始日（缺省回退创建时间），不看状态。
    func testOrderedByTimePutsNewestStartFirstRegardlessOfStatus() {
        // 已结束但开始日最近 → 仍排最前（状态不参与排序，可见性另由 isHomeVisible 决定）
        let endedRecentStart = record(start: date(2026, 11, 23), end: date(2026, 11, 24))
        let ongoingOlderStart = record(start: date(2026, 10, 1))
        let upcomingFar = record(start: date(2026, 12, 20), end: date(2026, 12, 21))
        let createdOnly = record(createdAt: date(2026, 11, 20))
        let ordered = CollectionMath.orderedByTime([ongoingOlderStart, upcomingFar,
                                                    createdOnly, endedRecentStart])
        // createdOnly 无开始日 → 回退创建时间（2026-11-20），排在 2026-10 开始的 ongoing 之前
        XCTAssertEqual(ordered.map(\.id), [upcomingFar.id, endedRecentStart.id,
                                           createdOnly.id, ongoingOlderStart.id])
    }

    func testOrderedByTimeTiesBreakByCreatedAtThenID() {
        let sameStartOld = record(start: date(2026, 11, 20), createdAt: date(2026, 11, 1))
        let sameStartNew = record(start: date(2026, 11, 20), createdAt: date(2026, 11, 15))
        let forward = CollectionMath.orderedByTime([sameStartOld, sameStartNew]).map(\.id)
        let backward = CollectionMath.orderedByTime([sameStartNew, sameStartOld]).map(\.id)
        XCTAssertEqual(forward, [sameStartNew.id, sameStartOld.id], "同开始日：新创建的在前")
        XCTAssertEqual(forward, backward, "输入顺序不影响结果")
        // 开始日与创建时间都相同：uuid 升序兜底（确定性）
        let a = record(start: date(2026, 11, 20), id: UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-000000000001")!)
        let b = record(start: date(2026, 11, 20), id: UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-000000000000")!)
        XCTAssertEqual(CollectionMath.orderedByTime([a, b]).map(\.id), [b.id, a.id])
    }

    func testYearUsesStartDateFallingBackToCreatedAt() {
        XCTAssertEqual(CollectionMath.year(of: record(start: date(2025, 12, 20), end: date(2026, 1, 2)),
                                           calendar: calendar), 2025)
        let created = record(createdAt: date(2026, 3, 3))
        XCTAssertEqual(CollectionMath.year(of: created, calendar: calendar), 2026)
    }

    // MARK: - 日期文案

    func testDateText() {
        func text(_ start: Date?, _ end: Date?) -> String? {
            CollectionMath.dateText(start: start, end: end, now: now, calendar: calendar)
        }
        XCTAssertEqual(text(date(2026, 11, 24), date(2026, 11, 24, 20)), "11月24日")
        XCTAssertEqual(text(date(2026, 10, 20), date(2026, 10, 21)), "10月20日–10月21日")
        XCTAssertEqual(text(date(2026, 10, 30), date(2026, 11, 2)), "10月30日–11月2日")
        XCTAssertEqual(text(date(2025, 12, 20), date(2026, 1, 2)), "2025年12月20日–2026年1月2日")
        XCTAssertEqual(text(date(2025, 12, 20), date(2025, 12, 25)), "2025年12月20日–12月25日")
        XCTAssertEqual(text(date(2026, 12, 20), date(2027, 1, 2)), "12月20日–2027年1月2日")
        XCTAssertEqual(text(date(2026, 11, 1), nil), "11月1日起")
        XCTAssertEqual(text(date(2025, 11, 1), nil), "2025年11月1日起")
        XCTAssertEqual(text(nil, date(2026, 12, 31)), "至12月31日")
        XCTAssertNil(text(nil, nil))
    }

    // MARK: - 记账默认归属

    func testSuggestedCollectionRequiresExactlyOneFullRangeMatch() {
        let a = record(start: date(2026, 11, 20), end: date(2026, 11, 24))
        let openEnded = record(start: date(2026, 10, 1))
        let overlapping = record(start: date(2026, 11, 22), end: date(2026, 11, 26))
        let records = [a, openEnded, overlapping]
        XCTAssertEqual(CollectionMath.suggestedCollectionID(on: date(2026, 11, 21), in: records, calendar: calendar), a.id)
        XCTAssertNil(CollectionMath.suggestedCollectionID(on: date(2026, 11, 23), in: records, calendar: calendar),
                     "两个专项区间重叠 = 不猜")
        XCTAssertEqual(CollectionMath.suggestedCollectionID(on: date(2026, 11, 25), in: records, calendar: calendar), overlapping.id)
        XCTAssertNil(CollectionMath.suggestedCollectionID(on: date(2026, 11, 5), in: records, calendar: calendar),
                     "开放式区间不参与自动匹配")
    }

    func testSuggestedCollectionIgnoresHomeVisibilityAndInvalidRange() {
        let hidden = record(start: date(2026, 11, 20), end: date(2026, 11, 24), pinned: false)
        XCTAssertEqual(CollectionMath.suggestedCollectionID(on: date(2026, 11, 22), in: [hidden], calendar: calendar), hidden.id,
                       "收起只是展示偏好，不影响默认归属")
        let invalid = record(start: date(2026, 11, 24), end: date(2026, 11, 20))
        XCTAssertNil(CollectionMath.suggestedCollectionID(on: date(2026, 11, 22), in: [invalid], calendar: calendar))
        // 区间两端含当天
        let ranged = record(start: date(2026, 11, 20), end: date(2026, 11, 24))
        XCTAssertEqual(CollectionMath.suggestedCollectionID(on: date(2026, 11, 20, 0), in: [ranged], calendar: calendar), ranged.id)
        XCTAssertEqual(CollectionMath.suggestedCollectionID(on: date(2026, 11, 24, 23), in: [ranged], calendar: calendar), ranged.id)
    }

    // MARK: - 候选范围

    func testCandidateRange() {
        let both = record(start: date(2026, 11, 24), end: date(2026, 11, 24), createdAt: date(2026, 11, 1))
        let r1 = CollectionMath.candidateRange(for: both, now: now, calendar: calendar)!
        XCTAssertEqual(r1.start, date(2026, 10, 25, 0))
        XCTAssertEqual(r1.end, date(2026, 11, 25, 0))

        let startOnly = record(start: date(2026, 11, 1))
        let r2 = CollectionMath.candidateRange(for: startOnly, now: now, calendar: calendar)!
        XCTAssertEqual(r2.start, date(2026, 10, 2, 0))
        XCTAssertEqual(r2.end, date(2026, 11, 25, 0), "没有结束日 → 到今天")

        let endOnly = record(end: date(2026, 11, 24), createdAt: date(2026, 11, 10))
        let r3 = CollectionMath.candidateRange(for: endOnly, now: now, calendar: calendar)!
        XCTAssertEqual(r3.start, date(2026, 10, 11, 0), "没有开始日 → 从创建日往前看 30 天")

        XCTAssertNil(CollectionMath.candidateRange(for: record(), now: now, calendar: calendar))

        let farFuture = record(start: date(2026, 12, 31))
        XCTAssertNil(CollectionMath.candidateRange(for: farFuture, now: now, calendar: calendar),
                     "起点不早于终点时不伪造范围")
    }

    // MARK: - 校验

    func testValidate() {
        func issue(_ name: String, note: String? = nil, budget: Int64? = nil,
                   start: Date? = nil, end: Date? = nil) -> CollectionMath.InputIssue? {
            CollectionMath.validate(name: name, note: note, budgetCents: budget,
                                    startDate: start, endDate: end, calendar: calendar)
        }
        XCTAssertNil(issue("  火星演唱会  "))
        XCTAssertEqual(issue("   "), .emptyName)
        XCTAssertEqual(issue(String(repeating: "长", count: CollectionMath.maxNameLength + 1)), .nameTooLong)
        XCTAssertNil(issue(String(repeating: "长", count: CollectionMath.maxNameLength)))
        XCTAssertEqual(issue("ok", note: String(repeating: "注", count: CollectionMath.maxNoteLength + 1)), .noteTooLong)
        XCTAssertEqual(issue("ok", budget: 0), .invalidBudget)
        XCTAssertEqual(issue("ok", budget: -100), .invalidBudget)
        XCTAssertEqual(issue("ok", budget: CollectionMath.maxBudgetCents + 1), .invalidBudget)
        XCTAssertNil(issue("ok", budget: CollectionMath.maxBudgetCents), "预算上限本身合法")
        XCTAssertEqual(issue("ok", start: date(2026, 11, 24), end: date(2026, 11, 20)), .endBeforeStart)
        XCTAssertNil(issue("ok", start: date(2026, 11, 24, 9), end: date(2026, 11, 24, 20)), "同一天合法（按自然日比较）")
    }

    func testBudgetProgressClamps() {
        XCTAssertEqual(CollectionMath.budgetProgress(spentCents: 2_368_00, budgetCents: 2_500_00), 0.9472, accuracy: 1e-9)
        XCTAssertEqual(CollectionMath.budgetProgress(spentCents: 5_000, budgetCents: 2_500), 1)
        XCTAssertEqual(CollectionMath.budgetProgress(spentCents: 100, budgetCents: 0), 0)
    }

    // MARK: - 聚合：恒等式

    /// 覆盖跨月退款、不计入统计、孤儿退款、指向自己的退款、超额退款、收入与转账的混合数据。
    private var mixedEntries: (entries: [LedgerEntry], trip: UUID, concert: UUID) {
        let trip = UUID()
        let concert = UUID()
        let tripHotel = expense(12_800, on: date(2026, 10, 20), category: "旅行", collection: trip)
        let smallDaily = expense(100, on: date(2026, 12, 3), category: "餐饮")
        let excludedInTrip = expense(20_000, on: date(2026, 11, 2), category: "人情", collection: trip, excluded: true)
        let entries: [LedgerEntry] = [
            tripHotel,
            expense(4_590, on: date(2026, 10, 21), category: "餐饮", collection: trip),
            expense(1_990, on: date(2026, 10, 21), category: "餐饮"),
            expense(158_000, on: date(2026, 10, 2), category: "娱乐", collection: concert),
            refund(4_590, on: date(2026, 11, 5), of: tripHotel.id),          // 跨月退款 → 抵扣 11 月的专项
            expense(880, on: date(2026, 11, 10), category: "交通"),
            LedgerEntry(type: .income, amountCents: 1_200_000, categoryName: "工资",
                        transactionDate: date(2026, 11, 12)),
            LedgerEntry(type: .transfer, amountCents: 50_000, categoryName: nil,
                        transactionDate: date(2026, 11, 12), accountName: "银行卡", toAccountName: "微信"),
            excludedInTrip,
            refund(1_000, on: date(2026, 11, 20), of: UUID()),               // 原支出缺失 → 日常残差
            refund(500, on: date(2026, 11, 21), of: nil, selfLinked: true),   // 指向自己 → 不算关联退款
            smallDaily,                                                    // 12 月唯一一笔日常支出
            refund(300, on: date(2026, 12, 4), of: smallDaily.id),           // 退款超过原支出 → 日常为负
            refund(7_000, on: date(2026, 11, 6), of: excludedInTrip.id),     // 原支出不计入统计 → 抵扣日常
            LedgerEntry(type: .income, amountCents: 900, categoryName: "退款", transactionDate: date(2026, 11, 8),
                        isRefund: true),                                      // 未关联退款 = 普通收入
        ]
        return (entries, trip, concert)
    }

    func testDailyPlusSpecialEqualsMonthNetExpenseEveryMonth() {
        let (entries, _, _) = mixedEntries
        for month in 9...12 {
            let summary = LedgerAggregator.monthSummary(of: entries, year: 2026, month: month, calendar: calendar)
            let split = LedgerAggregator.collectionMonthSplit(of: entries, year: 2026, month: month, calendar: calendar)
            XCTAssertFalse(split.overflowed)
            XCTAssertEqual(split.totalCents, summary.netExpenseCents, "\(month) 月：日常 + 专项 应等于月净支出")
        }
    }

    /// 首页「统计按净支出」开关关闭时用的是总支出口径：日常 + 专项 同样要等于月总支出。
    func testGrossSplitEqualsMonthTotalExpense() {
        let (entries, _, _) = mixedEntries
        for month in 9...12 {
            let summary = LedgerAggregator.monthSummary(of: entries, year: 2026, month: month, calendar: calendar)
            let split = LedgerAggregator.collectionMonthSplit(of: entries, year: 2026, month: month, calendar: calendar)
            XCTAssertEqual(split.grossTotalCents, summary.totalExpenseCents, "\(month) 月：日常 + 专项（总额）应等于月总支出")
            XCTAssertEqual(split.totalCents, split.grossTotalCents - summary.linkedRefundCents,
                           "\(month) 月：净额 = 总额 − 当月关联退款")
        }
        let october = LedgerAggregator.collectionMonthSplit(of: entries, year: 2026, month: 10, calendar: calendar)
        XCTAssertEqual(october.grossDailyShare!, 1_990.0 / 177_380.0, accuracy: 1e-12)
        let november = LedgerAggregator.collectionMonthSplit(of: entries, year: 2026, month: 11, calendar: calendar)
        XCTAssertEqual(november.daily.netCents, -7_120)
        XCTAssertNil(november.dailyShare, "净额为负：净额口径不画条")
        XCTAssertEqual(november.grossDailyShare, 1, "总额口径下 11 月只有日常支出，仍可画条")
    }

    func testMonthSplitValuesAndAttribution() {
        let (entries, trip, concert) = mixedEntries
        // 10 月：日常 1_990；专项 = 旅行 12_800 + 4_590 + 演唱会 158_000
        let october = LedgerAggregator.collectionMonthBreakdown(of: entries, year: 2026, month: 10, calendar: calendar)
        XCTAssertEqual(october.daily.netCents, 1_990)
        XCTAssertEqual(october.bucket(trip).netCents, 17_390)
        XCTAssertEqual(october.bucket(trip).count, 2)
        XCTAssertEqual(october.bucket(concert).netCents, 158_000)
        let octoberSplit = LedgerAggregator.collectionMonthSplit(of: entries, year: 2026, month: 10, calendar: calendar)
        XCTAssertEqual(octoberSplit.daily.netCents, 1_990)
        XCTAssertEqual(octoberSplit.specialCents, 175_390)
        XCTAssertEqual(octoberSplit.specialCount, 3)
        XCTAssertEqual(octoberSplit.dailyShare!, 1_990.0 / 177_380.0, accuracy: 1e-12)
        XCTAssertEqual(octoberSplit.specialShare!, 175_390.0 / 177_380.0, accuracy: 1e-12)

        // 11 月：日常支出 880；日常被三笔退款抵扣：孤儿 1_000 + 原支出不计入统计的 7_000 → 880 − 8_000 = −7_120
        //        专项 = 旅行收到跨月退款 −4_590（按退款发生的月份抵扣）
        let november = LedgerAggregator.collectionMonthSplit(of: entries, year: 2026, month: 11, calendar: calendar)
        XCTAssertEqual(november.daily.expenseCents, 880)
        XCTAssertEqual(november.daily.refundCents, 8_000)
        XCTAssertEqual(november.daily.netCents, -7_120)
        XCTAssertEqual(november.specialCents, -4_590)
        XCTAssertEqual(november.daily.count, 1, "退款不另算支出笔")
        XCTAssertNil(november.dailyShare, "日常为负时不伪造比例")
        XCTAssertNil(november.specialShare)

        // 12 月：日常 100 − 300 = −200（超额退款如实为负，不截断）
        let december = LedgerAggregator.collectionMonthSplit(of: entries, year: 2026, month: 12, calendar: calendar)
        XCTAssertEqual(december.daily.netCents, -200)
        XCTAssertNil(december.dailyShare)

        // 9 月：没有任何账目 → 合计为 0，比例无意义
        let september = LedgerAggregator.collectionMonthSplit(of: entries, year: 2026, month: 9, calendar: calendar)
        XCTAssertEqual(september.totalCents, 0)
        XCTAssertNil(september.dailyShare)
    }

    func testCollectionTotalsAcrossAllTime() {
        let (entries, trip, concert) = mixedEntries
        let all = LedgerAggregator.collectionBreakdown(of: entries)
        XCTAssertEqual(all.bucket(trip).netCents, 17_390 - 4_590, "全时期：跨月退款照样抵扣旅行")
        XCTAssertEqual(all.bucket(concert).netCents, 158_000)
        XCTAssertEqual(all.daily.netCents, 1_990 + 880 - 1_000 - 7_000 + 100 - 300)
        XCTAssertFalse(all.overflowed)
        // 各专项全时期净额之和 = 各月专项净额之和
        let monthly = (9...12).reduce(Int64(0)) { sum, month in
            sum + LedgerAggregator.collectionMonthSplit(of: entries, year: 2026, month: month, calendar: calendar).specialCents
        }
        XCTAssertEqual(all.specialNetCents, monthly)
        XCTAssertTrue(all.specialIDs.contains(trip))
    }

    func testRefundAttribution() {
        let trip = UUID()
        let inTrip = expense(1_000, on: date(2026, 10, 20), collection: trip)
        let daily = expense(1_000, on: date(2026, 10, 20))
        let excluded = expense(1_000, on: date(2026, 10, 20), collection: trip, excluded: true)
        let income = LedgerEntry(type: .income, amountCents: 100, categoryName: "退款", transactionDate: date(2026, 10, 21))
        let allByID = Dictionary([inTrip, daily, excluded, income].map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        XCTAssertEqual(LedgerAggregator.refundAttribution(of: refund(10, on: date(2026, 10, 22), of: inTrip.id), allByID: allByID),
                       .special(trip))
        XCTAssertEqual(LedgerAggregator.refundAttribution(of: refund(10, on: date(2026, 10, 22), of: daily.id), allByID: allByID), .daily)
        XCTAssertEqual(LedgerAggregator.refundAttribution(of: refund(10, on: date(2026, 10, 22), of: excluded.id), allByID: allByID), .daily,
                       "原支出不计入统计 → 不归专项，抵扣日常残差")
        XCTAssertEqual(LedgerAggregator.refundAttribution(of: refund(10, on: date(2026, 10, 22), of: income.id), allByID: allByID), .daily,
                       "原支出不是支出（脏数据）→ 日常残差")
        XCTAssertEqual(LedgerAggregator.refundAttribution(of: refund(10, on: date(2026, 10, 22), of: UUID()), allByID: allByID), .daily)
        XCTAssertEqual(LedgerAggregator.refundAttribution(of: refund(10, on: date(2026, 10, 22), of: nil), allByID: allByID), .notLinked)
        XCTAssertEqual(LedgerAggregator.refundAttribution(of: income, allByID: allByID), .notLinked)
    }

    // MARK: - 聚合：清单与汇总

    func testCollectionEntriesListsExpensesAndRefundsNewestFirst() {
        let (entries, trip, _) = mixedEntries
        let list = LedgerAggregator.collectionEntries(of: entries, collectionID: trip)
        XCTAssertEqual(list.count, 3, "两笔支出 + 一笔抵扣到旅行的退款；不计入统计的那笔不出现")
        XCTAssertEqual(list.map(\.amountCents), [4_590, 4_590, 12_800], "新 → 旧：11/5 退款、10/21 支出、10/20 支出")
        XCTAssertTrue(list.first?.isRefund ?? false)

        let dailyList = LedgerAggregator.collectionEntries(of: entries, collectionID: nil)
        XCTAssertEqual(dailyList.count, 6, "日常：三笔支出 + 孤儿退款 + 原支出不计入统计的退款 + 超额退款")
        XCTAssertEqual(dailyList.first?.transactionDate, date(2026, 12, 4))

        let ranged = LedgerAggregator.collectionEntries(of: entries, collectionID: nil,
                                                        from: date(2026, 11, 1), to: date(2026, 12, 1))
        XCTAssertEqual(ranged.count, 3)
    }

    func testCollectionSummaryCategoriesDaysAndRange() {
        let trip = UUID()
        let hotel = expense(12_800, on: date(2026, 10, 20, 9), category: "旅行", collection: trip)
        let entries: [LedgerEntry] = [
            hotel,
            expense(2_690, on: date(2026, 10, 20, 19), category: "餐饮", collection: trip),
            expense(5_190, on: date(2026, 10, 21), category: "购物", collection: trip),
            refund(5_190, on: date(2026, 10, 22), of: hotel.id),   // 抵到「旅行」分类，抵成负数后截为 0
            refund(690, on: date(2026, 10, 22), of: UUID()),
            expense(9_999, on: date(2026, 10, 21), category: "餐饮"),
        ]
        let summary = LedgerAggregator.collectionSummary(of: entries, collectionID: trip, calendar: calendar)
        XCTAssertEqual(summary.netCents, 12_800 + 2_690 + 5_190 - 5_190)
        XCTAssertEqual(summary.count, 3)
        XCTAssertEqual(summary.byCategory.map(\.name), ["旅行", "购物", "餐饮"])
        XCTAssertEqual(summary.byCategory.first?.amountCents, 12_800 - 5_190)
        XCTAssertEqual(summary.byDay.map(\.count), [2, 1])
        XCTAssertEqual(summary.byDay.map(\.expenseCents), [15_490, 5_190])
        XCTAssertEqual(summary.byDay.first?.date, date(2026, 10, 20, 0))
        XCTAssertEqual(summary.firstDate, date(2026, 10, 20, 9))
        XCTAssertEqual(summary.lastDate, date(2026, 10, 21))
        XCTAssertFalse(summary.overflowed)

        // 限定了区间：只看 10/21 之后
        let later = LedgerAggregator.collectionSummary(of: entries, collectionID: trip,
                                                       from: date(2026, 10, 21), calendar: calendar)
        XCTAssertEqual(later.netCents, 0, "退款发生在区间内照样抵扣（按退款发生的时间），即使原支出在区间外")
        XCTAssertEqual(later.count, 1)

        // 日常：只含没归专项的支出
        let daily = LedgerAggregator.collectionSummary(of: entries, collectionID: nil, calendar: calendar)
        XCTAssertEqual(daily.netCents, 9_999 - 690)
    }

    func testCollectionSummaryClampsCategoryDeductedBelowZero() {
        let trip = UUID()
        let dinner = expense(2_690, on: date(2026, 10, 20), category: "餐饮", collection: trip)
        let entries: [LedgerEntry] = [
            dinner,
            expense(12_800, on: date(2026, 10, 20), category: "旅行", collection: trip),
            refund(2_690, on: date(2026, 10, 21), of: dinner.id),
        ]
        let summary = LedgerAggregator.collectionSummary(of: entries, collectionID: trip, calendar: calendar)
        XCTAssertEqual(summary.byCategory.map(\.name), ["旅行"], "餐饮被退款抵成 0 后剔除（与月汇总口径一致）")
        XCTAssertEqual(summary.netCents, 12_800)
    }

    func testOverflowIsFlaggedNotWrapped() {
        let trip = UUID()
        let entries: [LedgerEntry] = [
            expense(Int64.max - 100, on: date(2026, 10, 20), collection: trip),
            expense(500, on: date(2026, 10, 21), collection: trip),
        ]
        let breakdown = LedgerAggregator.collectionBreakdown(of: entries)
        XCTAssertTrue(breakdown.overflowed)
        XCTAssertEqual(breakdown.bucket(trip).expenseCents, Int64.max)
        let split = LedgerAggregator.collectionMonthSplit(of: entries, year: 2026, month: 10, calendar: calendar)
        XCTAssertTrue(split.overflowed)
        XCTAssertNil(split.dailyShare, "溢出时不伪造比例")
        XCTAssertTrue(LedgerAggregator.collectionSummary(of: entries, collectionID: trip, calendar: calendar).overflowed)
        XCTAssertFalse(LedgerAggregator.collectionBreakdown(of: []).overflowed)
    }

    // MARK: - 复审回归锚点（Arena review r1）

    /// 退款归属与「数组里谁在前」无关：先建索引再分桶（P0-1）。
    func testRefundAttributionIndependentOfArrayOrder() {
        let trip = UUID()
        let hotel = expense(12_800, on: date(2026, 10, 20), category: "旅行", collection: trip)
        let linkedRefund = refund(4_000, on: date(2026, 11, 5), of: hotel.id)
        let forward = [hotel, linkedRefund]
        let backward = [linkedRefund, hotel]
        for entries in [forward, backward] {
            let split = LedgerAggregator.collectionMonthSplit(of: entries, year: 2026, month: 11, calendar: calendar)
            XCTAssertEqual(split.specialCents, -4_000, "跨月退款抵扣专项，与输入顺序无关")
            XCTAssertEqual(split.daily.netCents, 0)
        }
    }

    /// 退款日期早于原支出（数据异常）：仍按原支出的桶归属，恒等式不破（P0-1）。
    func testRefundEarlierThanOriginalStillAttributed() {
        let trip = UUID()
        let hotel = expense(12_800, on: date(2026, 10, 20), category: "旅行", collection: trip)
        let earlyRefund = refund(1_000, on: date(2026, 10, 19), of: hotel.id)
        let split = LedgerAggregator.collectionMonthSplit(of: [hotel, earlyRefund], year: 2026, month: 10, calendar: calendar)
        XCTAssertEqual(split.daily.netCents, 0)
        XCTAssertEqual(split.specialCents, 11_800)
        XCTAssertEqual(split.totalCents, 11_800)
        let summary = LedgerAggregator.monthSummary(of: [hotel, earlyRefund], year: 2026, month: 10, calendar: calendar)
        XCTAssertEqual(split.totalCents, summary.netExpenseCents, "异常数据下恒等式仍成立")
    }

    /// 原支出被删（拆分会删原账）后，退款归日常残差桶；拆分出的子账目仍在专项（P2-10 拆分孤儿退款）。
    func testRefundAfterOriginalDeletedGoesToDaily() {
        let trip = UUID()
        let originalID = UUID()
        let child = expense(6_400, on: date(2026, 10, 20), category: "旅行", collection: trip)
        let linkedRefund = refund(2_000, on: date(2026, 10, 22), of: originalID)
        // 原支出已不在集合里（拆分删除），子账目继承归属
        let split = LedgerAggregator.collectionMonthSplit(of: [child, linkedRefund], year: 2026, month: 10, calendar: calendar)
        XCTAssertEqual(split.specialCents, 6_400, "退款找不到原支出 → 日常残差，不抵扣专项")
        XCTAssertEqual(split.daily.netCents, -2_000)
        XCTAssertEqual(split.totalCents, 4_400)
    }

    /// 溢出语义：netCents 为饱和值且 overflowed 置位——饱和值不得再当真实金额展示（P0-2）。
    func testOverflowBucketKeepsFlagAndSaturatedValue() {
        let trip = UUID()
        let entries = [
            expense(Int64.max - 100, on: date(2026, 10, 20), collection: trip),
            expense(500, on: date(2026, 10, 21), collection: trip),
            refund(300, on: date(2026, 10, 22), of: UUID()),
        ]
        let breakdown = LedgerAggregator.collectionBreakdown(of: entries)
        XCTAssertTrue(breakdown.overflowed)
        XCTAssertTrue(breakdown.bucket(trip).overflowed)
        XCTAssertEqual(breakdown.bucket(trip).expenseCents, Int64.max, "饱和值：只作占位，禁止展示")
        let summary = LedgerAggregator.collectionSummary(of: entries, collectionID: trip, calendar: calendar)
        XCTAssertTrue(summary.overflowed)
        let split = LedgerAggregator.collectionMonthSplit(of: entries, year: 2026, month: 10, calendar: calendar)
        XCTAssertTrue(split.overflowed)
        XCTAssertNil(split.dailyShare, "溢出时比例无意义")
    }

    func testEmptyInputs() {
        let empty = LedgerAggregator.collectionBreakdown(of: [])
        XCTAssertEqual(empty.daily.netCents, 0)
        XCTAssertEqual(empty.specialNetCents, 0)
        XCTAssertTrue(empty.special.isEmpty)
        XCTAssertEqual(empty.bucket(UUID()).count, 0)
        XCTAssertTrue(LedgerAggregator.collectionEntries(of: [], collectionID: nil).isEmpty)
        let summary = LedgerAggregator.collectionSummary(of: [], collectionID: nil, calendar: calendar)
        XCTAssertEqual(summary.netCents, 0)
        XCTAssertNil(summary.firstDate)
        XCTAssertTrue(summary.byCategory.isEmpty)
        XCTAssertTrue(summary.byDay.isEmpty)
    }
}
