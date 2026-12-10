import Foundation

/// 安全可花（docs/05 §5，Stage 44）：按发薪周期回答「到发薪日还能花多少」。
///
/// 主公式（页内必须逐项透明展开）：
/// `本周期可花 = 周期内主线收入 − 周期已支出（含大额，钱确实花了） − 周期内未来固定支出预留`
///
/// 口径要点：
/// - 周期 = 最近一次发薪日（含当天）→ 下一次发薪日前一天；发薪日每月固定 N 号，小月钳制到月末。
/// - 大额（excludeFromBudget）照扣不误——它只是不进预算考核，不等于钱没花；单独列出让用户看到挤占。
/// - 非周期收入旁路：分类=工资/薪金类默认计入主线；奖金/报销等默认旁路（不计入）；
///   手动标记（LedgerEntry.safeToSpendMark）永远优先于默认推断。
/// - 关联退款从「已花」中抵扣（原支出归大额的抵大额、其余抵日常，同 Stage 43 联动口径）；
///   未关联的退款按普通收入参与旁路推断。
/// - 转账、「不计入统计」整体排除；未来日期的收支不预扣（收入未到账、支出未发生）。
/// - 纯 Foundation，金额一律 Int64 分；负数如实返回，绝不隐藏透支。
public enum SafeToSpend {

    // MARK: - 发薪周期

    /// 发薪周期：start 含当天 0 点，end = 下一次发薪日 0 点（半开区间 [start, end)）。
    public struct Cycle: Hashable, Sendable {
        public let start: Date
        public let end: Date
        /// 周期总天数。
        public let daysInCycle: Int
        /// 距下次发薪还剩几天（含今天）。
        public let daysLeft: Int
    }

    /// 发薪日落在某日期所在月份的钳制日期（31 号 → 小月月末；2 月平年 28/闰年 29）。
    /// 月份锚点始终从「该月 1 号」推算，避免对钳制后的日期加月份产生漂移（1/31 + 1月 ≠ 3/31）。
    public static func paydayDate(inMonthOf reference: Date, payDay: Int,
                                  calendar: Calendar = .current) -> Date {
        let first = calendar.date(from: calendar.dateComponents([.year, .month], from: reference)) ?? reference
        let dim = RecurringEngine.daysInMonth(year: calendar.component(.year, from: first),
                                              month: calendar.component(.month, from: first),
                                              calendar: calendar)
        var comps = calendar.dateComponents([.year, .month], from: first)
        comps.day = min(max(payDay, 1), dim)
        comps.hour = 0
        comps.minute = 0
        comps.second = 0
        return calendar.date(from: comps) ?? calendar.startOfDay(for: reference)
    }

    /// 今天所在的安全可花周期。payDay 不在 1…31 时返回 nil（App 层以此判断「未设置」隐藏功能）。
    public static func cycle(payDay: Int, now: Date, calendar: Calendar = .current) -> Cycle? {
        guard (1...31).contains(payDay) else { return nil }
        let today = calendar.startOfDay(for: now)
        let first = calendar.date(from: calendar.dateComponents([.year, .month], from: today)) ?? today
        let thisPayday = paydayDate(inMonthOf: first, payDay: payDay, calendar: calendar)
        let start: Date
        let end: Date
        if today >= thisPayday {
            start = thisPayday
            let nextFirst = calendar.date(byAdding: .month, value: 1, to: first) ?? first
            end = paydayDate(inMonthOf: nextFirst, payDay: payDay, calendar: calendar)
        } else {
            let prevFirst = calendar.date(byAdding: .month, value: -1, to: first) ?? first
            start = paydayDate(inMonthOf: prevFirst, payDay: payDay, calendar: calendar)
            end = thisPayday
        }
        let daysInCycle = calendar.dateComponents([.day], from: start, to: end).day ?? 1
        let daysLeft = calendar.dateComponents([.day], from: today, to: end).day ?? 1
        return Cycle(start: start, end: end, daysInCycle: max(1, daysInCycle), daysLeft: max(1, daysLeft))
    }

    /// 工资/薪金类分类判定（非周期收入旁路的默认推断依据）：含「工资」或「薪」
    /// （覆盖 工资/薪资/薪酬/薪金/年薪/月薪 等命名）。仅对收入类型调用。
    public static func isPayrollCategory(_ name: String?) -> Bool {
        guard let name else { return false }
        return name.contains("工资") || name.contains("薪")
    }

    // MARK: - 输入投影

    /// 定期账单模板的只读投影（App 层 RecurringBill 映射；只传 active 状态的模板）。
    public struct BillTemplate: Sendable {
        public let id: UUID
        public let name: String?
        public let amountCents: Int64
        public let rule: RecurringRule
        public let startDate: Date
        public let endDate: Date?
        public let effectiveFrom: Date

        public init(id: UUID, name: String?, amountCents: Int64, rule: RecurringRule,
                    startDate: Date, endDate: Date?, effectiveFrom: Date) {
            self.id = id
            self.name = name
            self.amountCents = amountCents
            self.rule = rule
            self.startDate = startDate
            self.endDate = endDate
            self.effectiveFrom = effectiveFrom
        }
    }

    /// 已落账/已跳过的定期账单发生日（billID + 自然日 key），预留时不重复计算。
    public struct RecordedOccurrence: Hashable, Sendable {
        public let billID: UUID
        public let dayKey: String

        public init(billID: UUID, dayKey: String) {
            self.billID = billID
            self.dayKey = dayKey
        }
    }

    /// 未来固定预留的明细项（展开页逐条列出：房租 ¥2,600 · 1月1日）。
    public struct ReservedItem: Hashable, Sendable {
        public let billID: UUID
        public let name: String?
        public let date: Date
        public let amountCents: Int64
    }

    /// 周期内收入明细项（展开页「进账明细」逐笔 + 开关状态投影）。
    public struct IncomeItem: Hashable, Sendable {
        public let id: UUID
        public let categoryName: String?
        public let date: Date
        public let amountCents: Int64
        /// 本口径下是否已计入主线收入。
        public let included: Bool
        /// 计入判定来自默认推断（无手动标记）时为 true；手动标记永远优先。
        public let inferred: Bool
    }

    // MARK: - 汇总

    /// 安全可花汇总。所有金额可为负（透支如实呈现，调用方红色直说、不粉饰）。
    public struct Summary: Hashable, Sendable {
        public let cycleStart: Date
        public let cycleEnd: Date
        public let daysInCycle: Int
        public let daysLeft: Int
        /// 主线收入合计（含手动「计入」的非工资收入）。
        public let incomeCents: Int64
        /// 旁路收入合计（未计入可花的额外进账）。
        public let bypassIncomeCents: Int64
        /// 周期已花净额（含大额；已扣除关联退款）。
        public let spentCents: Int64
        /// 已扣除的关联退款合计（展开页「已扣退款 ¥X」）。
        public let linkedRefundCents: Int64
        /// 周期内已计支出笔数（展开页「N 笔」）。
        public let expenseCount: Int
        /// 其中大额净额（原支出被大额标记，退款联动抵扣）。
        public let bigTicketCents: Int64
        /// 日常已花 = spentCents − bigTicketCents。
        public let dailySpentCents: Int64
        /// 未来固定支出预留合计（本周期内未落账的定期账单发生日）。
        public let reservedCents: Int64
        public let reservedItems: [ReservedItem]
        /// 周期内全部参与推断的收入明细（日期降序），展开页逐笔开关用。
        public let incomes: [IncomeItem]
        /// 本周期可花 = incomeCents − spentCents − reservedCents。
        public let safeToSpendCents: Int64
    }

    /// 汇总入口。
    /// - Parameters:
    ///   - entries: 全量账目投影（App 层 `Transaction.ledgerEntry`，安全可花标记经 safeToSpendMark 传入）。
    ///   - bills: 进行中的定期账单模板（App 层只传 active）。
    ///   - recordedKeys: 已落账（recurringBillUUID + recurringOccurrenceKey）与已跳过（skippedKeys）的
    ///     发生日集合——已落账的不重复预留。
    ///   - payDay: 发薪日 1…31；越界/未设置返回 nil。
    ///   - now: 「今天」。未来日期的收支不预扣；预留不受此限（预留本来就是未来）。
    public static func summary(entries: [LedgerEntry],
                               bills: [BillTemplate],
                               recordedKeys: Set<RecordedOccurrence>,
                               payDay: Int,
                               now: Date,
                               calendar: Calendar = .current) -> Summary? {
        guard let cycle = cycle(payDay: payDay, now: now, calendar: calendar) else { return nil }
        let inCycle = entries.filter { $0.transactionDate >= cycle.start && $0.transactionDate < cycle.end }
            .filter { !$0.excludeFromStats }
        let settled = { (date: Date) in date <= now }   // 未来日期不预扣

        // —— 支出侧：大额与日常分桶，关联退款按原支出归属抵扣（原支出不在周期内/找不到时抵日常）。
        let expenses = inCycle.filter { $0.type == .expense && settled($0.transactionDate) }
        let bigIDs = Set(expenses.filter { $0.excludeFromBudget }.map(\.id))
        let bigGross = expenses.filter { $0.excludeFromBudget }
            .reduce(Int64(0)) { $0 + $1.amountCents }
        let dailyGross = expenses.filter { !$0.excludeFromBudget }
            .reduce(Int64(0)) { $0 + $1.amountCents }
        let linkedRefunds = inCycle.filter {
            $0.type == .income && $0.isRefund
                && $0.relatedID != nil && $0.relatedID != $0.id
                && settled($0.transactionDate)
        }
        let linkedTotal = linkedRefunds.reduce(Int64(0)) { $0 + $1.amountCents }
        let bigRefund = linkedRefunds
            .filter { bigIDs.contains($0.relatedID!) }
            .reduce(Int64(0)) { $0 + $1.amountCents }
        let bigTicketCents = bigGross - bigRefund
        let spentCents = (bigGross - bigRefund) + (dailyGross - (linkedTotal - bigRefund))

        // —— 收入侧：关联退款（isRefund 且有原单）已走净额抵扣，不再进收入；
        // 其余收入（含未关联退款）逐笔参与主线/旁路推断。
        let incomeEntries = inCycle.filter {
            $0.type == .income && !$0.isRefundOrLinkedRefund && settled($0.transactionDate)
        }
        let incomes = incomeEntries.map { entry -> IncomeItem in
            switch entry.safeToSpendMark {
            case true:
                return IncomeItem(id: entry.id, categoryName: entry.categoryName,
                                  date: entry.transactionDate, amountCents: entry.amountCents,
                                  included: true, inferred: false)
            case false:
                return IncomeItem(id: entry.id, categoryName: entry.categoryName,
                                  date: entry.transactionDate, amountCents: entry.amountCents,
                                  included: false, inferred: false)
            case nil:
                let included = isPayrollCategory(entry.categoryName)
                return IncomeItem(id: entry.id, categoryName: entry.categoryName,
                                  date: entry.transactionDate, amountCents: entry.amountCents,
                                  included: included, inferred: true)
            }
        }.sorted { lhs, rhs in
            if lhs.date != rhs.date { return lhs.date > rhs.date }
            if lhs.categoryName ?? "" != rhs.categoryName ?? "" {
                return (lhs.categoryName ?? "") < (rhs.categoryName ?? "")
            }
            if lhs.amountCents != rhs.amountCents { return lhs.amountCents > rhs.amountCents }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        let incomeCents = incomes.filter { $0.included }.reduce(Int64(0)) { $0 + $1.amountCents }
        let bypassIncomeCents = incomes.filter { !$0.included }.reduce(Int64(0)) { $0 + $1.amountCents }

        // —— 预留侧：本周期内、尚未落账（也不在 skippedKeys）的定期账单发生日。
        // 发生窗下限 = max(周期起点，账单生效/开始日)；上限 = 周期最后一天（含）。
        var reservedItems: [ReservedItem] = []
        let windowEnd = calendar.date(byAdding: .day, value: -1, to: cycle.end) ?? cycle.end
        for bill in bills {
            let billStart = max(bill.startDate, bill.effectiveFrom)
            let windowStart = calendar.startOfDay(for: max(cycle.start, billStart))
            guard windowStart <= windowEnd else { continue }
            for occurrence in RecurringEngine.occurrences(rule: bill.rule,
                                                          from: windowStart, to: windowEnd,
                                                          calendar: calendar) {
                if let end = bill.endDate, occurrence > calendar.startOfDay(for: end) { continue }
                let key = RecordedOccurrence(billID: bill.id,
                                             dayKey: RecurringEngine.dayKey(occurrence, calendar: calendar))
                if recordedKeys.contains(key) { continue }
                reservedItems.append(ReservedItem(billID: bill.id, name: bill.name,
                                                  date: occurrence, amountCents: bill.amountCents))
            }
        }
        reservedItems.sort { lhs, rhs in
            if lhs.date != rhs.date { return lhs.date < rhs.date }
            if lhs.amountCents != rhs.amountCents { return lhs.amountCents > rhs.amountCents }
            return (lhs.name ?? "") < (rhs.name ?? "")
        }
        let reservedCents = reservedItems.reduce(Int64(0)) { $0 + $1.amountCents }

        return Summary(cycleStart: cycle.start, cycleEnd: cycle.end,
                       daysInCycle: cycle.daysInCycle, daysLeft: cycle.daysLeft,
                       incomeCents: incomeCents,
                       bypassIncomeCents: bypassIncomeCents,
                       spentCents: spentCents,
                       linkedRefundCents: linkedTotal,
                       expenseCount: expenses.count,
                       bigTicketCents: bigTicketCents,
                       dailySpentCents: spentCents - bigTicketCents,
                       reservedCents: reservedCents,
                       reservedItems: reservedItems,
                       incomes: incomes,
                       safeToSpendCents: incomeCents - spentCents - reservedCents)
    }
}

private extension LedgerEntry {
    /// 关联退款（有原单的退款）走「已花」净额抵扣，不再进收入侧。
    var isRefundOrLinkedRefund: Bool {
        isRefund && relatedID != nil && relatedID != id
    }
}
