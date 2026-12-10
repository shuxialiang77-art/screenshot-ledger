import Foundation

// MARK: - 桌面小组件快照（App Group 共享数据）

/// 小组件「今日明细」里的一行：只有展示所需字段。
/// 隐私铁律：不含备注、不含 OCR 全文、不含原始截图——快照永不携带这些内容。
public struct WidgetTxnBrief: Codable, Sendable, Equatable, Hashable {
    public let merchantName: String?
    public let categoryName: String?
    /// 恒为正数（分），方向看 isExpense。
    public let amountCents: Int64
    public let isExpense: Bool

    public init(merchantName: String?, categoryName: String?, amountCents: Int64, isExpense: Bool) {
        self.merchantName = merchantName
        self.categoryName = categoryName
        self.amountCents = amountCents
        self.isExpense = isExpense
    }
}

/// 月分类 Top N 的一行（大尺寸「预算仪表盘」用）。
public struct WidgetCategoryBrief: Codable, Sendable, Equatable, Hashable {
    public let name: String
    public let amountCents: Int64

    public init(name: String, amountCents: Int64) {
        self.name = name
        self.amountCents = amountCents
    }
}

/// 小尺寸 C「区间收支」：收支页自定义区间的聚合快照。
/// 口径与统计页汇总卡逐字一致：支出跟随 netExpenseMode，结余 = 收入 − 支出。
/// 可选字段（v1 快照无此键 → 解码 nil → 组件显示引导态，不误当数据）。
public struct WidgetRangeBrief: Codable, Sendable, Equatable {
    /// 区间文案「12月1日 - 12月7日」（写入时格式化，组件不重算）。
    public let title: String
    /// 区间支出（净口径跟随快照 netExpenseMode，同统计页 headline 数字）。
    public let expenseCents: Int64
    public let incomeCents: Int64
    /// 含首尾的自然日数（日均分母，同统计页「日均」口径）。
    public let dayCount: Int
    /// 用户选择的区间结束日 "2026-12-15"（「日均可花」的剩余天数要按今天翻篇重算，
    /// 必须有日期本体；v0 快照缺此键 → nil → 视图隐藏「日均可花」行）。
    public let endKey: String?

    public init(title: String, expenseCents: Int64, incomeCents: Int64, dayCount: Int,
                endKey: String? = nil) {
        self.title = title
        self.expenseCents = expenseCents
        self.incomeCents = incomeCents
        self.dayCount = dayCount
        self.endKey = endKey
    }
}

/// 近 N 日柱状图的一个点（跨月，含 0 消费日）。
/// incomeCents 可选：v1 快照无此字段，解码后为 nil（视图按「无收入数据」兜底，
/// 不得当 0 展示）；v2 起写入当日收入（无收入日写 nil，省 JSON 体积）。
public struct WidgetDayAmount: Codable, Sendable, Equatable, Hashable {
    /// "2026-12-07"（en_US_POSIX，跨进程稳定）。
    public let dayKey: String
    public let expenseCents: Int64
    public let incomeCents: Int64?

    public init(dayKey: String, expenseCents: Int64, incomeCents: Int64? = nil) {
        self.dayKey = dayKey
        self.expenseCents = expenseCents
        self.incomeCents = incomeCents
    }
}

/// 主 App → 小组件的唯一数据通道：App Group 容器里的一个 JSON 文件。
/// 只装聚合结果（月汇总、每日金额、预算、当日明细前几条），不含任何明细外内容。
/// 小组件渲染时用 `WidgetMath` 结合「当前时刻」重算今日/剩余——跨零点不必等 App 重写快照。
public struct WidgetSnapshot: Codable, Sendable, Equatable {
    public var version: Int
    /// "2026-12"；小组件用它判断月份是否已翻篇（翻篇则提示打开 App）。
    public var monthKey: String
    public var year: Int
    public var month: Int
    /// 本月支出（毛口径，同统计页总额）。
    public var monthExpenseCents: Int64
    /// 本月净支出（关联退款已抵扣，同预算页净口径）。
    public var monthNetExpenseCents: Int64
    public var monthIncomeCents: Int64
    /// 本月总预算（nil = 没设预算，小组件隐藏「今日可花」）。
    public var monthlyBudgetCents: Int64?
    /// 当月每日支出（毛口径，key = 1...31；同统计页日柱）。
    public var dailyExpenseByDay: [Int: Int64]
    /// 近 N 日序列（最旧在前，含 0 消费日）。
    public var recentDays: [WidgetDayAmount]
    /// 明细所属日（一般=生成当天；跨零点后组件标注真实日期，不冒充「今天」）。
    public var detailDayKey: String
    /// 当日支出总笔数（明细被截断时，视图显示「共 N 笔」用）。
    public var detailTotalCount: Int
    /// 明细（金额降序，上限在 builder 参数里）。
    public var detail: [WidgetTxnBrief]
    /// 本月支出分类 Top（降序，大尺寸仪表盘用）。
    public var topCategories: [WidgetCategoryBrief]
    /// 收支页自定义区间的聚合（小尺寸 C「区间收支」；nil = 用户未设自定义区间）。
    /// 可选字段：v1 快照无此键解码为 nil，向后兼容。
    public var range: WidgetRangeBrief?
    /// 快照生成时的净支出开关（渲染时决定月已花口径）。
    public var netExpenseMode: Bool
    /// v3 起存在：预算考核口径的月已花（净额，大额标记支出已剔除，Stage 43）。
    /// 可选字段：旧快照无此键解码为 nil → 渲染回落 monthNetExpenseCents（全口径）。
    public var budgetNetSpentCents: Int64?
    /// v3 起存在：预算考核口径的月已花（毛额）。nil 回落 monthExpenseCents。
    public var budgetGrossSpentCents: Int64?
    /// 周起始日（月历网格用），与设置页「日历周起始日」同源。
    public var weekStartMonday: Bool
    public var generatedAt: Date

    public static let currentVersion = 3

    public init(version: Int = WidgetSnapshot.currentVersion,
                monthKey: String, year: Int, month: Int,
                monthExpenseCents: Int64, monthNetExpenseCents: Int64, monthIncomeCents: Int64,
                monthlyBudgetCents: Int64?,
                dailyExpenseByDay: [Int: Int64],
                recentDays: [WidgetDayAmount],
                detailDayKey: String, detailTotalCount: Int, detail: [WidgetTxnBrief],
                topCategories: [WidgetCategoryBrief],
                netExpenseMode: Bool, weekStartMonday: Bool,
                generatedAt: Date,
                range: WidgetRangeBrief? = nil,
                budgetNetSpentCents: Int64? = nil,
                budgetGrossSpentCents: Int64? = nil) {
        self.version = version
        self.monthKey = monthKey
        self.year = year
        self.month = month
        self.monthExpenseCents = monthExpenseCents
        self.monthNetExpenseCents = monthNetExpenseCents
        self.monthIncomeCents = monthIncomeCents
        self.monthlyBudgetCents = monthlyBudgetCents
        self.dailyExpenseByDay = dailyExpenseByDay
        self.recentDays = recentDays
        self.detailDayKey = detailDayKey
        self.detailTotalCount = detailTotalCount
        self.detail = detail
        self.topCategories = topCategories
        self.range = range
        self.netExpenseMode = netExpenseMode
        self.budgetNetSpentCents = budgetNetSpentCents
        self.budgetGrossSpentCents = budgetGrossSpentCents
        self.weekStartMonday = weekStartMonday
        self.generatedAt = generatedAt
    }
}

// MARK: - 构建

/// 从值类型账目构建快照。App 层负责把 SwiftData 模型映成 `[LedgerEntry]`（`Transaction.ledgerEntry`），
/// 本类型保持纯函数以便在任意平台单测。
public enum WidgetSnapshotBuilder {

    /// - Parameters:
    ///   - monthlyBudgetCents: 当月总预算（nil = 未设）。
    ///   - netExpenseMode: 预算口径开关（与设置页「统计按净支出」同源）。
    ///   - recentDayCount: 近 N 日柱状图天数（默认 14）。
    ///   - detailLimit: 当日明细上限（默认 5）。
    ///   - customRange: 收支页自定义区间（nil = 未设置；首尾可交换，与统计页 dayRange 同语义）。
    public static func build(entries: [LedgerEntry],
                             monthlyBudgetCents: Int64?,
                             now: Date,
                             calendar: Calendar = .current,
                             netExpenseMode: Bool,
                             weekStartMonday: Bool,
                             recentDayCount: Int = 14,
                             detailLimit: Int = 5,
                             customRangeStart: Date? = nil,
                             customRangeEnd: Date? = nil) -> WidgetSnapshot {
        let comps = calendar.dateComponents([.year, .month], from: now)
        let year = comps.year ?? 2026
        let month = comps.month ?? 1
        let summary = LedgerAggregator.monthSummary(of: entries, year: year, month: month, calendar: calendar)
        // 预算考核口径的月已花单独写入（Stage 43）：大额标记支出不进预算，
        // 组件的预算圆环/仪表盘与 App 首页预算卡同口径。
        let budget = LedgerAggregator.budgetSpending(of: entries, year: year, month: month, calendar: calendar)

        var daily: [Int: Int64] = [:]
        for day in summary.dailyExpenses {
            daily[day.day] = day.expenseCents
        }

        // 近 N 日（含今天，跨月）：半开区间 [start, startOfDay(now)+1d)。
        // 收入按日单独聚合（rangeSummary.daily 只有支出）；不计入统计的收入不进快照。
        let todayStart = calendar.startOfDay(for: now)
        let span = max(1, recentDayCount)
        let recentStart = calendar.date(byAdding: .day, value: -(span - 1), to: todayStart) ?? todayStart
        let recentEnd = calendar.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart
        var incomeByDay: [Date: Int64] = [:]
        for entry in entries where entry.type == .income && !entry.excludeFromStats {
            let day = calendar.startOfDay(for: entry.transactionDate)
            if day >= recentStart && day < recentEnd {
                incomeByDay[day, default: 0] += entry.amountCents
            }
        }
        let recent = LedgerAggregator.rangeSummary(of: entries, from: recentStart, to: recentEnd, calendar: calendar)
            .daily
            .map { point in
                WidgetDayAmount(dayKey: WidgetDayKey.string(from: point.date, calendar: calendar),
                                expenseCents: point.expenseCents,
                                incomeCents: incomeByDay[point.date])
            }

        // 当日明细：只取今天的支出（转账/收入/不计入统计一律不进小组件），金额降序。
        let todayEntries = entries.filter {
            $0.type == .expense && !$0.excludeFromStats
                && calendar.isDate($0.transactionDate, inSameDayAs: now)
        }
        let briefs = todayEntries
            .map { WidgetTxnBrief(merchantName: $0.merchantName ?? LedgerAggregator.unrecordedMerchantName,
                                  categoryName: $0.categoryName,
                                  amountCents: $0.amountCents,
                                  isExpense: true) }
            .sorted { lhs, rhs in
                if lhs.amountCents != rhs.amountCents { return lhs.amountCents > rhs.amountCents }
                return (lhs.merchantName ?? "") < (rhs.merchantName ?? "")
            }
            .prefix(max(1, detailLimit))

        // 自定义区间（小 C「区间收支」）：口径与统计页汇总卡逐字一致——
        // 支出跟随 netExpenseMode（headline 数字）、结余 = 收入 − 支出、日均分母含首尾。
        var rangeBrief: WidgetRangeBrief?
        if let rangeStart = customRangeStart, let rangeEnd = customRangeEnd {
            let (start, endExclusive) = LedgerAggregator.dayRange(from: rangeStart, to: rangeEnd, calendar: calendar)
            let totals = LedgerAggregator.rangeSummary(of: entries, from: start, to: endExclusive, calendar: calendar)
            let dayCount = calendar.dateComponents([.day], from: start, to: endExclusive).day ?? 1
            let displayEnd = calendar.date(byAdding: .day, value: -1, to: endExclusive) ?? endExclusive
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "zh_CN")
            formatter.timeZone = calendar.timeZone // 跟随传入日历的时区：跨时区设备上日期文案不得漂移（CI/UTC 实测抓出）
            formatter.dateFormat = "M月d日"
            rangeBrief = WidgetRangeBrief(
                title: "\(formatter.string(from: start)) - \(formatter.string(from: displayEnd))",
                expenseCents: netExpenseMode ? totals.netExpenseCents : totals.totalExpenseCents,
                incomeCents: totals.totalIncomeCents,
                dayCount: max(1, dayCount),
                endKey: WidgetDayKey.string(from: displayEnd, calendar: calendar))
        }

        return WidgetSnapshot(
            monthKey: WidgetDayKey.monthKey(year: year, month: month),
            year: year, month: month,
            monthExpenseCents: summary.totalExpenseCents,
            monthNetExpenseCents: summary.netExpenseCents,
            monthIncomeCents: summary.totalIncomeCents,
            monthlyBudgetCents: monthlyBudgetCents,
            dailyExpenseByDay: daily,
            recentDays: recent,
            detailDayKey: WidgetDayKey.string(from: now, calendar: calendar),
            detailTotalCount: todayEntries.count,
            detail: Array(briefs),
            topCategories: summary.topExpenseCategories
                .prefix(3)
                .map { WidgetCategoryBrief(name: $0.name, amountCents: $0.amountCents) },
            netExpenseMode: netExpenseMode,
            weekStartMonday: weekStartMonday,
            generatedAt: now,
            range: rangeBrief,
            budgetNetSpentCents: budget.netExpenseCents,
            budgetGrossSpentCents: budget.grossExpenseCents)
    }
}

// MARK: - 日期 key（跨进程稳定编码）

public enum WidgetDayKey {
    /// `Date → "2026-12-07"`。
    public static func string(from date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }

    /// `"2026-12-07" → Date`（key 由 `string(from:calendar:)` 的日历分量写就，
    /// 用同一日历还原才能与 now 的区间比较对齐；解析失败返回 nil）。
    public static func date(from key: String, calendar: Calendar = .current) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var dc = DateComponents()
        dc.year = parts[0]; dc.month = parts[1]; dc.day = parts[2]
        return calendar.date(from: dc)
    }

    /// `2026-12`。
    public static func monthKey(year: Int, month: Int) -> String {
        String(format: "%04d-%02d", year, month)
    }

    /// 当月 key（配合 now 判断快照是否翻篇）。
    public static func monthKey(of date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month], from: date)
        return monthKey(year: comps.year ?? 0, month: comps.month ?? 0)
    }
}

// MARK: - 渲染期计算

/// 小组件视图层在「渲染时刻」结合快照重算的口径。
/// 关键点：今日已花/今日可花不写入快照，而是查 `dailyExpenseByDay`——
/// 这样跨零点后系统按 policy 重拉 Timeline 即可得到正确的新一天数字，无需 App 先写快照。
public enum WidgetMath {

    /// 月已花（预算考核口径，与首页预算卡一致）。
    /// v3 快照起预算口径单独写入（大额标记支出已剔除）；旧快照缺此键 → 回落全口径
    /// monthNetExpenseCents / monthExpenseCents（与该快照生成时的 App 行为一致）。
    public static func monthSpentCents(of snapshot: WidgetSnapshot) -> Int64 {
        if snapshot.netExpenseMode {
            return snapshot.budgetNetSpentCents ?? snapshot.monthNetExpenseCents
        }
        return snapshot.budgetGrossSpentCents ?? snapshot.monthExpenseCents
    }

    /// 快照月份是否已翻篇（如快照停在 11 月、现在已是 12 月）。
    public static func isStaleMonth(_ snapshot: WidgetSnapshot, now: Date, calendar: Calendar = .current) -> Bool {
        snapshot.monthKey != WidgetDayKey.monthKey(of: now, calendar: calendar)
    }

    /// 今日已花（毛口径，同首页「今日」）。跨月/翻篇返回 0。
    public static func todayExpenseCents(of snapshot: WidgetSnapshot, now: Date,
                                         calendar: Calendar = .current) -> Int64 {
        guard !isStaleMonth(snapshot, now: now, calendar: calendar) else { return 0 }
        return snapshot.dailyExpenseByDay[calendar.component(.day, from: now)] ?? 0
    }

    /// 昨日已花（毛口径）。今天是 1 号时返回 0（上一天在上个月，快照里没有）。
    public static func yesterdayExpenseCents(of snapshot: WidgetSnapshot, now: Date,
                                             calendar: Calendar = .current) -> Int64 {
        guard !isStaleMonth(snapshot, now: now, calendar: calendar) else { return 0 }
        let day = calendar.component(.day, from: now)
        guard day > 1 else { return 0 }
        return snapshot.dailyExpenseByDay[day - 1] ?? 0
    }

    /// 今日可花 = (月预算 − 月已花) ÷ 剩余天数（含今天），与首页「日均还可花」同口径。
    /// 未设预算 / 快照翻篇返回 nil（视图隐藏「今日可花」）；超支返回负数（视图转超支态）。
    public static func spendableTodayCents(of snapshot: WidgetSnapshot, now: Date,
                                           calendar: Calendar = .current) -> Int64? {
        guard let budget = snapshot.monthlyBudgetCents,
              !isStaleMonth(snapshot, now: now, calendar: calendar) else { return nil }
        return LedgerAggregator.dailySpendAllowanceCents(budgetCents: budget,
                                                         spentCents: monthSpentCents(of: snapshot),
                                                         now: now, calendar: calendar)
    }

    /// 预算进度（已花/预算）。未设预算返回 nil；可 > 1（调用方自行 clamp 展示）。
    public static func budgetProgress(of snapshot: WidgetSnapshot, now: Date,
                                      calendar: Calendar = .current) -> Double? {
        guard let budget = snapshot.monthlyBudgetCents, budget > 0,
              !isStaleMonth(snapshot, now: now, calendar: calendar) else { return nil }
        return Double(monthSpentCents(of: snapshot)) / Double(budget)
    }

    // MARK: 本周（v2 版式：小 A 本周花费 / 中尺寸本周账周）

    /// 本周区间（半开 [start, start+7d)），start = 周起始日 00:00（周一起始跟随设置）。
    public static func weekInterval(of now: Date, weekStartMonday: Bool,
                                    calendar: Calendar = .current) -> (start: Date, end: Date) {
        var cal = calendar
        cal.firstWeekday = weekStartMonday ? 2 : 1
        let start = cal.dateInterval(of: .weekOfMonth, for: now)?.start ?? cal.startOfDay(for: now)
        let end = cal.date(byAdding: .day, value: 7, to: start) ?? start
        return (start, end)
    }

    /// 周标题「12月第2周」（跨月周跟随 today 所在月，与系统 weekOfMonth 同口径）。
    public static func weekTitle(of now: Date, weekStartMonday: Bool,
                                 calendar: Calendar = .current) -> String {
        var cal = calendar
        cal.firstWeekday = weekStartMonday ? 2 : 1
        let comps = cal.dateComponents([.month, .weekOfMonth], from: now)
        return "\(comps.month ?? 0)月第\(comps.weekOfMonth ?? 0)周"
    }

    /// 周区间文案「12/7 – 12/13」。
    public static func weekRangeText(of now: Date, weekStartMonday: Bool,
                                     calendar: Calendar = .current) -> String {
        let (start, end) = weekInterval(of: now, weekStartMonday: weekStartMonday, calendar: calendar)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = calendar.timeZone // 跟随传入日历的时区：跨时区设备上周区间文案不得漂移（CI/UTC 实测抓出）
        formatter.dateFormat = "M/d"
        let lastDay = calendar.date(byAdding: .day, value: -1, to: end) ?? end
        return "\(formatter.string(from: start)) – \(formatter.string(from: lastDay))"
    }

    /// 本周至今支出（毛口径，含今天；数据源 recentDays ≤14 天必覆盖整周）。
    public static func weekExpenseCents(of snapshot: WidgetSnapshot, now: Date, weekStartMonday: Bool,
                                        calendar: Calendar = .current) -> Int64 {
        weekTotals(of: snapshot, now: now, weekStartMonday: weekStartMonday, calendar: calendar).expense
    }

    /// 本周至今收入（净收支入口不计；快照无收入数据（v1 旧快照）时为 nil → 视图隐藏收入）。
    public static func weekIncomeCents(of snapshot: WidgetSnapshot, now: Date, weekStartMonday: Bool,
                                       calendar: Calendar = .current) -> Int64? {
        weekTotals(of: snapshot, now: now, weekStartMonday: weekStartMonday, calendar: calendar).income
    }

    /// 本周日均支出 = 本周至今 ÷ 本周已过天数（含今天）。
    public static func weekDailyAverageCents(of snapshot: WidgetSnapshot, now: Date, weekStartMonday: Bool,
                                             calendar: Calendar = .current) -> Int64? {
        var cal = calendar
        cal.firstWeekday = weekStartMonday ? 2 : 1
        let interval = weekInterval(of: now, weekStartMonday: weekStartMonday, calendar: calendar)
        let elapsed = (cal.dateComponents([.day], from: interval.start, to: now).day ?? 0) + 1
        guard elapsed > 0 else { return nil }
        return weekExpenseCents(of: snapshot, now: now, weekStartMonday: weekStartMonday, calendar: calendar) / Int64(elapsed)
    }

    /// 周环比：本周至今 vs 上周同期（同星期几数对比，不用全周比部分周）。
    /// 上周同期合计为 0 时返回 nil（避免「−100%」式的误导）。
    public static func weekOverWeekPercent(of snapshot: WidgetSnapshot, now: Date, weekStartMonday: Bool,
                                           calendar: Calendar = .current) -> Int? {
        let totals = weekTotals(of: snapshot, now: now, weekStartMonday: weekStartMonday, calendar: calendar)
        guard totals.previous > 0 else { return nil }
        let delta = Double(totals.expense - totals.previous) / Double(totals.previous)
        return Int((delta * 100).rounded())
    }

    /// 上周同期支出（上周的第 1...N 天，N = 本周已过天数；0 = 同期没花）。
    public static func lastWeekSamePeriodCents(of snapshot: WidgetSnapshot, now: Date, weekStartMonday: Bool,
                                               calendar: Calendar = .current) -> Int64 {
        weekTotals(of: snapshot, now: now, weekStartMonday: weekStartMonday, calendar: calendar).previous
    }

    /// 周合计私有实现：一次遍历 recentDays 同时算本周支出/收入与上周同期。
    private static func weekTotals(of snapshot: WidgetSnapshot, now: Date, weekStartMonday: Bool,
                                   calendar: Calendar) -> (expense: Int64,
                                                           income: Int64?,
                                                           previous: Int64) {
        var cal = calendar
        cal.firstWeekday = weekStartMonday ? 2 : 1
        let interval = weekInterval(of: now, weekStartMonday: weekStartMonday, calendar: calendar)
        let lastWeekStart = cal.date(byAdding: .day, value: -7, to: interval.start) ?? interval.start
        let elapsed = (cal.dateComponents([.day], from: interval.start, to: now).day ?? 0) + 1

        var expense: Int64 = 0
        var income: Int64 = 0
        var sawIncomeData = false
        var previous: Int64 = 0
        for day in snapshot.recentDays {
            guard let date = WidgetDayKey.date(from: day.dayKey, calendar: cal) else { continue }
            if date >= interval.start && date < interval.end {
                expense += day.expenseCents
                if day.incomeCents != nil { sawIncomeData = true }
                income += day.incomeCents ?? 0
            } else if date >= lastWeekStart && date < interval.start {
                // 上周同期：只计与本周已过天数相同的头 N 天
                if (cal.dateComponents([.day], from: lastWeekStart, to: date).day ?? 0) < elapsed {
                    previous += day.expenseCents
                }
            }
        }
        return (expense, sawIncomeData ? income : nil, previous)
    }

    // MARK: 预算燃尽（大 B 预算仪表盘）

    /// 燃尽预估：月已花 ÷ 已过天数 × 当月天数。快照翻篇返回 nil；
    /// overBudgetCents：nil = 未设预算；正 = 按当前速度将超支的金额。
    public static func monthBurnForecast(of snapshot: WidgetSnapshot, now: Date,
                                         calendar: Calendar = .current)
        -> (forecastCents: Int64, overBudgetCents: Int64?)? {
        guard !isStaleMonth(snapshot, now: now, calendar: calendar) else { return nil }
        let day = calendar.component(.day, from: now)
        guard day >= 1 else { return nil }
        let daysInMonth = calendar.range(of: .day, in: .month, for: now)?.count ?? 30
        let spent = monthSpentCents(of: snapshot)
        let forecast = spent / Int64(day) * Int64(daysInMonth)
        let over = snapshot.monthlyBudgetCents.map { forecast - $0 }
        return (forecast, over)
    }

    /// 下一个周起始日 00:00（Timeline 周翻篇 policy 用；已在本周首日 0 点之后即下周）。
    public static func nextWeekStart(after date: Date, weekStartMonday: Bool,
                                     calendar: Calendar = .current) -> Date? {
        var cal = calendar
        cal.firstWeekday = weekStartMonday ? 2 : 1
        var comps = DateComponents()
        comps.weekday = weekStartMonday ? 2 : 1
        comps.hour = 0
        return cal.nextDate(after: date, matching: comps, matchingPolicy: .nextTimePreservingSmallerComponents)
    }

    /// 本月各周柱（大 A 月历账本）：按「当月各日所在 weekOfMonth」聚合毛支出，
    /// 未来周 isFuture = true（画空柱不误导为 0）。
    public static func monthWeekBars(of snapshot: WidgetSnapshot, now: Date, weekStartMonday: Bool,
                                     calendar: Calendar = .current)
        -> [(index: Int, cents: Int64, isCurrent: Bool, isFuture: Bool)] {
        guard !isStaleMonth(snapshot, now: now, calendar: calendar) else { return [] }
        var cal = calendar
        cal.firstWeekday = weekStartMonday ? 2 : 1
        let todayWeek = cal.dateComponents([.weekOfMonth], from: now).weekOfMonth ?? 0
        var sums: [Int: Int64] = [:]
        let daysInMonth = calendar.range(of: .day, in: .month, for: now)?.count ?? 0
        for day in 1...max(1, daysInMonth) {
            var dc = DateComponents()
            dc.year = snapshot.year; dc.month = snapshot.month; dc.day = day
            guard let date = calendar.date(from: dc),
                  let week = cal.dateComponents([.weekOfMonth], from: date).weekOfMonth else { continue }
            sums[week, default: 0] += snapshot.dailyExpenseByDay[day] ?? 0
        }
        return sums.keys.sorted().map { week in
            (week, sums[week] ?? 0, week == todayWeek, week > todayWeek)
        }
    }

    // MARK: 区间收支（小 C）

    /// 支出 ÷ 收入（可 > 1：花得比收入多，环画满但百分比显示真实值、转红）。
    /// 无区间数据 → nil；收入 ≤ 0：有支出 → 1.0（满环），否则 0。
    public static func rangeSpendRatio(of snapshot: WidgetSnapshot) -> Double? {
        guard let range = snapshot.range else { return nil }
        if range.incomeCents > 0 {
            return Double(range.expenseCents) / Double(range.incomeCents)
        }
        return range.expenseCents > 0 ? 1.0 : 0.0
    }

    /// 支出占收入的整数百分比（收入 ≤ 0 时无稳定百分比 → nil，视图显示「—」）。
    public static func rangeSpendPercent(of snapshot: WidgetSnapshot) -> Int? {
        guard let range = snapshot.range, range.incomeCents > 0 else { return nil }
        return Int((Double(range.expenseCents) / Double(range.incomeCents) * 100).rounded())
    }

    /// 区间结余（收入 − 支出，毛口径同统计页「结余」）。
    public static func rangeBalanceCents(of snapshot: WidgetSnapshot) -> Int64? {
        guard let range = snapshot.range else { return nil }
        return range.incomeCents - range.expenseCents
    }

    /// 区间日均支出（同统计页「日均」口径：区间支出 ÷ 含首尾天数）。
    public static func rangeDailyAverageCents(of snapshot: WidgetSnapshot) -> Int64? {
        guard let range = snapshot.range else { return nil }
        return range.expenseCents / Int64(max(1, range.dayCount))
    }

    /// 区间「日均可花」= 结余 ÷ 区间剩余天数（剩余含今天，与首页「日均还可花」同约定；
    /// 区间已结束 / 未存结束日 / 结余 ≤ 0 → nil，视图隐藏该行）。
    public static func rangeDailyAllowanceCents(of snapshot: WidgetSnapshot, now: Date,
                                                calendar: Calendar = .current) -> Int64? {
        guard let range = snapshot.range,
              let endKey = range.endKey,
              let end = WidgetDayKey.date(from: endKey, calendar: calendar) else { return nil }
        let today = calendar.startOfDay(for: now)
        guard today <= end else { return nil }
        let remaining = (calendar.dateComponents([.day], from: today, to: end).day ?? -1) + 1
        guard remaining > 0 else { return nil }
        let balance = range.incomeCents - range.expenseCents
        guard balance > 0 else { return nil }
        return balance / Int64(remaining)
    }
}

// MARK: - 小组件紧凑金额（月历格 / 柱状图注）

public enum WidgetMoney {
    /// 月历格里的紧凑展示：`8600 → "86"`、`123_4500 → "1234"`、`1_234_500 → "1.2w"`。
    /// 只取整数元、无千分位，四位数以上缩写成 w（中文语境），保证日历格不溢出。
    public static func compact(cents: Int64) -> String {
        let magnitude = cents == .min ? Int64.max : Int64(abs(cents))
        let yuan = magnitude / 100
        if yuan < 10_000 {
            return String(yuan)
        }
        let w = Double(yuan) / 10_000.0
        let text = w >= 1000 ? String(format: "%.0fw", w) : String(format: "%.1fw", w)
        // "1.0w" → "1w"
        return text.hasSuffix(".0w") ? String(text.dropLast(3)) + "w" : text
    }
}
