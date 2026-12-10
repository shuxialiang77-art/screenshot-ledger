import Foundation

// MARK: - 储蓄池 / 主计划 / 备用方案（主计划轮，Arena 方案第六节 问题 B/C/D）。
//
// 三个概念必须分开（经济学口径）：
// - 「我实际拥有多少钱」≈ 储蓄池 = 主计划初始本金 + 主计划下全部已记录存入（真实、不含任何利息）。
//   注意这是「累计投入」口径：App 不记录取出与实际到账利息，不等于当前可用余额；UI 文案须如此表述；
// - 「我计划投入多少钱」= 每月计划金额 × 月数（执行进度的分母）；
// - 「未来可能有多少钱」= SavingsProjector 的模拟估值（含应计利息，不是资产）。
// 规则：
// - 主计划至多一个，是储蓄池的承载者；存入记录只挂在主计划上。
// - 备用方案是纯情景：不单独记录存入，初始本金引用储蓄池实时值——同一笔钱绝不因多个方案被重复计算。
// - 旧数据迁移只做「最早创建者为主计划」，绝不自动合并多计划的资金（旧版多个计划可能代表不同账户的钱）；
//   旧备用方案自带的本金/记录保持不动，由 UI 给出需用户确认的「并入主计划」动作。
// - 全部纯函数、确定性、幂等（同一输入反复执行不产生重复动作）。

/// 计划在迁移/切换决策中的只读快照（App 层由 SwiftData 模型映射）。
public struct SavingsPlanSnapshot: Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let createdAt: Date
    public let startDate: Date
    public let isPrimary: Bool
    public let initialCents: Int64
    public let contributionCount: Int

    public init(id: UUID, name: String, createdAt: Date, startDate: Date,
                isPrimary: Bool, initialCents: Int64, contributionCount: Int) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.startDate = startDate
        self.isPrimary = isPrimary
        self.initialCents = max(0, initialCents)
        self.contributionCount = max(0, contributionCount)
    }
}

public enum SavingsPoolMath {

    /// 储蓄池 = 初始本金 + 全部已记录存入（真实投入，不含任何利息；区间外记录也是真钱，照算）。
    /// 溢出钳制到 Int64.max。
    public static func poolCents(initialCents: Int64, contributions: [SavingsContributionEntry]) -> Int64 {
        var total = max(0, initialCents)
        for entry in contributions where entry.amountCents > 0 {
            let (summed, overflow) = total.addingReportingOverflow(entry.amountCents)
            total = overflow ? Int64.max : summed
        }
        return total
    }
}

/// 迁移 / 维护动作：App 层按顺序执行（纯值，便于单测）。
public enum SavingsPoolAction: Equatable, Sendable {
    /// 把某计划设为主计划。
    case setPrimary(UUID)
    /// 清除某计划的主标记（出现多个主计划时保留最早者）。
    case clearPrimary(UUID)
    /// 把某计划的全部存入记录改挂到另一计划（切主计划 / 用户确认并入）。
    case moveContributions(from: UUID, to: UUID)
    /// 把某计划的初始本金并入另一计划的本金（切主计划：储蓄池整体随主计划转移），源本金清零。
    case moveInitial(from: UUID, to: UUID)
    /// 把某备用方案自带的旧版初始本金转为一条挂在主计划上的存入记录（用户确认并入时），并把该方案本金清零。
    case convertInitialToContribution(planID: UUID, toPrimary: UUID, amountCents: Int64, date: Date, note: String)
}

public enum SavingsPoolMigration {

    /// 启动/恢复备份后调用：保证「有计划则恰有一个主计划」。
    /// - 无计划 → []；
    /// - 恰一个主 → []（幂等）；
    /// - 多个主（理论不应出现，如多设备备份合并）→ 保留 createdAt 最早者，其余 clearPrimary；
    /// - 无主 → createdAt 最早者（并列按 uuid 字符串升序）setPrimary。
    /// 绝不移动任何资金或记录。
    public static func ensurePrimaryActions(plans: [SavingsPlanSnapshot]) -> [SavingsPoolAction] {
        guard !plans.isEmpty else { return [] }
        let primaries = plans.filter(\.isPrimary).sorted(by: earliest)
        if primaries.count == 1 { return [] }
        if primaries.count > 1 {
            return primaries.dropFirst().map { .clearPrimary($0.id) }
        }
        guard let chosen = plans.sorted(by: earliest).first else { return [] }
        return [.setPrimary(chosen.id)]
    }

    /// 用户把备用方案设为主计划：主标记互换，储蓄池（初始本金 + 存入记录）随主计划整体转移到新主上。
    /// 备用方案自带的旧版记录（迁移遗留）原地保留——它成为主后这些记录自然计入；
    /// 旧主变备用后不再承载储蓄池（本金与记录全部移走）。current == target 或 target 不存在 → []。
    public static func switchPrimaryActions(plans: [SavingsPlanSnapshot], to targetID: UUID) -> [SavingsPoolAction] {
        guard let target = plans.first(where: { $0.id == targetID }) else { return [] }
        let current = plans.first(where: \.isPrimary)
        if current?.id == targetID { return [] }
        var actions: [SavingsPoolAction] = []
        if let current {
            actions.append(.clearPrimary(current.id))
            if current.initialCents > 0 {
                actions.append(.moveInitial(from: current.id, to: target.id))
            }
            if current.contributionCount > 0 {
                actions.append(.moveContributions(from: current.id, to: target.id))
            }
        }
        actions.append(.setPrimary(target.id))
        return actions
    }

    /// 用户确认把旧版备用方案的独立资金并入主计划：记录改挂主计划；旧本金转为一条存入记录
    ///（日期 = 该方案开始月，备注说明来源，可查可删），并清零该方案本金。无可并入内容 → []。
    public static func mergeLegacyFundsActions(backup: SavingsPlanSnapshot,
                                               primary: SavingsPlanSnapshot) -> [SavingsPoolAction] {
        guard backup.id != primary.id, primary.isPrimary, !backup.isPrimary else { return [] }
        var actions: [SavingsPoolAction] = []
        if backup.contributionCount > 0 {
            actions.append(.moveContributions(from: backup.id, to: primary.id))
        }
        if backup.initialCents > 0 {
            actions.append(.convertInitialToContribution(planID: backup.id, toPrimary: primary.id,
                                                         amountCents: backup.initialCents,
                                                         date: backup.startDate,
                                                         note: "原计划「\(backup.name)」的初始本金并入"))
        }
        return actions
    }

    /// 备用方案是否还带着旧版独立资金（需要 UI 给「并入」入口）。
    public static func hasLegacyFunds(_ backup: SavingsPlanSnapshot) -> Bool {
        !backup.isPrimary && (backup.initialCents > 0 || backup.contributionCount > 0)
    }

    private static func earliest(_ lhs: SavingsPlanSnapshot, _ rhs: SavingsPlanSnapshot) -> Bool {
        if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}

// MARK: - 增长曲线数据：实际累计 vs 计划 / 里程碑

/// 实际累计投入的月度点（曲线「实线」部分）。
public struct SavingsActualPoint: Equatable, Sendable {
    /// 0 起，与 SavingsProjectionPoint.monthIndex 同口径。
    public let monthIndex: Int
    /// 初始本金 + 截至该月（含）计划区间内的存入记录累计。
    public let cumulativeCents: Int64
}

public enum SavingsActualSeries {

    /// 实际累计序列：从开始月到 asOf 所在月（含，且不超过规划期末），计划未开始 → []。
    /// 只计计划区间内的记录（与执行进度口径一致；区间外记录在详情页单独披露）。
    public static func cumulative(anchor: Date, totalMonths: Int, initialCents: Int64,
                                  contributions: [SavingsContributionEntry],
                                  asOf: Date, calendar: Calendar = .current) -> [SavingsActualPoint] {
        let total = min(max(1, totalMonths), 600)
        let asOfIndex = SavingsMilestones.monthIndex(of: asOf, anchor: anchor, calendar: calendar)
        guard asOfIndex >= 0 else { return [] }
        let lastIndex = min(asOfIndex, total - 1)

        var byMonth: [Int: Int64] = [:]
        for entry in contributions where entry.amountCents > 0 {
            let index = SavingsMilestones.monthIndex(of: entry.date, anchor: anchor, calendar: calendar)
            guard index >= 0, index < total else { continue }
            let (summed, overflow) = (byMonth[index] ?? 0).addingReportingOverflow(entry.amountCents)
            byMonth[index] = overflow ? Int64.max : summed
        }
        var running = max(0, initialCents)
        var points: [SavingsActualPoint] = []
        for index in 0...lastIndex {
            let (summed, overflow) = running.addingReportingOverflow(byMonth[index] ?? 0)
            running = overflow ? Int64.max : summed
            points.append(SavingsActualPoint(monthIndex: index, cumulativeCents: running))
        }
        return points
    }
}

public enum SavingsMilestones {

    /// 某日期相对计划锚点的日历月索引（可为负 = 开始前；≥ totalMonths = 结束后）。
    public static func monthIndex(of date: Date, anchor: Date, calendar: Calendar = .current) -> Int {
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        let anchorYear = calendar.component(.year, from: anchor)
        let anchorMonth = calendar.component(.month, from: anchor)
        return (year * 12 + month) - (anchorYear * 12 + anchorMonth)
    }

    /// 预计达成目标的月索引：模拟总资产首次 ≥ 目标的月（预测口径，含应计利息）；达不到 → nil。
    /// 目标 ≤ 0 → nil。
    public static func targetReachMonthIndex(points: [SavingsProjectionPoint], targetCents: Int64) -> Int? {
        guard targetCents > 0 else { return nil }
        return points.first(where: { $0.totalCents >= targetCents })?.monthIndex
    }

    /// 存款保险单一机构限额（分）：50 万元。同一存款人在同一家投保机构的被保险存款本息合计最高偿付。
    public static let depositInsuranceLimitCents: Int64 = 50_000_000
}
