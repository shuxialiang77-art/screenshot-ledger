import Foundation

// MARK: - 计划执行进度与目标反推（储蓄计划细化，Arena 方案第四/九节）。
//
// 核心概念区分（金融口径，Arena 原则一/二）：
// - 「计划金额」= 用户设定的每月储蓄目标（基准，进度分母）；
// - 「实际存入」= 用户手动记录的真实存款（进度分子）；
// - 实际存入 ≠ 银行账户资产：App 不知道这笔钱进了哪种产品、何时起息、是否提前支取，
//   进度只反映「投入纪律」，不代表真实余额或利息。
// 统计单位 = 日历月（对齐计划首月锚点）；完成率用万分比 Int，全程无浮点。

/// 单笔实际存入的纯值投影（App 层 SwiftData 记录转此结构参与计算）。
public struct SavingsContributionEntry: Equatable, Sendable {
    public let date: Date
    public let amountCents: Int64

    public init(date: Date, amountCents: Int64) {
        self.date = date
        self.amountCents = amountCents
    }
}

/// 计划执行进度的快照结果。
public struct SavingsProgress: Equatable, Sendable {
    /// 自计划开始已开始的月数（含 asOf 所在月，进行中的当月也计 1），钳在 0...totalMonths。
    public let monthsElapsed: Int
    /// 当月（asOf 所在月）计划金额；asOf 不在计划区间内时为 0。
    public let plannedThisMonthCents: Int64
    /// 当月实际存入（只统计计划区间内的记录）。
    public let actualThisMonthCents: Int64
    /// 累计计划 = monthsElapsed × 每月计划金额。
    public let plannedToDateCents: Int64
    /// 累计实际存入（只统计计划区间内的记录）。
    public let actualToDateCents: Int64
    /// 计划区间外（开始前/结束后）记录合计——信息字段，不计入进度。
    public let outOfRangeCents: Int64
    /// 最近 window 个已完结月份中达标（当月实际 ≥ 当月计划）的月数；当月进行中不计入。
    public let recentCompletedMonths: Int
    /// 参与统计的最近窗口大小（月）。
    public let recentWindowMonths: Int

    /// 完成率（万分比：10000 = 100%）。计划基准为 0 时为 nil；可超过 10000（超额）。
    public var completionBp: Int? {
        guard plannedToDateCents > 0 else { return nil }
        let (value, overflow) = actualToDateCents.multipliedReportingOverflow(by: 10_000)
        guard !overflow else { return nil }
        return Int(value / plannedToDateCents)
    }

    /// 当月差额 = 计划 − 实际（正数 = 还差多少；负数 = 超额多少；0 = 刚好或无当月基准）。
    public var monthDeltaCents: Int64 { plannedThisMonthCents - actualThisMonthCents }

    /// 累计差额 = 累计计划 − 累计实际（正数 = 落后；负数 = 领先）。
    public var toDateDeltaCents: Int64 { plannedToDateCents - actualToDateCents }
}

/// 月额变更冻结基数（Arena 复审 R1 P1-1）：修改每月计划金额时冻结「截至当月的累计计划」，
/// 之后累计计划 = 冻结值 + 此后月数 × 新月额——避免调低月额后历史变成"超额"、调高后
/// 历史变成"欠账"（行为金融：扭曲用户自我评价）。多次修改可递归叠加（上层负责合并）。
public struct SavingsPlanBaseline: Equatable, Sendable {
    /// 冻结时的累计计划（分，含冻结当月的月额）。
    public let plannedCents: Int64
    /// 冻结时的已开始月数（冻结当月计 1）。
    public let monthIndex: Int

    public init(plannedCents: Int64, monthIndex: Int) {
        self.plannedCents = max(0, plannedCents)
        self.monthIndex = max(0, monthIndex)
    }
}

public enum SavingsProgressCalculator {

    /// 计算执行进度。月份判断全部走日历月索引（无 30 天近似月），锚点取 anchor 所在月。
    /// 记录金额按正数计入（调用方负责校验输入 > 0；这里对负数按 0 忽略，防御脏数据）。
    /// baseline：月额修改的冻结基数（nil = 从未修改过）。
    public static func calculate(anchor: Date,
                                 totalMonths: Int,
                                 monthlyCents: Int64,
                                 contributions: [SavingsContributionEntry],
                                 asOf: Date,
                                 calendar: Calendar = .current,
                                 recentWindowMonths window: Int = 3,
                                 baseline: SavingsPlanBaseline? = nil) -> SavingsProgress {
        let total = min(max(1, totalMonths), 600)
        let monthly = max(0, monthlyCents)

        func monthIndex(of date: Date) -> Int {
            let year = calendar.component(.year, from: date)
            let month = calendar.component(.month, from: date)
            let anchorYear = calendar.component(.year, from: anchor)
            let anchorMonth = calendar.component(.month, from: anchor)
            return (year * 12 + month) - (anchorYear * 12 + anchorMonth)
        }

        let asOfIndex = monthIndex(of: asOf)
        // 已开始的月数：开始前为 0；区间内为 index+1（当月进行中也算已开始）；结束后钳到总月数。
        let monthsElapsed: Int
        if asOfIndex < 0 {
            monthsElapsed = 0
        } else {
            monthsElapsed = min(asOfIndex + 1, total)
        }
        let inPlanThisMonth = asOfIndex >= 0 && asOfIndex < total
        // 冻结基数有效范围：冻结月数不得超过总月数（缩短规划期时钳制）。
        let baselineValue = baseline.flatMap { base -> SavingsPlanBaseline? in
            guard base.monthIndex >= 0, base.plannedCents >= 0 else { return nil }
            return SavingsPlanBaseline(plannedCents: base.plannedCents,
                                       monthIndex: min(base.monthIndex, total))
        }
        // 累计计划 = 冻结基数 + 冻结之后的月数 × 当前月额（未修改过 = monthsElapsed × 月额）。
        let plannedToDate: Int64
        if let base = baselineValue {
            let monthsAfterBaseline = max(0, monthsElapsed - base.monthIndex)
            let (summed, overflow) = base.plannedCents
                .addingReportingOverflow(monthly * Int64(monthsAfterBaseline))
            plannedToDate = overflow ? Int64.max : summed
        } else {
            plannedToDate = monthly * Int64(monthsElapsed)
        }

        // 逐月桶：区间内记录按月归集，区间外单独累计。
        var inRangeByIndex: [Int: Int64] = [:]
        var outOfRange: Int64 = 0
        for entry in contributions where entry.amountCents > 0 {
            let index = monthIndex(of: entry.date)
            if index >= 0 && index < total {
                let (summed, overflow) = (inRangeByIndex[index] ?? 0)
                    .addingReportingOverflow(entry.amountCents)
                inRangeByIndex[index] = overflow ? Int64.max : summed
            } else {
                let (summed, overflow) = outOfRange.addingReportingOverflow(entry.amountCents)
                outOfRange = overflow ? Int64.max : summed
            }
        }
        var actualToDate: Int64 = 0
        for (_, cents) in inRangeByIndex {
            let (summed, overflow) = actualToDate.addingReportingOverflow(cents)
            actualToDate = overflow ? Int64.max : summed
        }

        // 最近 N 个「已完结」月份的达标数：当月进行中不计，只看过往完整月。
        var recentCompleted = 0
        if monthly > 0 {
            let windowStart = max(0, asOfIndex - window)
            let windowEnd = min(asOfIndex - 1, total - 1)   // 不含当月
            if windowEnd >= windowStart {
                for index in windowStart...windowEnd {
                    if (inRangeByIndex[index] ?? 0) >= monthly { recentCompleted += 1 }
                }
            }
        }
        // 窗口如实返回实际纳入的月数上限（调用方展示「过去 N 个月中 M 个月完成」）。
        let effectiveWindow = max(0, min(window, min(asOfIndex, total)))

        return SavingsProgress(
            monthsElapsed: monthsElapsed,
            plannedThisMonthCents: inPlanThisMonth && monthly > 0 ? monthly : 0,
            actualThisMonthCents: inPlanThisMonth ? (inRangeByIndex[asOfIndex] ?? 0) : 0,
            plannedToDateCents: plannedToDate,
            actualToDateCents: actualToDate,
            outOfRangeCents: outOfRange,
            recentCompletedMonths: recentCompleted,
            recentWindowMonths: effectiveWindow)
    }
}

/// 储蓄目标反推（不计利息的保守口径，Arena 方案 9.2）。
public enum SavingsTargetMath {

    /// 每月所需本金 = ceil((目标 − 初始) / 月数)，整数分向上取整，全程无浮点。
    /// - 目标 ≤ 初始：返回 0（现有本金已覆盖目标本金）；
    /// - 月数 < 1 或差值溢出：返回 nil（无法反推，调用方显示友好文案）。
    public static func monthlyRequiredCents(targetCents: Int64, initialCents: Int64,
                                            months: Int) -> Int64? {
        guard months >= 1 else { return nil }
        let target = max(0, targetCents)
        let initial = max(0, initialCents)
        guard target > initial else { return 0 }
        let (gap, overflow) = target.subtractingReportingOverflow(initial)
        guard !overflow else { return nil }
        // ceil(gap/months) 用 ((gap-1)/months)+1：gap ≥ 1 时 gap-1 不下溢、结果不上溢，
        // 避开 (gap + months - 1) 在 gap 接近 Int64.max 时的加法溢出陷阱。
        return ((gap - 1) / Int64(months)) + 1
    }
}

// MARK: - 存款方式说明卡（Arena 方案 6.2：每种策略的通俗解释）

/// 一种存款方式的结构化说明（纯文案数据，UI 直接渲染）。
/// 描述必须对齐 App 真实模拟口径：本 App 的「阶梯滚存」是简化模型
/// （每月 1 年期起步、到期滚 3 年），与传统「一次性资金分 1–5 年」的阶梯存款法不同，
/// 文案如实区分，不用传统说法掩盖实现差异（Arena 方案 6.2 的特别提醒）。
public struct SavingsStrategyGuide: Equatable, Sendable {
    public let oneLiner: String
    public let fitFor: String
    public let pros: String
    public let cons: String
    public let liquidity: String

    public init(oneLiner: String, fitFor: String, pros: String, cons: String, liquidity: String) {
        self.oneLiner = oneLiner
        self.fitFor = fitFor
        self.pros = pros
        self.cons = cons
        self.liquidity = liquidity
    }
}

extension SavingsStrategyKind {

    public var guide: SavingsStrategyGuide {
        switch self {
        case .demand:
            return SavingsStrategyGuide(
                oneLiner: "钱放在活期账户里，随时能取，利率最低。",
                fitFor: "近期可能要花的钱、还没想好怎么存的闲钱。",
                pros: "随存随取，最灵活；不用担心急用钱。",
                cons: "利率通常只有定期的一小半，长期放着利息损失明显。",
                liquidity: "★★★★★ 随时可取")
        case .monthlySlip1Y:
            return SavingsStrategyGuide(
                oneLiner: "每月存一笔 1 年期定期，坚持 12 个月后，从第 13 个月起每个月都有一笔存单到期。",
                fitFor: "工资稳定、想养成每月强制储蓄习惯的人（这也是央行科普推荐的经典方法）。",
                pros: "到期节奏规律：每个月都有钱到期，急用不慌；不用就本息续存，越滚越多。",
                cons: "第一年没有任何存单到期，急用只能按活期提前支取；单笔利率只是 1 年期档。",
                liquidity: "★★★★ 第 13 个月起每月有到期")
        case .rollingLadder:
            return SavingsStrategyGuide(
                oneLiner: "每月的钱先存 1 年期，到期后本息改存 3 年期——先用短期换灵活，再逐步搬进高息档。",
                fitFor: "能接受中期锁定、想在收益和灵活之间折中的人（类似传统「阶梯存款法」的简化版）。",
                pros: "收益明显高于纯 1 年滚动；新钱始终保留 1 年的灵活期。",
                cons: "滚入 3 年期后那部分要等满 3 年；比纯 3 年锁定收益低一截。",
                liquidity: "★★★ 新钱灵活、存量渐锁")
        case .threeYearLock:
            return SavingsStrategyGuide(
                oneLiner: "每月直接存 3 年期定期，到期后本息继续存 3 年期，全程吃最高利率档。",
                fitFor: "这笔钱确定 3 年以上都用不到、以利息最大化为目标的人。",
                pros: "同样条件下预计利息通常最高；利率下行期提前锁定长期利率。",
                cons: "前 3 年没有任何存单到期，提前支取按活期计息会损失大部分利息。",
                liquidity: "★★ 前 3 年无到期")
        }
    }
}
