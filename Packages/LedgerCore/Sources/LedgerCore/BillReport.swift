import Foundation

/// 账单报告小票的数据模型（T4，竞品图「账单小票」）。
/// 两套口径并用，票面行与之一一对应：
/// - **事实口径**：totalCount / recordedDays / 转账行——周期内所有流水（含转账与「不计入统计」）；
/// - **统计口径**：复用 `LedgerAggregator.rangeSummary`（退款关联抵扣、排除不计入）。
///   关联退款在聚合器里**既计入总收入、又从分类/净支出中抵扣**，因此结余必须按口径成对取：
///   - 原始口径：支出 = grossExpenseCents，收入 = totalIncomeCents（含退款），结余 = rawBalanceCents；
///   - 净支出口径（netExpenseMode，App 默认）：退款从收支**两侧同时扣除**
///     （收入 = totalIncomeCents − linkedRefundCents，支出 = netExpenseCents），
///     结余 = netModeBalanceCents——否则退款会被双重抵扣（钱迹口径：退款挂原单）。
public struct BillReport: Sendable, Equatable {
    /// 周期（半开区间 [start, end)，与 rangeSummary 端点语义一致）。
    public let periodStart: Date
    public let periodEnd: Date
    /// 事实口径：周期内全部流水笔数（含转账、含不计入统计）。
    public let totalCount: Int
    /// 事实口径：有任意流水的不同自然日数。
    public let recordedDays: Int
    /// 统计口径原始总支出（未扣退款）。
    public let grossExpenseCents: Int64
    /// 统计口径净支出（关联退款抵扣后）。
    public let netExpenseCents: Int64
    /// 统计口径总收入（含关联退款金额——净模式展示时需减去 linkedRefundCents）。
    public let totalIncomeCents: Int64
    /// 本周期关联退款抵扣总额（票面披露用，0 表示无）。
    public let linkedRefundCents: Int64
    /// 事实口径：转账笔数与金额（单边记录各计一次，不进收支）。
    public let transferCount: Int
    public let transferCents: Int64
    /// 支出分类 Top（≤5，沿用聚合器金额、排序与 share 分母——分类恒为退款抵扣后的净额）。
    public let topExpenseCategories: [CategoryTotal]

    /// 全周期零流水 → 空报告（票面显示空态而不是全 0）。
    public var isEmpty: Bool { totalCount == 0 }

    /// 原始口径净结余 = 总收入（含退款）− 原始总支出。
    public var rawBalanceCents: Int64 { totalIncomeCents - grossExpenseCents }

    /// 净支出口径总收入 = 总收入 − 关联退款（关联退款子集，不会下溢）。
    public var netModeIncomeCents: Int64 { totalIncomeCents - linkedRefundCents }

    /// 净支出口径净结余 = 净模式收入 − 净支出（与 rawBalanceCents 恒等，见上）。
    public var netModeBalanceCents: Int64 { netModeIncomeCents - netExpenseCents }

    public init(periodStart: Date, periodEnd: Date,
                totalCount: Int, recordedDays: Int,
                grossExpenseCents: Int64, netExpenseCents: Int64, totalIncomeCents: Int64,
                linkedRefundCents: Int64,
                transferCount: Int, transferCents: Int64,
                topExpenseCategories: [CategoryTotal]) {
        self.periodStart = periodStart
        self.periodEnd = periodEnd
        self.totalCount = totalCount
        self.recordedDays = recordedDays
        self.grossExpenseCents = grossExpenseCents
        self.netExpenseCents = netExpenseCents
        self.totalIncomeCents = totalIncomeCents
        self.linkedRefundCents = linkedRefundCents
        self.transferCount = transferCount
        self.transferCents = transferCents
        self.topExpenseCategories = topExpenseCategories
    }
}

public enum BillReportBuilder {

    /// 构建任意半开区间 [start, end) 的账单报告。start >= end 返回 nil（无效周期）。
    /// 注意：金额行是统计口径（排除不计入统计、退款抵扣）；
    /// 笔数/天数/转账行是事实口径（所有流水都算）。
    public static func build(entries: [LedgerEntry], from start: Date, to end: Date,
                             calendar: Calendar = .current) -> BillReport? {
        guard start < end else { return nil }
        let inRange = entries.filter { $0.transactionDate >= start && $0.transactionDate < end }

        // 事实口径
        let totalCount = inRange.count
        var days = Set<DateComponents>()
        for entry in inRange {
            days.insert(calendar.dateComponents([.year, .month, .day], from: entry.transactionDate))
        }
        let transfers = inRange.filter { $0.type == .transfer }
        let transferCents = transfers.reduce(Int64(0)) { $0 + $1.amountCents }

        // 统计口径：直接复用聚合器（区间端点语义与上面过滤一致）
        let summary = LedgerAggregator.rangeSummary(of: entries, from: start, to: end, calendar: calendar)
        let top = Array(summary.topExpenseCategories.prefix(5))

        return BillReport(
            periodStart: start,
            periodEnd: end,
            totalCount: totalCount,
            recordedDays: days.count,
            grossExpenseCents: summary.totalExpenseCents,
            netExpenseCents: summary.netExpenseCents,
            totalIncomeCents: summary.totalIncomeCents,
            linkedRefundCents: summary.linkedRefundCents,
            transferCount: transfers.count,
            transferCents: transferCents,
            topExpenseCategories: top)
    }

    /// 自然年区间 [1月1日, 次年1月1日)。
    public static func yearRange(year: Int, calendar: Calendar = .current) -> (start: Date, end: Date)? {
        var comps = DateComponents()
        comps.year = year
        comps.month = 1
        comps.day = 1
        guard let start = calendar.date(from: comps),
              let end = calendar.date(byAdding: .year, value: 1, to: start)
        else { return nil }
        return (start, end)
    }

    /// 自然月区间（复用聚合器的 monthRange，端点语义一致）。
    public static func monthRange(year: Int, month: Int, calendar: Calendar = .current) -> (start: Date, end: Date)? {
        LedgerAggregator.monthRange(year: year, month: month, calendar: calendar)
    }
}
