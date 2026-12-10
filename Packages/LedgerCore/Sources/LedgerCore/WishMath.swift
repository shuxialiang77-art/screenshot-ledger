import Foundation

/// 愿望清单（首页「为愿望攒钱」模块）纯逻辑：校验、汇总、进度与节奏提示。
/// [Engineering Decision] 省入是「主动记录的节省进度」事实，不与流水勾稽、
/// 不产生交易、不影响预算/统计/储蓄计划——口径与 SavingsContribution 同思路。
/// 金额一律 Int64 分；比例仅在展示层由 summary 一次性转换。
public enum WishMath {

    /// 同时进行的愿望上限（含已达成未归档）：首页模块是行式清单，条目必须有限才可读。
    public static let maxWishes = 8
    /// 名称最长字数（String.count，按字不算字节）。
    public static let maxNameLength = 20
    /// 备注最长字数。
    public static let maxNoteLength = 50
    /// 目标/单笔省入的金额上限（分）：¥999,999.99——个人愿望够用且远离 Int64 溢出。
    public static let maxAmountCents: Int64 = 99_999_999

    // MARK: - 汇总

    /// 愿望进度汇总（UI 唯一可信口径）。
    public struct Summary: Equatable {
        /// 有效省入合计（分，溢出饱和；脏数据忽略）。
        public let depositedCents: Int64
        public let targetCents: Int64
        /// 还差多少（分，恒 ≥ 0；达成后为 0）。
        public let remainingCents: Int64
        /// 进度 0...1（展示用；targetCents ≤ 0 时为 0）。
        public let progress: Double
        public let isAchieved: Bool

        public init(depositedCents: Int64 = 0, targetCents: Int64 = 0,
                    remainingCents: Int64 = 0, progress: Double = 0, isAchieved: Bool = false) {
            self.depositedCents = depositedCents
            self.targetCents = targetCents
            self.remainingCents = remainingCents
            self.progress = progress
            self.isAchieved = isAchieved
        }
    }

    /// 汇总：忽略 ≤0 与超过单笔上限的脏省入（与 SavingsContribution 的引擎口径一致）；
    /// 合计经 safeSum 饱和，绝不崩溃；超额省入允许——省入是事实记录，
    /// 进度封顶 100%、剩余归零（达成态由 deposited ≥ target 派生，不落库，永不矛盾）。
    public static func summary(targetCents: Int64, deposits: [Int64]) -> Summary {
        let total = safeSum(deposits.filter(isValidDeposit))
        guard targetCents > 0 else {
            return Summary(depositedCents: total, targetCents: targetCents,
                           remainingCents: 0, progress: 0, isAchieved: false)
        }
        let achieved = total >= targetCents
        let remaining = achieved ? 0 : targetCents - total
        let progress = min(1.0, Double(total) / Double(targetCents))
        return Summary(depositedCents: total, targetCents: targetCents,
                       remainingCents: remaining, progress: progress, isAchieved: achieved)
    }

    // MARK: - 校验

    /// 省入金额有效性：0 < 金额 ≤ 单笔上限。
    public static func isValidDeposit(_ cents: Int64) -> Bool {
        cents > 0 && cents <= maxAmountCents
    }

    /// 饱和求和：任一项溢出即停在 Int64.max（内部防御路径；单笔有上限，
    /// 实际不可达，但金额代码必须不存在崩溃分支）。internal 供测试直测。
    static func safeSum(_ values: [Int64]) -> Int64 {
        var total: Int64 = 0
        for v in values {
            let (sum, overflow) = total.addingReportingOverflow(v)
            if overflow { return Int64.max }
            total = sum
        }
        return total
    }

    /// 创建/编辑愿望的校验结果（UI 据此映射中文提示，引擎不感知文案）。
    public enum InputIssue: Equatable {
        case emptyName
        case nameTooLong
        case noteTooLong
        case invalidAmount      // ≤ 0 或超上限
        case tooManyWishes      // 超过 maxWishes
    }

    /// 校验愿望输入。name/note 先去首尾空白；targetCents 直接用分。
    /// wishCount 传「未归档愿望数」（归档不计入上限）。
    public static func validate(name: String, targetCents: Int64,
                                note: String?, wishCount: Int) -> InputIssue? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .emptyName }
        if trimmed.count > maxNameLength { return .nameTooLong }
        if let note, note.trimmingCharacters(in: .whitespacesAndNewlines).count > maxNoteLength {
            return .noteTooLong
        }
        guard targetCents > 0, targetCents <= maxAmountCents else { return .invalidAmount }
        if wishCount >= maxWishes { return .tooManyWishes }
        return nil
    }

    // MARK: - 节奏提示

    /// 设了期限时给「每天约省多少」：剩余 / 剩余天数，向上取整到角（10 分），
    /// 至少 1 元。没期限、已达成、已过期或剩余为 0 → nil（不显示该行）。
    public static func dailyPaceCents(remainingCents: Int64, deadline: Date?,
                                      now: Date, calendar: Calendar) -> Int64? {
        guard let deadline, remainingCents > 0 else { return nil }
        let start = calendar.startOfDay(for: now)
        let end = calendar.startOfDay(for: deadline)
        let days = calendar.dateComponents([.day], from: start, to: end).day ?? 0
        guard days > 0 else { return nil }
        let raw = Int64(ceil(Double(remainingCents) / Double(days)))
        let rounded = Int64(ceil(Double(raw) / 10) * 10)
        return max(100, rounded)
    }
}
