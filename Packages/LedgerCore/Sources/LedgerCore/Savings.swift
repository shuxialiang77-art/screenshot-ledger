import Foundation

// MARK: - 储蓄规划（Stage 18「储蓄计划」）：定期存款策略模拟与增长曲线预估。
//
// 设计约束（AGENTS.md 铁律 + Arena 方案评审意见）：
// - 纯 Foundation；金额一律 Int64 分，利率一律 Int 基点（bp，1bp = 0.01%），全程无浮点参与计算。
// - 计息口径：整存整取到期一次还本付息、单利（利息 = 本金 × 年利率 × 年限），中国银行通行规则；
//   提前支取按活期计息——本模块的"应计利息"仅为统一模拟口径，UI 必须注明。
// - 策略不是名字而是参数：每月新钱开什么期限的存单、到期后按什么期限滚存。
//   四种经典存法（活期 / 十二存单法 / 阶梯滚存 / 3 年锁定）都是同一套模拟的特例，
//   比较时同一现金流、同一规划期、同一期末估值口径（Arena 方案「功能三」）。
// - 未来转存利率默认等于当前参考利率，这是明确的模拟假设，调用方 UI 必须注明（不构成收益承诺）。

/// 整存整取存期（月）。中国定期存款常见期限：3 个月 / 6 个月 / 1 / 2 / 3 / 5 年。
public enum DepositTerm: Int, CaseIterable, Sendable, Codable {
    case m3 = 3
    case m6 = 6
    case y1 = 12
    case y2 = 24
    case y3 = 36
    case y5 = 60

    public var months: Int { rawValue }

    public var displayName: String {
        switch self {
        case .m3: return "3个月"
        case .m6: return "6个月"
        case .y1: return "1年"
        case .y2: return "2年"
        case .y3: return "3年"
        case .y5: return "5年"
        }
    }

    public init?(months: Int) {
        guard let term = DepositTerm.allCases.first(where: { $0.months == months }) else { return nil }
        self = term
    }
}

/// 银行档位参考利率（年利率，单位 bp）。本 App 零网络（铁律），利率为 2026-10 网络调研参考值：
/// 国有大行挂牌与股份制银行一档按 2026-10 媒体汇总的挂牌区间；城商行/农商行的
/// 1 年 1.30%、3 年 1.75%、5 年 1.60%（利率倒挂）为调研实测点，未覆盖期限为同档估算。
/// UI 必须标注「参考利率，实际以银行执行为准」；不得把参考值当成实时数据展示。
public enum BankTier: String, CaseIterable, Sendable, Codable {
    case stateOwned
    case jointStock
    case cityRural

    public var displayName: String {
        switch self {
        case .stateOwned: return "国有大行"
        case .jointStock: return "股份制银行"
        case .cityRural: return "城商/农商行"
        }
    }

    /// 活期年利率（bp）。
    public var demandRateBp: Int {
        switch self {
        case .stateOwned, .jointStock: return 5
        case .cityRural: return 10
        }
    }

    /// 各存期挂牌参考年利率（bp）。
    public func rateBp(term: DepositTerm) -> Int {
        switch self {
        case .stateOwned:
            switch term {
            case .m3: return 65
            case .m6: return 85
            case .y1: return 95
            case .y2: return 105
            case .y3: return 125
            case .y5: return 130
            }
        case .jointStock:
            switch term {
            case .m3: return 70
            case .m6: return 90
            case .y1: return 115
            case .y2: return 120
            case .y3: return 130
            case .y5: return 135
            }
        case .cityRural:
            switch term {
            case .m3: return 90
            case .m6: return 110
            case .y1: return 130
            case .y2: return 145
            case .y3: return 175
            case .y5: return 160
            }
        }
    }

    /// 一行展示主要期限利率："1年 0.95% · 3年 1.25% · 5年 1.30%"（编辑页/详情页共用）。
    public var rateSummary: String {
        [DepositTerm.y1, .y3, .y5]
            .map { "\($0.displayName) \(SavingsMath.rateText(bp: rateBp(term: $0)))" }
            .joined(separator: " · ")
    }
}

/// 储蓄策略：每月新钱开什么存单 + 到期后按什么期限滚存。
public enum SavingsStrategyKind: String, CaseIterable, Sendable, Codable {
    /// 活期：随存随取，利息按月近似计提（活期实际按季结息，此处为统一月度口径的近似）。
    case demand
    /// 十二存单法：每月一笔 1 年期，到期本息与当月新钱合并续存 1 年期。
    /// 第 13 个月起每月都有存单到期，流动性最好（央行/建行储蓄科普，见调研记录）。
    case monthlySlip1Y
    /// 阶梯滚存：每月一笔 1 年期起步，到期本息滚入 3 年期——先用 1 年期换流动性，
    /// 再把存量逐步搬进 3 年期高息档（利率下行期「锁长」的折中做法）。
    case rollingLadder
    /// 3 年锁定：每月一笔 3 年期，到期续存 3 年期。预计利息通常最高，
    /// 但规划期前 3 年没有任何存单到期，提前用钱只能按活期支取。
    case threeYearLock

    public var displayName: String {
        switch self {
        case .demand: return "活期"
        case .monthlySlip1Y: return "十二存单法"
        case .rollingLadder: return "阶梯滚存"
        case .threeYearLock: return "3年锁定"
        }
    }

    public var summary: String {
        switch self {
        case .demand: return "随存随取，利息最低"
        case .monthlySlip1Y: return "每月 1 年期、到期滚 1 年；第 13 个月起每月都有存单到期"
        case .rollingLadder: return "每月 1 年期起步、到期滚 3 年；收益与流动性折中"
        case .threeYearLock: return "每月 3 年期、到期续 3 年；预计利息最高，前 3 年无到期"
        }
    }

    /// 每月新钱开的存单期限（月）；活期为 0。
    public var newDepositTermMonths: Int {
        switch self {
        case .demand: return 0
        case .monthlySlip1Y: return 12
        case .rollingLadder: return 12
        case .threeYearLock: return 36
        }
    }

    /// 到期存单本息滚存的新期限（月）；活期为 0。
    public var rolloverTermMonths: Int {
        switch self {
        case .demand: return 0
        case .monthlySlip1Y: return 12
        case .rollingLadder: return 36
        case .threeYearLock: return 36
        }
    }
}

public enum SavingsMath {

    /// 整存整取到期利息（分）：单利 = 本金 × 年利率 × 存期，到期结算时一次性按此公式
    /// 舍入（half-up），不在存续期逐月累计舍入。公式 = principal × rateBp × months / 120000，
    /// 全程整数运算。溢出钳制仅为最后防线：SavingsInput 边界（本金/月存 ≤ 输入上限、
    /// 总月数 ≤ 600）下乘积可达约 7×10^18 以内，正常输入不会触发；触发时返回 Int64.max
    /// 并由调用方的输入边界保证不可达（Arena R2 P0-3）。
    public static func interest(principalCents: Int64, annualRateBp: Int, months: Int) -> Int64 {
        guard principalCents > 0, annualRateBp > 0, months > 0 else { return 0 }
        var value = principalCents
        for factor in [Int64(annualRateBp), Int64(months)] {
            let (result, overflow) = value.multipliedReportingOverflow(by: factor)
            guard !overflow else { return Int64.max }
            value = result
        }
        // (2n + d) / 2d 且 d 为偶数 ⇔ (n + d/2) / d：half-up 四舍五入。
        return (value + 60_000) / 120_000
    }

    /// 收益率展示值（bp，整数）：利息 ÷ 本金 × 10000；本金为 0 或溢出时返回 nil。
    public static func yieldBp(interestCents: Int64, principalCents: Int64) -> Int? {
        guard principalCents > 0 else { return nil }
        let (value, overflow) = interestCents.multipliedReportingOverflow(by: 10_000)
        guard !overflow else { return nil }
        return Int(value / principalCents)
    }

    /// `95 → "0.95%"`、`130 → "1.30%"`、`5 → "0.05%"`。纯整数排版，不走浮点。
    public static func rateText(bp: Int) -> String {
        let whole = bp / 100
        let frac = bp % 100
        guard frac != 0 else { return "\(whole)%" }
        let fracText = frac < 10 ? "0\(frac)" : "\(frac)"
        return "\(whole).\(fracText)%"
    }

    /// 应计利息与到期利息是同一公式、两种口径（Arena R2 P0-1）：
    /// - maturityInterest：到期时按满期限一次性计算并舍入（结算时调用）；
    /// - accrued：按「原始本金 × 利率 × 已存整月数」整体重算（不是逐月舍入累加），
    ///   仅为曲线绘制的模拟估值，不代表提前支取实际可得（提前支取按活期，UI 注明）。
    /// 两种口径同源于一个整数公式，同一笔利息在到期结算后即从应计转为已实现，不会重复计入。

    /// 定期到期日：对月对日（10月22日存 1 年 → 次年 10月22日），月末钳制
    /// （1月31日存 3 个月 → 4月30日；平年 2月29日 → 2月28日）。跨年与闰年由月索引推进天然覆盖。
    public static func maturityDate(from: Date, months: Int, calendar: Calendar = .current) -> Date {
        let day = calendar.component(.day, from: from)
        let baseYear = calendar.component(.year, from: from)
        let baseMonth = calendar.component(.month, from: from)
        let monthIndex = baseYear * 12 + (baseMonth - 1) + months
        let year = monthIndex / 12
        let month = monthIndex % 12 + 1
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = min(day, RecurringEngine.daysInMonth(year: year, month: month, calendar: calendar))
        return calendar.date(from: components) ?? from
    }
}

// MARK: - 投影模拟

/// 模拟输入。三个利率显式传入（而非内置档位），LedgerCore 不绑定任何"当前时点"数据。
public struct SavingsInput: Equatable, Sendable {
    public var initialCents: Int64
    public var monthlyCents: Int64
    /// 规划期（月，1…600）。投影按月推进，期末口径统一为「规划期末」。
    public var totalMonths: Int
    public var strategy: SavingsStrategyKind
    public var demandRateBp: Int
    /// 每月新钱存单的年利率（bp）；活期策略忽略。
    public var newDepositRateBp: Int
    /// 到期滚存存单的年利率（bp）；模拟假设：未来转存利率 = 此值（UI 必须注明）。
    public var rolloverRateBp: Int

    public init(initialCents: Int64, monthlyCents: Int64, totalMonths: Int,
                strategy: SavingsStrategyKind,
                demandRateBp: Int, newDepositRateBp: Int, rolloverRateBp: Int) {
        self.initialCents = max(0, initialCents)
        self.monthlyCents = max(0, monthlyCents)
        self.totalMonths = min(max(1, totalMonths), 600)
        self.strategy = strategy
        self.demandRateBp = max(0, demandRateBp)
        self.newDepositRateBp = max(0, newDepositRateBp)
        self.rolloverRateBp = max(0, rolloverRateBp)
    }
}

/// 月度投影点。总资产恒等于 活期桶 + 未到期存单本金 + 未到期存单应计利息，
/// 应计利息是「持有至期末」的模拟口径（提前支取实际按活期，UI 注明）。
public struct SavingsProjectionPoint: Equatable, Sendable {
    /// 0 起：0 = 开始月月末。
    public let monthIndex: Int
    /// 累计已投入本金（初始 + 已存月份 × 月存）。
    public let principalCents: Int64
    /// 活期桶余额（含已结息）。
    public let demandCents: Int64
    /// 未到期存单本金合计（含滚存本息并入的部分）。
    public let depositPrincipalCents: Int64
    /// 未到期存单按单利应计的利息合计（模拟口径）。
    public let accruedInterestCents: Int64
    /// 到期已实现利息（已滚入存单本金或活期，是信息字段，不计入下列 total 的加总）。
    public let realizedInterestCents: Int64
    /// 预计总资产 = demand + depositPrincipal + accrued。
    public let totalCents: Int64
}

public struct SavingsProjection: Equatable, Sendable {
    public let points: [SavingsProjectionPoint]
    public let totalPrincipalCents: Int64
    public let finalTotalCents: Int64
    /// 首笔定存到期月索引（0 起，相对开始月）：计划期内已到期滚存的存单也计入；
    /// 若规划期内无到期而在途存单之后会到期，则为该月（可能落在规划期后）；活期策略为 nil。
    public let firstMaturityMonthIndex: Int?
    /// 规划期结束后 1 年内可到期取用的本息（含活期余额）——流动性参考。
    /// 滚存后 3 年期的存单不在窗口内，该值会显著小于总资产，如实反映锁定程度。
    public let nextYearAvailableCents: Int64
    /// 期末仍未到期的存单本金合计（含滚存本息并入的部分）；0 = 期末无锁定资金。
    public let unmaturedPrincipalCents: Int64
    /// 期末在途存单中最晚的到期月索引（0 起）；无在途存单为 nil。
    public let latestMaturityMonthIndex: Int?
    /// 「计划结束时全部取出」口径：活期桶 + 每张未到期存单按【本金 + 活期利率 × 已存整月数】
    /// 提前支取的估值（Arena 复审 R1 P0-1）。整存整取提前支取实际按活期计息——
    /// 短期计划 + 长期限存单时，该值可能远小于 finalTotalCents，且两种口径的排名可能反转。
    /// 月度粒度模拟：已存不足整月部分不计息（与活期按季结息的近似口径一致）。
    public let earlyWithdrawalValueCents: Int64

    public var totalInterestCents: Int64 { finalTotalCents - totalPrincipalCents }
}

/// 存单（模拟内部值对象）。
private struct Slip {
    var openMonth: Int
    var principalCents: Int64
    var termMonths: Int
    var rateBp: Int
    var maturityMonth: Int { openMonth + termMonths }
}

public enum SavingsProjector {

    /// 按月事件推进：月初结息（活期）→ 到期结算（滚存/转活期）→ 当月新钱开单 → 记录投影点。
    /// 事件模型对应 Arena 方案「计算要求 4」：新增储蓄 / 存单到期 / 自动转存 / 活期计息 / 期末估值。
    /// 到期本息独立开「滚存单」（按滚存期限），当月新钱独立开「新单」（按新单期限）——
    /// 不合并：阶梯滚存的语义要求到期部分滚 3 年期、当月新钱仍走 1 年期。
    public static func project(_ input: SavingsInput) -> SavingsProjection {
        let totalMonths = min(max(1, input.totalMonths), 600)
        var demand: Int64 = 0
        var slips: [Slip] = []
        var realized: Int64 = 0

        // 初始本金：第 0 月一次性入场（活期进桶，定期按新单期限开单）。
        if input.strategy == .demand {
            demand += input.initialCents
        } else if input.initialCents > 0 {
            slips.append(Slip(openMonth: 0, principalCents: input.initialCents,
                              termMonths: input.strategy.newDepositTermMonths,
                              rateBp: input.newDepositRateBp))
        }

        var points: [SavingsProjectionPoint] = []
        let initialCents = input.initialCents
        let monthlyCents = input.monthlyCents
        /// 计划期内首次存单到期月（对「第 N 个月起有存单到期」这个问题，
        /// 已到期滚存的存单也算——它们正是「每月都有到期」节奏的开始）。
        var firstSettledMonth: Int?

        for month in 0..<totalMonths {
            // 1) 活期结息：真实活期按日计息、按季结息（以银行条款为准）；月度粒度模拟取
            //    「每 3 个月按季结息」——利息按 3 个月一次性计入本金，下季度才复利。
            //    不做按月复利（Arena R2 P0-2：活期是全部策略的对比基准，口径不得高估）。
            if input.demandRateBp > 0, demand > 0, (month + 1) % 3 == 0 {
                demand += SavingsMath.interest(principalCents: demand,
                                               annualRateBp: input.demandRateBp, months: 3)
            }
            // 2) 到期结算：本息 = 本金 + 满期限利息；活期策略转活期，其余按滚存期限续存。
            let matured = slips.filter { $0.maturityMonth <= month }
            slips.removeAll { $0.maturityMonth <= month }
            if !matured.isEmpty, firstSettledMonth == nil {
                firstSettledMonth = month
            }
            for slip in matured {
                let interest = SavingsMath.interest(principalCents: slip.principalCents,
                                                    annualRateBp: slip.rateBp, months: slip.termMonths)
                realized += interest
                let proceeds = slip.principalCents + interest
                if input.strategy == .demand {
                    demand += proceeds
                } else {
                    slips.append(Slip(openMonth: month, principalCents: proceeds,
                                      termMonths: input.strategy.rolloverTermMonths,
                                      rateBp: input.rolloverRateBp))
                }
            }
            // 3) 当月新钱开单。
            if input.strategy == .demand {
                demand += monthlyCents
            } else if monthlyCents > 0 {
                slips.append(Slip(openMonth: month, principalCents: monthlyCents,
                                  termMonths: input.strategy.newDepositTermMonths,
                                  rateBp: input.newDepositRateBp))
            }
            // 4) 记录月末投影点。初始本金只投一次，之后每月累加月存。
            let principal = initialCents + monthlyCents * Int64(month + 1)
            var depositPrincipal: Int64 = 0
            var accrued: Int64 = 0
            for slip in slips {
                depositPrincipal += slip.principalCents
                let elapsed = month - slip.openMonth
                accrued += SavingsMath.interest(principalCents: slip.principalCents,
                                                annualRateBp: slip.rateBp, months: elapsed)
            }
            points.append(SavingsProjectionPoint(
                monthIndex: month,
                principalCents: principal,
                demandCents: demand,
                depositPrincipalCents: depositPrincipal,
                accruedInterestCents: accrued,
                realizedInterestCents: realized,
                totalCents: demand + depositPrincipal + accrued))
        }

        // 首笔到期 = 计划内已结算的最早月 与 在途存单最早到期月 中更早者（都无则为 nil）。
        let maturityMonths = slips.map(\.maturityMonth).sorted()
        let firstMaturity: Int?
        switch (firstSettledMonth, maturityMonths.first) {
        case let (settled?, live?): firstMaturity = min(settled, live)
        case let (settled?, nil): firstMaturity = settled
        case let (nil, live?): firstMaturity = live
        default: firstMaturity = nil
        }
        // 流动性：规划期结束后 1 年内（含端点 [end, end+11] 月）到期取用的本息 + 活期余额。
        var available = demand
        for slip in slips where slip.maturityMonth <= totalMonths + 11 {
            available += slip.principalCents
                + SavingsMath.interest(principalCents: slip.principalCents,
                                       annualRateBp: slip.rateBp, months: slip.termMonths)
        }
        // 「计划结束时全部取出」口径：期末把所有在途存单提前支取（本金 + 活期利率 × 已存整月）。
        // 滚存单的本金含已实现利息——到期转存后再提前支取按活期，与真实银行规则一致。
        var unmaturedPrincipal: Int64 = 0
        var earlyValue = demand
        var latestMaturity: Int?
        for slip in slips {
            unmaturedPrincipal += slip.principalCents
            if latestMaturity == nil || slip.maturityMonth > latestMaturity! {
                latestMaturity = slip.maturityMonth
            }
            let elapsed = max(0, totalMonths - slip.openMonth)
            earlyValue += slip.principalCents
                + SavingsMath.interest(principalCents: slip.principalCents,
                                       annualRateBp: input.demandRateBp, months: elapsed)
        }
        return SavingsProjection(
            points: points,
            totalPrincipalCents: initialCents + monthlyCents * Int64(totalMonths),
            finalTotalCents: points.last?.totalCents ?? 0,
            firstMaturityMonthIndex: firstMaturity,
            nextYearAvailableCents: available,
            unmaturedPrincipalCents: unmaturedPrincipal,
            latestMaturityMonthIndex: latestMaturity,
            earlyWithdrawalValueCents: earlyValue)
    }
}

// MARK: - 策略对比

public struct StrategyComparisonEntry: Equatable, Sendable {
    public let strategy: SavingsStrategyKind
    public let projection: SavingsProjection

    /// 相对另一策略多出的预计利息（分；可为负）。
    public func interestDelta(versus other: StrategyComparisonEntry) -> Int64 {
        projection.totalInterestCents - other.projection.totalInterestCents
    }
}

public enum SavingsStrategyComparison {

    /// 同一现金流、同一规划期、同一期末口径下跑全部策略，按期末总资产降序。
    /// 各策略利率取自同一银行档位；转存按当前参考利率假设（调用方注明）。
    public static func run(initialCents: Int64, monthlyCents: Int64, totalMonths: Int,
                           tier: BankTier) -> [StrategyComparisonEntry] {
        run(initialCents: initialCents, monthlyCents: monthlyCents, totalMonths: totalMonths,
            demandRateBp: tier.demandRateBp,
            y1RateBp: tier.rateBp(term: .y1), y3RateBp: tier.rateBp(term: .y3))
    }

    /// 具体银行版（细化轮）：与档位版同口径，只是利率来自 SavingsBank。
    public static func run(initialCents: Int64, monthlyCents: Int64, totalMonths: Int,
                           bank: SavingsBank) -> [StrategyComparisonEntry] {
        run(initialCents: initialCents, monthlyCents: monthlyCents, totalMonths: totalMonths,
            demandRateBp: bank.demandRateBp,
            y1RateBp: bank.rateBp(term: .y1), y3RateBp: bank.rateBp(term: .y3))
    }

    /// 共用实现：四策略共用（活期, 1 年, 3 年）三档利率，保证同口径公平对比（装配走 SavingsInput.make）。
    private static func run(initialCents: Int64, monthlyCents: Int64, totalMonths: Int,
                            demandRateBp: Int, y1RateBp: Int, y3RateBp: Int) -> [StrategyComparisonEntry] {
        SavingsStrategyKind.allCases.map { kind in
            let input = SavingsInput.make(strategy: kind, demandRateBp: demandRateBp,
                                          y1RateBp: y1RateBp, y3RateBp: y3RateBp,
                                          initialCents: initialCents, monthlyCents: monthlyCents,
                                          totalMonths: totalMonths)
            return StrategyComparisonEntry(strategy: kind, projection: SavingsProjector.project(input))
        }
        .sorted { $0.projection.finalTotalCents > $1.projection.finalTotalCents }
    }
}

extension SavingsStrategyComparison {

    /// 结论行动态文案（Arena 复审 R1 P0-2）：括注由胜出策略的属性生成，不硬编码
    /// 「锁定最久」——胜出者是十二存单法/阶梯滚存/活期时各不相同；差额 ≤ 1 元视为并列。
    /// entries 须为 run(...) 的降序结果；空数组返回 nil。
    public static func conclusionText(entries: [StrategyComparisonEntry]) -> String? {
        guard let best = entries.first else { return nil }
        // 并列：第一名与第二名预计利息差 ≤ 1 元（100 分）
        if entries.count > 1 {
            let runnerUp = entries[1]
            let delta = best.projection.totalInterestCents - runnerUp.projection.totalInterestCents
            if delta <= 100 {
                return "按当前模拟收益口径，「\(best.strategy.displayName)」与「\(runnerUp.strategy.displayName)」预计收益相差不到 1 元；请结合资金可用时间选择。"
            }
        }
        let tradeoff: String
        switch best.strategy {
        case .demand:
            tradeoff = "当前利率结构下定期优势很小；钱要随时用，活期就是合理选择"
        case .monthlySlip1Y:
            tradeoff = "它同时保有每月到期的流动性，锁定代价小"
        case .rollingLadder:
            tradeoff = "存量逐步锁进 3 年期，新钱仍保持 1 年灵活"
        case .threeYearLock:
            tradeoff = "代价是前 3 年没有存单到期，提前支取按活期计息"
        }
        return "模拟期末资产最高：\(best.strategy.displayName)（\(tradeoff)）"
    }
}
