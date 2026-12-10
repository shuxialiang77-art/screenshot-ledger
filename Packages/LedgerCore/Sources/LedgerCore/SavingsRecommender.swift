import Foundation

// MARK: - 储蓄参考方案引擎（主计划/备用方案轮，Arena 方案第八节）。
//
// 设计约束：
// - 纯本地、确定性、可解释：不联网、不调用模型、不做黑箱评分；相同输入必然相同输出。
// - 同口径：每个候选都用 SavingsProjector 跑真实存法模型（同一现金流、同一规划期、同一银行利率），
//   不是"把 3 年期利率套到 3 年储蓄"。
// - 硬筛 与 排序 分离：期限明显不匹配的存法（存单在规划期内根本到不了期）不进入候选，
//   不会仅因利息高而排第一；流动性与期限匹配优先于微小收益差。
// - 全程整数（分 / bp / 月），排序键为字典序整数元组 + SavingsStrategyKind / SavingsBank 的固定 case 顺序兜底。
// - 合规：输出只是「规则筛选得到的参考方案」，UI 必须标注"不构成收益承诺、不构成金融产品推荐"；
//   文案禁用「最佳银行 / 最赚钱 / 保证收益 / 绝对安全」。

public struct SavingsRecommendationInput: Equatable, Sendable {
    public var initialCents: Int64
    public var monthlyCents: Int64
    /// 规划期（月，1…600）。
    public var totalMonths: Int
    /// 用户已主动选择的银行：非 nil 时两个方案都按该银行测算（尊重用户偏好），另给「换行差额」提示。
    public var preferredBank: SavingsBank?
    /// 候选银行池（默认全部 11 项）。
    public var candidateBanks: [SavingsBank]

    public init(initialCents: Int64, monthlyCents: Int64, totalMonths: Int,
                preferredBank: SavingsBank? = nil,
                candidateBanks: [SavingsBank] = SavingsBank.allCases) {
        self.initialCents = max(0, initialCents)
        self.monthlyCents = max(0, monthlyCents)
        self.totalMonths = min(max(1, totalMonths), 600)
        self.preferredBank = preferredBank
        self.candidateBanks = candidateBanks
    }
}

/// 方案画像：决定标题与理由模板，不是评分。
public enum SavingsRecommendationProfile: String, Equatable, Sendable, CaseIterable {
    /// 同口径预计利息最高。
    case yieldFirst
    /// 到期节奏最密 / 期末锁定最少。
    case liquidityFirst
    /// 利息仅次于方案一（流动性方案与方案一重合时的补位）。
    case balanced
    /// 活期：规划期太短或钱随时要用。
    case alwaysAvailable

    public var title: String {
        switch self {
        case .yieldFirst: return "利息更多"
        case .liquidityFirst: return "用钱更灵活"
        case .balanced: return "收益与灵活折中"
        case .alwaysAvailable: return "随时可取"
        }
    }
}

public struct SavingsRecommendation: Equatable, Sendable {
    public let profile: SavingsRecommendationProfile
    public let strategy: SavingsStrategyKind
    public let bank: SavingsBank
    public let projection: SavingsProjection
    /// 建议原因（含同口径数字）。
    public let reason: String
    /// 主要取舍。
    public let tradeoff: String
    /// 适用前提。
    public let precondition: String
    /// 若有来源可信且同口径利息明显更高/更低的其他银行：一句话差额提示（nil = 不提）。
    public let bankAlternativeNote: String?
    /// 到期滚存的存单期限放不进规划期（如 24 个月规划用阶梯滚存）：true = 文案已提醒锁定超期。
    public let rolloverExceedsHorizon: Bool
}

public enum SavingsRecommender {

    /// 硬筛：每月新钱开的存单必须能在规划期内（含期末当月）到期；活期始终合格。
    /// 例：规划 24 个月 → 3 年锁定出局；规划 11 个月 → 只剩活期。
    public static func eligibleStrategies(totalMonths: Int) -> [SavingsStrategyKind] {
        let months = min(max(1, totalMonths), 600)
        return SavingsStrategyKind.allCases.filter { kind in
            kind == .demand || kind.newDepositTermMonths <= months
        }
    }

    /// 来源可信度（越大越可信）：官网公告 / 官网利率表 = 2，公开报道 = 1，参考估算（非具体银行）= 0。
    public static func sourceTrust(_ kind: SavingsRateSourceKind) -> Int {
        switch kind {
        case .officialAnnouncement, .officialPage: return 2
        case .publicReport: return 1
        case .referenceEstimate: return 0
        }
    }

    /// 银行排序（针对某一存法）：来源可信度降序 → 同口径预计利息降序 → SavingsBank 固定顺序。
    /// 「其他银行参考档」利率最高但来源为估算，永远排不到可信具体银行之前。
    public static func rankBanks(for strategy: SavingsStrategyKind,
                                 input: SavingsRecommendationInput) -> [SavingsBank] {
        let order = Dictionary(uniqueKeysWithValues: SavingsBank.allCases.enumerated().map { ($1, $0) })
        return input.candidateBanks
            .map { bank -> (bank: SavingsBank, trust: Int, interest: Int64, order: Int) in
                let projection = SavingsProjector.project(
                    SavingsInput.make(strategy: strategy, bank: bank,
                                      initialCents: input.initialCents,
                                      monthlyCents: input.monthlyCents,
                                      totalMonths: input.totalMonths))
                return (bank, sourceTrust(bank.sourceKind), projection.totalInterestCents, order[bank] ?? Int.max)
            }
            .sorted { lhs, rhs in
                if lhs.trust != rhs.trust { return lhs.trust > rhs.trust }
                if lhs.interest != rhs.interest { return lhs.interest > rhs.interest }
                return lhs.order < rhs.order
            }
            .map(\.bank)
    }

    /// 候选（内部）：存法 + 投影 + 排序键。
    private struct Candidate {
        let strategy: SavingsStrategyKind
        let projection: SavingsProjection
        /// 0 = 滚存期限也放得进规划期；1 = 滚存会锁到规划期之后。
        let fitPenalty: Int
        /// 首笔到期月索引（活期视为 0 = 随时；无到期视为 Int.max）。
        let firstMaturity: Int
        let caseIndex: Int

        var interest: Int64 { projection.totalInterestCents }
        /// 流动性主键：规划期结束后 1 年内能到期取用的本息（越多越灵活）。
        /// 十二存单法到期末所有存单都在下一年内到期；阶梯滚存大半已锁进 3 年期——这才是用户感知的"灵活"。
        var nextYearAvailable: Int64 { projection.nextYearAvailableCents }
        /// 最晚一张在途存单的到期月（越早越灵活）。
        var latestMaturity: Int { projection.latestMaturityMonthIndex ?? 0 }
    }

    /// 最多 2 个方案。金额全为 0 或候选为空时返回 []（UI 显示"填好金额与期限后给出参考方案"）。
    public static func recommend(_ input: SavingsRecommendationInput) -> [SavingsRecommendation] {
        guard input.initialCents + input.monthlyCents > 0, !input.candidateBanks.isEmpty else { return [] }
        let eligible = eligibleStrategies(totalMonths: input.totalMonths)
        guard !eligible.isEmpty else { return [] }

        let caseOrder = Dictionary(uniqueKeysWithValues: SavingsStrategyKind.allCases.enumerated().map { ($1, $0) })

        // 银行：用户已选则尊重；否则按「期限最长的合格存法」做银行排序取第一（allCases 按期限递增，
        // eligible.last 即最长期限者）。两方案共用同一银行，避免推荐发散。
        let bankRankingStrategy = eligible.last ?? .demand
        let bank = input.preferredBank ?? rankBanks(for: bankRankingStrategy, input: input).first ?? .icbc

        let candidates: [Candidate] = eligible.map { kind in
            let projection = SavingsProjector.project(
                SavingsInput.make(strategy: kind, bank: bank,
                                  initialCents: input.initialCents,
                                  monthlyCents: input.monthlyCents,
                                  totalMonths: input.totalMonths))
            let penalty = (kind == .demand || kind.rolloverTermMonths <= input.totalMonths) ? 0 : 1
            let first = kind == .demand ? 0 : (projection.firstMaturityMonthIndex ?? Int.max)
            return Candidate(strategy: kind, projection: projection, fitPenalty: penalty,
                             firstMaturity: first, caseIndex: caseOrder[kind] ?? Int.max)
        }

        // 收益优先：期限匹配 → 利息高 → 到期早 → 固定序。
        let byYield = candidates.sorted { lhs, rhs in
            if lhs.fitPenalty != rhs.fitPenalty { return lhs.fitPenalty < rhs.fitPenalty }
            if lhs.interest != rhs.interest { return lhs.interest > rhs.interest }
            if lhs.firstMaturity != rhs.firstMaturity { return lhs.firstMaturity < rhs.firstMaturity }
            return lhs.caseIndex < rhs.caseIndex
        }
        guard let primary = byYield.first else { return [] }

        // 灵活优先（不含活期——活期"最灵活"是废话；只有活期时它就是唯一方案）：
        // 期限匹配 → 首笔到期早 → 期末后 1 年内可取用本息多 → 最晚锁定早 → 利息高 → 固定序。
        let nonDemand = candidates.filter { $0.strategy != .demand }
        let byLiquidity = nonDemand.sorted { lhs, rhs in
            if lhs.fitPenalty != rhs.fitPenalty { return lhs.fitPenalty < rhs.fitPenalty }
            if lhs.firstMaturity != rhs.firstMaturity { return lhs.firstMaturity < rhs.firstMaturity }
            if lhs.nextYearAvailable != rhs.nextYearAvailable { return lhs.nextYearAvailable > rhs.nextYearAvailable }
            if lhs.latestMaturity != rhs.latestMaturity { return lhs.latestMaturity < rhs.latestMaturity }
            if lhs.interest != rhs.interest { return lhs.interest > rhs.interest }
            return lhs.caseIndex < rhs.caseIndex
        }

        var result: [SavingsRecommendation] = []
        let primaryProfile: SavingsRecommendationProfile = primary.strategy == .demand ? .alwaysAvailable : .yieldFirst
        result.append(make(candidate: primary, profile: primaryProfile, bank: bank, input: input))

        // 第二个方案：灵活优先若与方案一不同则取之；否则取收益序的第二名（活期 → 随时可取，其余 → 折中）。
        var second: (Candidate, SavingsRecommendationProfile)?
        if let liquid = byLiquidity.first, liquid.strategy != primary.strategy {
            second = (liquid, .liquidityFirst)
        } else if byYield.count > 1 {
            let runnerUp = byYield[1]
            second = (runnerUp, runnerUp.strategy == .demand ? .alwaysAvailable : .balanced)
        }
        if let (candidate, profile) = second {
            result.append(make(candidate: candidate, profile: profile, bank: bank, input: input))
        }
        return result
    }

    // MARK: 文案

    private static func make(candidate: Candidate, profile: SavingsRecommendationProfile,
                             bank: SavingsBank, input: SavingsRecommendationInput) -> SavingsRecommendation {
        let kind = candidate.strategy
        let guide = kind.guide
        let interestText = MoneyFormatter.digits(cents: candidate.interest)
        let horizon = SavingsMath.horizonText(months: input.totalMonths)
        let exceeds = candidate.fitPenalty == 1

        let reason: String
        switch profile {
        case .yieldFirst:
            reason = "按\(bank.displayName)参考利率同口径测算，\(kind.displayName)在 \(horizon) 内预计利息约 \(interestText) 元，是可选存法中最高的。"
        case .liquidityFirst:
            let firstText = candidate.firstMaturity == Int.max ? "规划期内没有存单到期" : "从第 \(candidate.firstMaturity + 1) 个月起陆续有存单到期"
            reason = "\(kind.displayName)\(firstText)，急用钱时不必把全部存单提前支取；预计利息约 \(interestText) 元。"
        case .balanced:
            reason = "\(kind.displayName)预计利息约 \(interestText) 元，仅次于方案一。\(guide.oneLiner)"
        case .alwaysAvailable:
            if input.totalMonths < 12 {
                reason = "规划期不到 1 年，1 年期存单到不了期：活期随存随取，预计利息约 \(interestText) 元。若能确定 1–3 个月不动用，可了解通知存款（本 App 不做模拟）。"
            } else {
                reason = "如果这笔钱随时可能要用，活期随存随取、没有提前支取损失；预计利息约 \(interestText) 元。"
            }
        }

        var tradeoff = guide.cons
        if exceeds {
            tradeoff += " 到期滚存的 \(kind.rolloverTermMonths / 12) 年期存单会锁到规划期之后，计划结束时取出按活期计息。"
        }

        return SavingsRecommendation(profile: profile, strategy: kind, bank: bank,
                                     projection: candidate.projection,
                                     reason: reason, tradeoff: tradeoff, precondition: guide.fitFor,
                                     bankAlternativeNote: bankAlternativeNote(for: kind, chosen: bank,
                                                                              interest: candidate.interest,
                                                                              input: input),
                                     rolloverExceedsHorizon: exceeds)
    }

    /// 换行差额提示（差额 ≤ 1 元不提，避免噪音），按序尝试：
    /// 1. 用户自选银行：若排序第一的可信银行利息更高，提示"换成 X 多约 Y 元"；
    /// 2. 引擎选行：若所选不是国有大行，给出与工商银行的中性对比（国有大行网点多、习惯顺手，利息略少）；
    /// 3. 所选已是可信度最高银行：若存在利息更高但来源可信度更低的银行（公开报道/估算口径），
    ///    如实披露"换 X 可能多约 Y 元，但数据未经理行官网核验，未纳入首选"——
    ///    数据质量门槛不隐藏收益差异，只解释排序原因（复审 R1）。
    private static func bankAlternativeNote(for strategy: SavingsStrategyKind, chosen: SavingsBank,
                                            interest: Int64, input: SavingsRecommendationInput) -> String? {
        guard strategy != .demand else { return nil }
        func interestFor(_ bank: SavingsBank) -> Int64 {
            SavingsProjector.project(SavingsInput.make(strategy: strategy, bank: bank,
                                                       initialCents: input.initialCents,
                                                       monthlyCents: input.monthlyCents,
                                                       totalMonths: input.totalMonths)).totalInterestCents
        }
        if input.preferredBank != nil {
            guard let top = rankBanks(for: strategy, input: input).first, top != chosen else { return nil }
            let delta = interestFor(top) - interest
            guard delta > 100 else { return nil }
            return "同口径下换成\(top.displayName)预计利息多约 \(MoneyFormatter.digits(cents: delta)) 元（参考利率来源：\(top.sourceKind.displayName)）；实际以银行执行为准。"
        }
        let stateOwned: SavingsBank = .icbc
        if chosen != stateOwned, input.candidateBanks.contains(stateOwned) {
            let delta = interest - interestFor(stateOwned)
            if delta > 100 {
                return "国有大行（如\(stateOwned.displayName)）同口径预计利息少约 \(MoneyFormatter.digits(cents: delta)) 元，但网点与使用习惯可能更顺手——利率不是唯一考量。"
            }
        }
        // 可信度门槛披露：利息更高但可信度更低的银行（如公开报道口径的浦发）
        let chosenTrust = sourceTrust(chosen.sourceKind)
        let higherInterest = input.candidateBanks
            .filter { sourceTrust($0.sourceKind) < chosenTrust }
            .max { lhs, rhs in
                let li = interestFor(lhs), ri = interestFor(rhs)
                if li != ri { return li < ri }
                return lhs.rawValue > rhs.rawValue
            }
        guard let candidate = higherInterest else { return nil }
        let delta = interestFor(candidate) - interest
        guard delta > 100 else { return nil }
        return "按公开口径换\(candidate.displayName)同口径预计利息可能多约 \(MoneyFormatter.digits(cents: delta)) 元，但其参考利率来源为\(candidate.sourceKind.displayName)、未经理行官网核验，因此未作为首选。"
    }
}

// MARK: - 共用装配

extension SavingsInput {

    /// 按「存法 + 银行」装配引擎输入（编辑表单实时预览、推荐引擎、情景方案共用，口径一致）：
    /// 活期不开存单；十二存单法新单/滚存都 1 年；阶梯滚存新单 1 年、滚存 3 年；3 年锁定新单/滚存都 3 年。
    public static func make(strategy: SavingsStrategyKind, bank: SavingsBank,
                            initialCents: Int64, monthlyCents: Int64, totalMonths: Int) -> SavingsInput {
        make(strategy: strategy, demandRateBp: bank.demandRateBp,
             y1RateBp: bank.rateBp(term: .y1), y3RateBp: bank.rateBp(term: .y3),
             initialCents: initialCents, monthlyCents: monthlyCents, totalMonths: totalMonths)
    }

    /// 旧版三档位同款装配。
    public static func make(strategy: SavingsStrategyKind, tier: BankTier,
                            initialCents: Int64, monthlyCents: Int64, totalMonths: Int) -> SavingsInput {
        make(strategy: strategy, demandRateBp: tier.demandRateBp,
             y1RateBp: tier.rateBp(term: .y1), y3RateBp: tier.rateBp(term: .y3),
             initialCents: initialCents, monthlyCents: monthlyCents, totalMonths: totalMonths)
    }

    public static func make(strategy: SavingsStrategyKind, demandRateBp: Int, y1RateBp: Int, y3RateBp: Int,
                            initialCents: Int64, monthlyCents: Int64, totalMonths: Int) -> SavingsInput {
        let newRate: Int
        let rollRate: Int
        switch strategy {
        case .demand: (newRate, rollRate) = (0, 0)
        case .monthlySlip1Y: (newRate, rollRate) = (y1RateBp, y1RateBp)
        case .rollingLadder: (newRate, rollRate) = (y1RateBp, y3RateBp)
        case .threeYearLock: (newRate, rollRate) = (y3RateBp, y3RateBp)
        }
        return SavingsInput(initialCents: initialCents, monthlyCents: monthlyCents, totalMonths: totalMonths,
                            strategy: strategy, demandRateBp: demandRateBp,
                            newDepositRateBp: newRate, rolloverRateBp: rollRate)
    }
}

extension SavingsMath {

    /// 规划期文案：不足一年按月，整数年按年，其余「X 年 Y 个月」（App 层与引擎文案同源）。
    public static func horizonText(months: Int) -> String {
        let years = months / 12
        let rest = months % 12
        switch (years, rest) {
        case (0, let m): return "\(m) 个月"
        case (let y, 0): return "\(y) 年"
        case (let y, let m): return "\(y) 年 \(m) 个月"
        }
    }
}
