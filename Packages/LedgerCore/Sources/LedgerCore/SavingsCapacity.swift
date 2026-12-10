import Foundation

// MARK: - 储蓄能力参考（收支 ↔ 储蓄联动，Arena 方案第十节）。
//
// 只做「辅助判断」：收入 − 支出 ≠ 可自由储蓄的现金（分类可能不全、漏记、转账不是收入、
// 大额不定期支出、历史月不完整）。因此：
// - 结论用中性枚举 + 中性文案，不说「存不起」；
// - 月均 = 整数分除法；占比 = 万分比 Int；全程无浮点；
// - 数据不足（完整月 < minimumMonths）时明确返回 insufficientData，UI 不展示数字。

/// 一个完整自然月的收支（App 层由 LedgerAggregator.monthSummary 映射；转账与不计入已排除）。
public struct SavingsCapacityMonth: Equatable, Sendable {
    public let incomeCents: Int64
    public let expenseCents: Int64

    public init(incomeCents: Int64, expenseCents: Int64) {
        self.incomeCents = max(0, incomeCents)
        self.expenseCents = max(0, expenseCents)
    }

    public var balanceCents: Int64 { incomeCents - expenseCents }
    /// 有任何记录才算「有数据的月份」。
    public var hasData: Bool { incomeCents > 0 || expenseCents > 0 }
}

public enum SavingsCapacityVerdict: Equatable, Sendable {
    /// 有数据的完整月不足。
    case insufficientData
    /// 有支出记录但没有任何收入记录（可能没记收入）。
    case noIncome
    /// 月均结余 ≤ 0。
    case negativeBalance
    /// 每月计划 ≤ 月均结余；shareBp = 计划 ÷ 结余（万分比）。
    case withinBalance(shareBp: Int)
    /// 每月计划 > 月均结余；shareBp 同上（> 10000）。
    case aboveBalance(shareBp: Int)
}

public struct SavingsCapacityReference: Equatable, Sendable {
    /// 参与统计的有数据完整月数。
    public let monthsUsed: Int
    /// 被剔除的「无任何记账记录」月数（幸存者偏差披露：无法区分没花钱与没记账）。
    public let monthsSkipped: Int
    public let averageIncomeCents: Int64
    public let averageExpenseCents: Int64
    public let averageBalanceCents: Int64
    /// 结余波动大：各月结余极差 > 月均结余（且月均结余 > 0）。
    public let isVolatile: Bool
    public let verdict: SavingsCapacityVerdict
}

public enum SavingsCapacity {

    /// - months: 最近若干个「已完结」自然月（不含当月），顺序无关；无数据的月份自动剔除
    ///   并计入 monthsSkipped（UI 文案需披露，避免「只统计记账了的日子」造成的偏差）。
    /// - monthlyCents: 计划每月存入。
    public static func evaluate(months: [SavingsCapacityMonth], monthlyCents: Int64,
                                minimumMonths: Int = 2) -> SavingsCapacityReference {
        let withData = months.filter(\.hasData)
        let count = withData.count
        let skipped = months.count - count
        guard count >= max(1, minimumMonths) else {
            return SavingsCapacityReference(monthsUsed: count, monthsSkipped: skipped,
                                            averageIncomeCents: 0, averageExpenseCents: 0,
                                            averageBalanceCents: 0, isVolatile: false, verdict: .insufficientData)
        }
        let income = withData.reduce(Int64(0)) { $0 + $1.incomeCents } / Int64(count)
        let expense = withData.reduce(Int64(0)) { $0 + $1.expenseCents } / Int64(count)
        let balance = income - expense
        let balances = withData.map(\.balanceCents)
        let spread = (balances.max() ?? 0) - (balances.min() ?? 0)
        let volatile = balance > 0 && spread > balance

        let verdict: SavingsCapacityVerdict
        if income == 0 {
            verdict = .noIncome
        } else if balance <= 0 {
            verdict = .negativeBalance
        } else {
            let monthly = max(0, monthlyCents)
            let (scaled, overflow) = monthly.multipliedReportingOverflow(by: 10_000)
            let shareBp = overflow ? Int.max : Int(scaled / balance)
            verdict = monthly > balance ? .aboveBalance(shareBp: shareBp) : .withinBalance(shareBp: shareBp)
        }
        return SavingsCapacityReference(monthsUsed: count, monthsSkipped: skipped,
                                        averageIncomeCents: income,
                                        averageExpenseCents: expense, averageBalanceCents: balance,
                                        isVolatile: volatile, verdict: verdict)
    }

    /// 中性文案（简体中文）。insufficientData → nil（UI 不展示）。
    public static func summaryText(_ reference: SavingsCapacityReference, monthlyCents: Int64) -> String? {
        let n = reference.monthsUsed
        let skipNote = reference.monthsSkipped > 0
            ? "（另 \(reference.monthsSkipped) 个月没有记账记录，未计入）"
            : ""
        switch reference.verdict {
        case .insufficientData:
            return nil
        case .noIncome:
            return "最近 \(n) 个有记录的完整记账月\(skipNote)只有支出记录（月均 \(MoneyFormatter.digits(cents: reference.averageExpenseCents)) 元），没有收入记录，暂时无法估算结余。"
        case .negativeBalance:
            return "最近 \(n) 个有记录的完整记账月\(skipNote)月均收入 \(MoneyFormatter.digits(cents: reference.averageIncomeCents)) 元、支出 \(MoneyFormatter.digits(cents: reference.averageExpenseCents)) 元，记账口径下没有结余；记账可能不完整，仅供参考。"
        case .withinBalance(let shareBp), .aboveBalance(let shareBp):
            var text = "最近 \(n) 个有记录的完整记账月\(skipNote)月均结余约 \(MoneyFormatter.digits(cents: reference.averageBalanceCents)) 元（收入 \(MoneyFormatter.digits(cents: reference.averageIncomeCents)) · 支出 \(MoneyFormatter.digits(cents: reference.averageExpenseCents))）"
            if monthlyCents > 0 {
                text += "；每月存 \(MoneyFormatter.digits(cents: monthlyCents)) 元约占结余 \(percentText(bp: shareBp))"
            }
            text += "。"
            if case .aboveBalance = reference.verdict {
                text += "计划金额高于记账结余，请结合实际资金安排。"
            }
            if reference.isVolatile {
                text += "各月结余波动较大，建议先留出应急资金。"
            }
            text += "记账可能不完整，仅供参考。"
            return text
        }
    }

    /// 万分比 → 「85%」「120%」「>999%」。
    static func percentText(bp: Int) -> String {
        guard bp != Int.max else { return ">999%" }
        let whole = bp / 100
        if whole > 999 { return ">999%" }
        return "\(whole)%"
    }
}
