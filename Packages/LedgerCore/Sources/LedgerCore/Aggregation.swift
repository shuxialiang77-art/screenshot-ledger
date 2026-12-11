import Foundation

/// 聚合用的只读账目投影：App 层把 SwiftData 模型映射为该结构，聚合逻辑即可在任意平台单测。
public struct LedgerEntry: Sendable, Hashable {
    public let id: UUID
    public let type: TxnType
    public let amountCents: Int64
    public let categoryName: String?
    public let transactionDate: Date
    /// 商户归一化 key（Dedupe.merchantKey），退款匹配用。
    public let merchantKey: String?
    /// 商户展示名（下钻页「商户 Top」用）。
    public let merchantName: String?
    /// 该笔为退款（类型为收入）。
    public let isRefund: Bool
    /// 退款关联的原支出 id（isRefund 时可选）。
    public let relatedID: UUID?
    /// 不计入统计（垫付、自己转自己等）；聚合时整体跳过。
    public let excludeFromStats: Bool
    /// 大额不进预算（Stage 43）：不参与预算考核，但仍进统计与排行——
    /// 大额钱确实花了，花在哪要如实反映，只是不该把月预算打爆。
    /// 语义层级：excludeFromStats ⊃ excludeFromBudget（「不计入统计」的账目两者皆不计入）。
    public let excludeFromBudget: Bool
    /// 资金账户名（钱迹口径：每笔账单挂在账户上；转账为转出账户）。
    public let accountName: String?
    /// 转账转入账户（仅 type == .transfer 时有值）。
    public let toAccountName: String?
    /// 所属专项（Stage 30）；nil = 日常开销。只对支出有意义，关联退款按原支出的归属抵扣。
    public let collectionID: UUID?
    /// 安全可花手动标记（Stage 44，仅收入有意义）：nil = 无手动标记（按分类默认推断），
    /// true = 手动计入可花，false = 手动旁路。推断规则见 SafeToSpend.isPayrollCategory。
    public let safeToSpendMark: Bool?

    public init(id: UUID = UUID(), type: TxnType, amountCents: Int64,
                categoryName: String?, transactionDate: Date,
                merchantKey: String? = nil, merchantName: String? = nil,
                isRefund: Bool = false,
                relatedID: UUID? = nil, excludeFromStats: Bool = false,
                excludeFromBudget: Bool = false,
                accountName: String? = nil, toAccountName: String? = nil,
                collectionID: UUID? = nil, safeToSpendMark: Bool? = nil) {
        self.id = id
        self.type = type
        self.amountCents = amountCents
        self.categoryName = categoryName
        self.transactionDate = transactionDate
        self.merchantKey = merchantKey
        self.merchantName = merchantName
        self.isRefund = isRefund
        self.relatedID = relatedID
        self.excludeFromStats = excludeFromStats
        self.excludeFromBudget = excludeFromBudget
        self.accountName = accountName
        self.toAccountName = toAccountName
        self.collectionID = collectionID
        self.safeToSpendMark = safeToSpendMark
    }
}

public struct DailyAmount: Sendable, Hashable {
    public let day: Int
    public let expenseCents: Int64
}

/// 自定义区间的每日序列：x 轴需要真实日期（可能跨月）。
public struct DailyPoint: Sendable, Hashable {
    public let date: Date
    public let expenseCents: Int64
}

public struct MonthlyAmount: Sendable, Hashable {
    public let month: Int
    public let expenseCents: Int64
    public let incomeCents: Int64
}

/// 日历格聚合：某一天的支出/收入/笔数。
public struct DayAggregate: Sendable, Hashable {
    public let expenseCents: Int64
    public let incomeCents: Int64
    public let count: Int

    public init(expenseCents: Int64 = 0, incomeCents: Int64 = 0, count: Int = 0) {
        self.expenseCents = expenseCents
        self.incomeCents = incomeCents
        self.count = count
    }
}

public struct CategoryTotal: Sendable, Hashable {
    public let name: String
    public let amountCents: Int64
    /// 占本月总支出的比例 0...1。
    public let share: Double
}

public struct MonthSummary: Sendable, Hashable {
    public let year: Int
    public let month: Int
    public let totalExpenseCents: Int64
    public let totalIncomeCents: Int64
    /// 收入 − 支出。
    public let balanceCents: Int64
    /// 全月每日支出序列（1...月末，含 0 消费日）。
    public let dailyExpenses: [DailyAmount]
    /// 支出分类排行（降序，已扣除关联退款）。
    public let topExpenseCategories: [CategoryTotal]
    public let largestExpenseCategory: String?
    /// 本月已关联到原支出的退款合计（未关联的退款只算收入）。
    public let linkedRefundCents: Int64
    /// 净支出 = 支出 − 关联退款。
    public let netExpenseCents: Int64
}

/// 月度聚合（首页与统计页共用）。
public enum LedgerAggregator {

    public static func monthRange(year: Int, month: Int, calendar: Calendar = .current) -> (start: Date, end: Date)? {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        comps.hour = 0
        comps.minute = 0
        comps.second = 0
        guard let start = calendar.date(from: comps) else { return nil }
        var next = comps
        if month == 12 {
            next.year = year + 1
            next.month = 1
        } else {
            next.month = month + 1
        }
        guard let end = calendar.date(from: next) else { return nil }
        return (start, end)
    }

    public static func entries(inMonth month: Int, ofYear year: Int, of entries: [LedgerEntry],
                               calendar: Calendar = .current) -> [LedgerEntry] {
        guard let range = monthRange(year: year, month: month, calendar: calendar) else { return [] }
        return entries.filter { $0.transactionDate >= range.start && $0.transactionDate < range.end }
    }

    public static func monthSummary(of entries: [LedgerEntry], year: Int, month: Int,
                                    calendar: Calendar = .current) -> MonthSummary {
        let inMonth = Self.entries(inMonth: month, ofYear: year, of: entries, calendar: calendar)
            .filter { !$0.excludeFromStats }

        let expense = inMonth.filter { $0.type == .expense }.reduce(Int64(0)) { $0 + $1.amountCents }
        let income = inMonth.filter { $0.type == .income }.reduce(Int64(0)) { $0 + $1.amountCents }

        var dayTotals: [Int: Int64] = [:]
        for entry in inMonth where entry.type == .expense {
            let day = calendar.component(.day, from: entry.transactionDate)
            dayTotals[day, default: 0] += entry.amountCents
        }
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        let daysInMonth = calendar.range(of: .day, in: .month, for: calendar.date(from: comps) ?? Date())?.count ?? 30
        let daily = (1...daysInMonth).map { DailyAmount(day: $0, expenseCents: dayTotals[$0] ?? 0) }

        // 关联退款：从净支出与其原支出的分类中抵扣（钱迹口径：退款挂原单）。
        // 未关联的退款只算收入，不动支出。
        let allByID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let linkedRefunds = inMonth.filter { $0.isRefund && $0.relatedID != nil && $0.relatedID != $0.id }
        let linkedRefundCents = linkedRefunds.reduce(Int64(0)) { $0 + $1.amountCents }

        var byCategory: [String: Int64] = [:]
        for entry in inMonth where entry.type == .expense {
            let name = entry.categoryName ?? "其他"
            byCategory[name, default: 0] += entry.amountCents
        }
        for refund in linkedRefunds {
            let target = allByID[refund.relatedID!]?.categoryName ?? refund.categoryName ?? "其他"
            byCategory[target, default: 0] -= refund.amountCents
            if byCategory[target]! < 0 { byCategory[target] = 0 }
        }
        let netExpense = expense - linkedRefundCents
        let categoryNetTotal = byCategory.values.reduce(Int64(0), +)

        let totals: [(name: String, amount: Int64)] = byCategory
            .filter { $0.value > 0 }
            .map { (name: $0.key, amount: $0.value) }
        let sorted = totals.sorted { lhs, rhs in
            if lhs.amount != rhs.amount { return lhs.amount > rhs.amount }
            return lhs.name < rhs.name
        }
        let top = sorted.map { total in
            CategoryTotal(name: total.name,
                          amountCents: total.amount,
                          share: categoryNetTotal > 0 ? Double(total.amount) / Double(categoryNetTotal) : 0)
        }

        return MonthSummary(
            year: year,
            month: month,
            totalExpenseCents: expense,
            totalIncomeCents: income,
            balanceCents: income - expense,
            dailyExpenses: daily,
            topExpenseCategories: top,
            largestExpenseCategory: top.first?.name,
            linkedRefundCents: linkedRefundCents,
            netExpenseCents: netExpense)
    }

    /// 环比变化百分比：`(current − previous) / previous × 100`，previous 为 0 时返回 nil（无意义）。
    public static func monthOverMonthPercent(current: Int64, previous: Int64) -> Double? {
        guard previous != 0 else { return nil }
        return (Double(current - previous) / Double(previous)) * 100
    }

    // MARK: 日均环比（2026-12 用户口径：总额 ÷ 有支出记录的天数，再跨月对比）

    /// 月份内「有支出记录」的自然日数：同一天多笔只算一天；
    /// 「不计入统计」的账目、收入、转账都不算（与月度支出总额同一口径）。
    public static func activeExpenseDayCount(of entries: [LedgerEntry], year: Int, month: Int,
                                             calendar: Calendar = .current) -> Int {
        activeExpenseDayCount(of: entries, year: year, month: month,
                              dailyCollectionOnly: false, calendar: calendar)
    }

    /// 日常开销桶（collectionID == nil）「有支出记录」的自然日数（首页日常卡日均环比用）。
    public static func activeDailyExpenseDayCount(of entries: [LedgerEntry], year: Int, month: Int,
                                                  calendar: Calendar = .current) -> Int {
        activeExpenseDayCount(of: entries, year: year, month: month,
                              dailyCollectionOnly: true, calendar: calendar)
    }

    private static func activeExpenseDayCount(of entries: [LedgerEntry], year: Int, month: Int,
                                              dailyCollectionOnly: Bool,
                                              calendar: Calendar) -> Int {
        guard let range = monthRange(year: year, month: month, calendar: calendar) else { return 0 }
        var days = Set<Date>()
        for entry in entries where entry.type == .expense && !entry.excludeFromStats
            && (!dailyCollectionOnly || entry.collectionID == nil)
            && entry.transactionDate >= range.start && entry.transactionDate < range.end {
            days.insert(calendar.startOfDay(for: entry.transactionDate))
        }
        return days.count
    }

    /// 日均环比百分比：本期总额 ÷ 本期有记录天数，与上期同口径对比。
    /// 任一期没有支出记录（天数 0）或上期日均非正时返回 nil（比较无意义，界面隐藏 chip）。
    /// 本月进行中时按「至今」的总额与天数参与对比（用户口径，不做天数折算）。
    public static func monthOverMonthDailyAveragePercent(currentTotal: Int64, currentActiveDays: Int,
                                                         previousTotal: Int64, previousActiveDays: Int) -> Double? {
        guard currentActiveDays > 0, previousActiveDays > 0 else { return nil }
        let currentDaily = Double(currentTotal) / Double(currentActiveDays)
        let previousDaily = Double(previousTotal) / Double(previousActiveDays)
        guard previousDaily > 0 else { return nil }
        return (currentDaily - previousDaily) / previousDaily * 100
    }

    /// 今日支出（用于首页）。
    public static func todayExpenseCents(of entries: [LedgerEntry], now: Date, calendar: Calendar = .current) -> Int64 {
        entries
            .filter { $0.type == .expense && !$0.excludeFromStats
                && calendar.isDate($0.transactionDate, inSameDayAs: now) }
            .reduce(Int64(0)) { $0 + $1.amountCents }
    }

    // MARK: - 自定义区间 / 年览 / 日历

    /// 自定义自然日区间 → 半开 [start, end)：「到」当天全天纳入，端点取次日零点。
    /// from/to 顺序可交换（选择器允许反向选择）。
    public static func dayRange(from: Date, to: Date, calendar: Calendar = .current) -> (start: Date, end: Date) {
        let (from, to) = from <= to ? (from, to) : (to, from)
        let start = calendar.startOfDay(for: from)
        let end = calendar.date(byAdding: .day, value: 1,
                                to: calendar.startOfDay(for: to)) ?? calendar.startOfDay(for: to)
        return (start, end)
    }

    /// 任意日期区间 [start, end) 的汇总与每日序列（跨月也可，含 0 消费日）。
    public static func rangeSummary(of entries: [LedgerEntry], from start: Date, to end: Date,
                                    calendar: Calendar = .current) -> (totalExpenseCents: Int64,
                                                                       totalIncomeCents: Int64,
                                                                       balanceCents: Int64,
                                                                       linkedRefundCents: Int64,
                                                                       netExpenseCents: Int64,
                                                                       daily: [DailyPoint],
                                                                       topExpenseCategories: [CategoryTotal]) {
        let inRange = entries.filter { !$0.excludeFromStats && $0.transactionDate >= start && $0.transactionDate < end }
        let expense = inRange.filter { $0.type == .expense }.reduce(Int64(0)) { $0 + $1.amountCents }
        let income = inRange.filter { $0.type == .income }.reduce(Int64(0)) { $0 + $1.amountCents }
        let allByID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let linkedRefunds = inRange.filter { $0.isRefund && $0.relatedID != nil && $0.relatedID != $0.id }
        let linkedRefundCents = linkedRefunds.reduce(Int64(0)) { $0 + $1.amountCents }

        var dayTotals: [Date: Int64] = [:]
        var cursor = calendar.startOfDay(for: start)
        while cursor < end {
            dayTotals[cursor] = 0
            cursor = calendar.date(byAdding: .day, value: 1, to: cursor) ?? end
        }
        for entry in inRange where entry.type == .expense {
            let day = calendar.startOfDay(for: entry.transactionDate)
            dayTotals[day, default: 0] += entry.amountCents
        }
        let daily = dayTotals.sorted { $0.key < $1.key }.map { DailyPoint(date: $0.key, expenseCents: $0.value) }

        var byCategory: [String: Int64] = [:]
        for entry in inRange where entry.type == .expense {
            byCategory[entry.categoryName ?? "其他", default: 0] += entry.amountCents
        }
        for refund in linkedRefunds {
            let target = allByID[refund.relatedID!]?.categoryName ?? refund.categoryName ?? "其他"
            byCategory[target, default: 0] -= refund.amountCents
            if byCategory[target]! < 0 { byCategory[target] = 0 }
        }
        let categoryNetTotal = byCategory.values.reduce(Int64(0), +)
        let top = byCategory
            .filter { $0.value > 0 }
            .map { (name: $0.key, amount: $0.value) }
            .sorted { lhs, rhs in
                if lhs.amount != rhs.amount { return lhs.amount > rhs.amount }
                return lhs.name < rhs.name
            }
            .map { CategoryTotal(name: $0.name, amountCents: $0.amount,
                                 share: categoryNetTotal > 0 ? Double($0.amount) / Double(categoryNetTotal) : 0) }

        return (expense, income, income - expense, linkedRefundCents,
                expense - linkedRefundCents, daily, top)
    }

    /// 某一年 12 个月的收支序列（年览柱状图）。
    public static func monthlySeries(of entries: [LedgerEntry], year: Int,
                                     calendar: Calendar = .current) -> [MonthlyAmount] {
        (1...12).map { month in
            let inMonth = Self.entries(inMonth: month, ofYear: year, of: entries, calendar: calendar)
                .filter { !$0.excludeFromStats }
            return MonthlyAmount(
                month: month,
                expenseCents: inMonth.filter { $0.type == .expense }.reduce(Int64(0)) { $0 + $1.amountCents },
                incomeCents: inMonth.filter { $0.type == .income }.reduce(Int64(0)) { $0 + $1.amountCents })
        }
    }

    /// 日历用：某月每天的 {支出, 收入, 笔数} 聚合，key = startOfDay。转账不计入收支格。
    public static func dayAggregates(inMonth month: Int, ofYear year: Int, of entries: [LedgerEntry],
                                     calendar: Calendar = .current) -> [Date: DayAggregate] {
        let inMonth = Self.entries(inMonth: month, ofYear: year, of: entries, calendar: calendar)
            .filter { !$0.excludeFromStats }
        var result: [Date: DayAggregate] = [:]
        for entry in inMonth where entry.type != .transfer {
            let day = calendar.startOfDay(for: entry.transactionDate)
            var agg = result[day] ?? DayAggregate()
            if entry.type == .expense {
                agg = DayAggregate(expenseCents: agg.expenseCents + entry.amountCents,
                                   incomeCents: agg.incomeCents, count: agg.count + 1)
            } else {
                agg = DayAggregate(expenseCents: agg.expenseCents,
                                   incomeCents: agg.incomeCents + entry.amountCents, count: agg.count + 1)
            }
            result[day] = agg
        }
        return result
    }

    // MARK: - 预算考核口径（Stage 43 大额支出不进预算）

    /// 预算考核口径的月度支出聚合：excludeFromBudget 标记的支出不进「已花」，
    /// 但仍进统计与排行（monthSummary 口径不变）——大额只是不参与预算考核。
    /// 支出/退款/分类逻辑与 monthSummary 同构，仅多一层 excludeFromBudget 过滤；
    /// 无大额标记时数值与 monthSummary 的对应字段完全一致（老用户数字不跳变）。
    public struct BudgetSpending: Sendable, Hashable {
        /// 预算口径支出毛额（未扣关联退款；毛支出模式下的「已花」）。
        public let grossExpenseCents: Int64
        /// 关联到预算内支出的退款合计（原支出被标记大额时，退款随之不进预算）。
        public let linkedRefundCents: Int64
        /// 毛额 − 关联退款（净支出模式下的「已花」）。
        public let netExpenseCents: Int64
        /// 预算口径的分类净支出（降序，share 基于净额合计；分类预算考核用）。
        public let byCategory: [CategoryTotal]
        /// 大额标记笔数（「不计入统计」的账目整体排除，不重复计入大额）。
        public let excludedCount: Int
        /// 大额标记金额合计（预算页提示行「另有 N 笔大额 ¥X 未计入预算」用）。
        public let excludedCents: Int64
    }

    /// - Parameters:
    ///   - entries: 全量账目投影（App 层 `Transaction.ledgerEntry`）。
    public static func budgetSpending(of entries: [LedgerEntry], year: Int, month: Int,
                                      calendar: Calendar = .current) -> BudgetSpending {
        guard let range = monthRange(year: year, month: month, calendar: calendar) else {
            return BudgetSpending(grossExpenseCents: 0, linkedRefundCents: 0, netExpenseCents: 0,
                                  byCategory: [], excludedCount: 0, excludedCents: 0)
        }
        let inMonth = entries.filter { $0.transactionDate >= range.start && $0.transactionDate < range.end }
        let allByID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        // 大额标记：excludeFromStats 是更宽的排除口径（整体排除 ⊃ 预算排除），
        // 已被它排除的账目不再重复计入「大额」提示。
        let excluded = inMonth.filter { $0.type == .expense && $0.excludeFromBudget && !$0.excludeFromStats }
        let excludedCents = excluded.reduce(Int64(0)) { $0 + $1.amountCents }
        let excludedIDs = Set(excluded.map(\.id))

        // 预算考核集 = 排除「不计入统计」（整体）+ 排除大额标记支出。
        // 原支出被排除时其关联退款同步跳过——支出不在考核集里，退款扣除会让「已花」虚低。
        let counted = inMonth.filter { !$0.excludeFromStats && !$0.excludeFromBudget }
        let gross = counted.filter { $0.type == .expense }.reduce(Int64(0)) { $0 + $1.amountCents }
        let linkedRefunds = counted.filter { $0.isRefund && $0.relatedID != nil && $0.relatedID != $0.id
            && !excludedIDs.contains($0.relatedID!) }
        let linkedRefundCents = linkedRefunds.reduce(Int64(0)) { $0 + $1.amountCents }

        var byCategory: [String: Int64] = [:]
        for entry in counted where entry.type == .expense {
            byCategory[entry.categoryName ?? "其他", default: 0] += entry.amountCents
        }
        for refund in linkedRefunds {
            let target = allByID[refund.relatedID!]?.categoryName ?? refund.categoryName ?? "其他"
            byCategory[target, default: 0] -= refund.amountCents
            if byCategory[target]! < 0 { byCategory[target] = 0 }
        }
        let categoryNetTotal = byCategory.values.reduce(Int64(0), +)
        let totals = byCategory
            .filter { $0.value > 0 }
            .map { (name: $0.key, amount: $0.value) }
            .sorted { lhs, rhs in
                if lhs.amount != rhs.amount { return lhs.amount > rhs.amount }
                return lhs.name < rhs.name
            }
            .map { CategoryTotal(name: $0.name, amountCents: $0.amount,
                                 share: categoryNetTotal > 0 ? Double($0.amount) / Double(categoryNetTotal) : 0) }

        return BudgetSpending(grossExpenseCents: gross,
                              linkedRefundCents: linkedRefundCents,
                              netExpenseCents: gross - linkedRefundCents,
                              byCategory: totals,
                              excludedCount: excluded.count,
                              excludedCents: excludedCents)
    }

    // MARK: - 预算行为层（剩余日均）

    /// 距月底剩余天数（含今天）。今天为月末最后一天 → 1。
    public static func daysLeftInMonth(now: Date, calendar: Calendar = .current) -> Int {
        let daysInMonth = calendar.range(of: .day, in: .month, for: now)?.count ?? 1
        let dayOfMonth = calendar.component(.day, from: now)
        return max(1, daysInMonth - dayOfMonth + 1)
    }

    /// 剩余预算 ÷ 剩余天数 = 之后每天还可花多少。
    /// 超支时返回负值（每天需回补的金额），调用方按超支态展示。
    public static func dailySpendAllowanceCents(budgetCents: Int64, spentCents: Int64,
                                                now: Date, calendar: Calendar = .current) -> Int64 {
        let remaining = budgetCents - spentCents
        return remaining / Int64(daysLeftInMonth(now: now, calendar: calendar))
    }

    // MARK: - 分类下钻

    /// 商户名缺省时的分组占位名（分类下钻的商户 Top 与点击后的明细页共用，避免魔法字符串漂移）。
    public static let unrecordedMerchantName = "未记商户"

    public struct MerchantTotal: Sendable, Hashable {
        public let name: String
        public let amountCents: Int64
    }

    public struct CategoryDetail: Sendable, Hashable {
        public let categoryName: String
        /// 原始支出合计（毛口径，不含退款抵扣）。
        public let totalCents: Int64
        /// 区间内归属本分类的关联退款合计（B3 修复 2026-12-10 交互审查：此前下钻页只有毛额，
        /// 与入口处（环形/「花在哪」排行）的净额对不上，且退款在页内无任何痕迹）。
        public let linkedRefundCents: Int64
        /// 净合计 = max(0, 毛合计 − 关联退款)，与月度/区间分类排行的净额口径一致（下钻必须能配平）。
        public let netTotalCents: Int64
        public let daily: [DailyPoint]
        public let topMerchants: [MerchantTotal]
        public let transactionCount: Int
    }

    /// 单个分类在区间内的下钻数据：合计 + 每日序列 + 商户 Top + 笔数。
    /// - Parameters:
    ///   - merchantAliases: 商户归一映射（原始名 → 归一显示名，MerchantNormalizer 产出）。
    ///     商户 Top 按归一显示名分桶（Stage 42）；映射缺失的名字维持原始名。
    ///     「未记商户」占位（merchant 为 nil）不参与归一，始终单独成桶。
    public static func categoryDetail(of entries: [LedgerEntry], categoryName: String,
                                      from start: Date, to end: Date,
                                      calendar: Calendar = .current,
                                      merchantLimit: Int = 5,
                                      merchantAliases: [String: String] = [:]) -> CategoryDetail {
        let inRange = entries.filter {
            !$0.excludeFromStats && !$0.isRefund
                && $0.type == .expense
                && ($0.categoryName ?? "其他") == categoryName
                && $0.transactionDate >= start && $0.transactionDate < end
        }
        let total = inRange.reduce(Int64(0)) { $0 + $1.amountCents }

        // 关联退款归属（与 monthSummary.byCategory 逐字同构）：退款按其自身发生日期入区间，
        // 目标分类取原支出的分类（原单可能在区间外/已删除 → 回退退款自身分类）；钳制不出现负合计。
        let allByID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let attributedRefunds = entries.filter { refund in
            guard refund.excludeFromStats == false, refund.isRefund,
                  let related = refund.relatedID, related != refund.id,
                  refund.transactionDate >= start, refund.transactionDate < end else { return false }
            let target = allByID[related]?.categoryName ?? refund.categoryName ?? "其他"
            return target == categoryName
        }
        let linkedRefundCents = attributedRefunds.reduce(Int64(0)) { $0 + $1.amountCents }
        let netTotal = max(0, total - linkedRefundCents)

        var dayTotals: [Date: Int64] = [:]
        var cursor = calendar.startOfDay(for: start)
        while cursor < end {
            dayTotals[cursor] = 0
            cursor = calendar.date(byAdding: .day, value: 1, to: cursor) ?? end
        }
        for entry in inRange {
            dayTotals[calendar.startOfDay(for: entry.transactionDate), default: 0] += entry.amountCents
        }
        let daily = dayTotals.sorted { $0.key < $1.key }.map { DailyPoint(date: $0.key, expenseCents: $0.value) }

        var byMerchant: [String: Int64] = [:]
        for entry in inRange {
            let raw = entry.merchantName ?? unrecordedMerchantName
            byMerchant[merchantAliases[raw] ?? raw, default: 0] += entry.amountCents
        }
        let merchants = byMerchant
            .map { MerchantTotal(name: $0.key, amountCents: $0.value) }
            .sorted { lhs, rhs in
                if lhs.amountCents != rhs.amountCents { return lhs.amountCents > rhs.amountCents }
                return lhs.name < rhs.name
            }
        return CategoryDetail(categoryName: categoryName, totalCents: total,
                              linkedRefundCents: linkedRefundCents, netTotalCents: netTotal,
                              daily: daily,
                              topMerchants: Array(merchants.prefix(merchantLimit)),
                              transactionCount: inRange.count)
    }
}

/// 账户余额（钱迹口径）：余额 = 初始余额 + 收入 − 支出 + 转入 − 转出。
/// 「不计入统计」的账目仍参与余额——钱确实动过，只是不进收支报表。
public enum AccountBalancer {

    public struct AccountBalance: Sendable, Hashable {
        public let name: String
        public let balanceCents: Int64
    }

    /// 由初始余额 + 账目流计算各账户余额。entries 中未挂账户的账目不参与（旧数据由 App 层回填后再传入）。
    public static func balances(initials: [String: Int64], entries: [LedgerEntry]) -> [String: Int64] {
        var result = initials
        func add(_ name: String?, _ cents: Int64) {
            guard let name else { return }
            result[name, default: 0] += cents
        }
        for entry in entries {
            switch entry.type {
            case .expense:
                add(entry.accountName, -entry.amountCents)
            case .income:
                add(entry.accountName, entry.amountCents)
            case .transfer:
                add(entry.accountName, -entry.amountCents)
                add(entry.toAccountName, entry.amountCents)
            }
        }
        return result
    }

    /// 便捷版：直接得到排序后的余额列表（仅返回出现在 initials 或账目中的账户）。
    public static func balances(initials: [String: Int64], entries: [LedgerEntry],
                                order: [String]) -> [AccountBalance] {
        let computed = balances(initials: initials, entries: entries)
        var seen = Set<String>()
        var result: [AccountBalance] = []
        for name in order where !seen.contains(name) {
            seen.insert(name)
            result.append(AccountBalance(name: name, balanceCents: computed[name] ?? 0))
        }
        for name in computed.keys.sorted() where !seen.contains(name) {
            result.append(AccountBalance(name: name, balanceCents: computed[name] ?? 0))
        }
        return result
    }

    /// 某账户在区间内的真实收支汇总（资产页/统计账户维度用）。转账不是消费，不计入；
    /// 余额口径的转账影响见 `balances`。
    public static func accountFlows(name: String, entries: [LedgerEntry],
                                    from start: Date? = nil, to end: Date? = nil) -> (expense: Int64, income: Int64) {
        var expense: Int64 = 0
        var income: Int64 = 0
        for entry in entries {
            guard entry.type != .transfer, entry.accountName == name else { continue }
            if let start, entry.transactionDate < start { continue }
            if let end, entry.transactionDate >= end { continue }
            switch entry.type {
            case .expense: expense += entry.amountCents
            case .income: income += entry.amountCents
            case .transfer: break
            }
        }
        return (expense, income)
    }
}
