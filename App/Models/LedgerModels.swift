import Foundation
import SwiftData
import LedgerCore

/// SwiftData 模型（discovery §11）。枚举一律以 String raw 存储，避免 SwiftData 枚举持久化的版本兼容问题。
/// [Engineering Decision] 不使用 relationship，仅存 categoryName/Key，查询在内存完成（单机数据量级）。

@Model
final class Transaction {
    @Attribute(.unique) var uuid: UUID
    var typeRaw: String                 // TxnType
    var amountCents: Int64              // 恒为正数，方向由 type 表达
    var categoryName: String?
    var merchant: String?
    var merchantKey: String?
    var note: String?
    var transactionDate: Date
    var createdAt: Date
    var updatedAt: Date
    var sourceRaw: String               // TxnSource
    var platformRaw: String             // PayPlatform
    var ocrAmountConfidence: Double?
    var contentHash: String?
    var fingerprint: String?
    var isRefund: Bool
    /// 不计入统计（垫付、自己转自己、信用卡还款误记等）；统计/预算/日历整体跳过。
    /// [Engineering Decision] 存 Bool?（nil = false）：SwiftData 轻量迁移不套用 Swift 默认值，
    /// 非可选新增字段会让老库迁移失败（真机升级打不开账本）——可选字段则可平滑加列。
    var excludeFromStats: Bool?
    /// 大额不进预算（Stage 43）：装修、旅游等一次性大额不参与预算考核，
    /// 但仍进统计与排行（与「不计入统计」语义分开——大额要如实反映花在哪）。
    /// [Engineering Decision] 可选新增列：SwiftData 轻量迁移对老库只加可选列才安全（同 excludeFromStats）。
    var excludeFromBudget: Bool?
    /// 退款关联的原支出 uuid（仅 isRefund 时有值）。
    var relatedTransactionId: UUID?
    /// 资金账户（钱迹对标）。转账时为转出账户，toAccountName 为转入账户。
    /// [Engineering Decision] 可选新增列：SwiftData 轻量迁移对老库只加可选列才安全（同 excludeFromStats）。
    var accountName: String?
    var toAccountName: String?
    /// 定期账单自动入账（Stage 17）：来源模板 + 计划发生日 key。模板删除后凭 recurringBillName 仍可溯源。
    var recurringBillUUID: UUID?
    var recurringOccurrenceKey: String?
    var recurringBillName: String?
    /// 可报销事实标记（T5）：仅标注，不改收支/统计口径；报销到账由用户记一笔关联退款。
    /// [Engineering Decision] 可选列：SwiftData 轻量迁移对老库只加可选列才安全（同 excludeFromStats）。
    var isReimbursable: Bool?
    /// 所属专项（Stage 30）；nil = 日常开销。只对支出有意义（收入、转账不参与集合）；
    /// 关联退款不存归属，聚合时按原支出抵扣。老账目全为 nil → 升级后自动算日常，无需补录。
    /// [Engineering Decision] 可选列：SwiftData 轻量迁移对老库只加可选列才安全（同 excludeFromStats）。
    var collectionUUID: UUID?
    /// 安全可花手动标记（Stage 44，仅收入有意义）。三态语义（注意与 excludeFromStats 的两态不同）：
    /// nil = 无手动标记（按分类默认推断：工资/薪金类 → 计入，其余 → 旁路）；
    /// true = 手动计入可花；false = 手动旁路。手动标记永远优先于推断（fieldOverrides 同哲学），
    /// 因此 false 不能归一化成 nil——推断语义与显式旁路必须可区分。
    /// [Engineering Decision] 可选列：SwiftData 轻量迁移对老库只加可选列才安全（项目铁律）。
    var includeInSafeToSpend: Bool?

    #Index<Transaction>([\.transactionDate], [\.contentHash], [\.merchantKey])

    init(id: UUID = UUID(), type: TxnType, amountCents: Int64, categoryName: String?,
         merchant: String? = nil, note: String? = nil, transactionDate: Date,
         source: TxnSource, platform: PayPlatform = .unknown,
         ocrAmountConfidence: Double? = nil, contentHash: String? = nil,
         fingerprint: String? = nil, isRefund: Bool = false,
         excludeFromStats: Bool = false, excludeFromBudget: Bool = false, relatedTransactionId: UUID? = nil,
         accountName: String? = nil, toAccountName: String? = nil,
         recurringBillUUID: UUID? = nil, recurringOccurrenceKey: String? = nil,
         recurringBillName: String? = nil, isReimbursable: Bool = false,
         collectionUUID: UUID? = nil, includeInSafeToSpend: Bool? = nil) {
        self.uuid = id
        self.typeRaw = type.rawValue
        self.amountCents = amountCents
        self.categoryName = categoryName
        self.merchant = merchant
        self.merchantKey = Dedupe.merchantKey(merchant)
        self.note = note
        self.transactionDate = transactionDate
        self.createdAt = Date()
        self.updatedAt = Date()
        self.sourceRaw = source.rawValue
        self.platformRaw = platform.rawValue
        self.ocrAmountConfidence = ocrAmountConfidence
        self.contentHash = contentHash
        self.fingerprint = fingerprint
        self.isRefund = isRefund
        // nil 归一化：false 存 nil，避免无谓的非默认值
        self.excludeFromStats = excludeFromStats ? true : nil
        self.excludeFromBudget = excludeFromBudget ? true : nil
        self.relatedTransactionId = relatedTransactionId
        self.accountName = accountName
        self.toAccountName = toAccountName
        self.recurringBillUUID = recurringBillUUID
        self.recurringOccurrenceKey = recurringOccurrenceKey
        self.recurringBillName = recurringBillName
        // nil 归一化：false 存 nil，避免无谓的非默认值
        self.isReimbursable = isReimbursable ? true : nil
        self.collectionUUID = collectionUUID
        // 三态直存：nil（推断）/ true（手动计入）/ false（手动旁路），false 绝不归一化成 nil。
        self.includeInSafeToSpend = includeInSafeToSpend
    }

    var type: TxnType {
        get { TxnType(rawValue: typeRaw) ?? .expense }
        set { typeRaw = newValue.rawValue; updatedAt = Date() }
    }
    var source: TxnSource {
        get { TxnSource(rawValue: sourceRaw) ?? .manual }
        set { sourceRaw = newValue.rawValue }
    }
    var platform: PayPlatform {
        get { PayPlatform(rawValue: platformRaw) ?? .unknown }
        set { platformRaw = newValue.rawValue }
    }
}

@Model
final class Category {
    @Attribute(.unique) var uuid: UUID
    var name: String
    var symbol: String                  // SF Symbol
    var kindRaw: String                 // TxnType
    var sortOrder: Int
    var isSystem: Bool
    var isHidden: Bool

    init(id: UUID = UUID(), name: String, symbol: String, kind: TxnType,
         sortOrder: Int, isSystem: Bool = true, isHidden: Bool = false) {
        self.uuid = id
        self.name = name
        self.symbol = symbol
        self.kindRaw = kind.rawValue
        self.sortOrder = sortOrder
        self.isSystem = isSystem
        self.isHidden = isHidden
    }

    var kind: TxnType {
        get { TxnType(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }
}

@Model
final class Budget {
    @Attribute(.unique) var uuid: UUID
    /// "2026-09" 格式的月份 key；总预算与分类预算共用本模型。
    var monthKey: String
    var amountCents: Int64
    /// nil = 月总预算。
    var categoryName: String?

    init(id: UUID = UUID(), monthKey: String, amountCents: Int64, categoryName: String? = nil) {
        self.uuid = id
        self.monthKey = monthKey
        self.amountCents = amountCents
        self.categoryName = categoryName
    }
}

/// 资金账户（钱迹对标，docs/03）。余额 = initialBalanceCents + 收入 − 支出 + 转入 − 转出（实时计算，不存值）。
@Model
final class Account {
    @Attribute(.unique) var uuid: UUID
    var name: String
    var symbol: String                  // SF Symbol
    var sortOrder: Int
    var isSystem: Bool
    var isHidden: Bool
    var initialBalanceCents: Int64      // 可为负（如信用卡）

    init(id: UUID = UUID(), name: String, symbol: String, sortOrder: Int,
         isSystem: Bool = false, isHidden: Bool = false, initialBalanceCents: Int64 = 0) {
        self.uuid = id
        self.name = name
        self.symbol = symbol
        self.sortOrder = sortOrder
        self.isSystem = isSystem
        self.isHidden = isHidden
        self.initialBalanceCents = initialBalanceCents
    }
}

@Model
final class MerchantRule {
    @Attribute(.unique) var merchantKey: String
    var categoryName: String
    var hitCount: Int
    var updatedAt: Date

    init(merchantKey: String, categoryName: String, hitCount: Int = 1) {
        self.merchantKey = merchantKey
        self.categoryName = categoryName
        self.hitCount = hitCount
        self.updatedAt = Date()
    }
}

/// 商户归一映射的类型（Stage 42）。枚举以 String raw 存储（同项目约定）。
enum MerchantGroupRuleKind: String {
    /// 用户显式合并（建议采纳 / 手动新建）：canonicalName = 用户指定的主名。
    case merge
    /// 用户「拆开 / 不再合并」：成员名单传给 MerchantNormalizer 展开为 key 对排除——
    /// 自动归一不再成组、建议清单不再出现（想再合并走手动新建）。
    case split
}

/// 商户归一映射（docs/05 §3，Stage 42）：归一 = **映射表**（canonical 显示名 ← 别名集合），
/// 绝不改写原始账目的商户字段；统计/排行/下钻走归一视图，拆开即时生效、历史统计立即还原。
/// 学习键（MerchantRule）与查重继续用原始商户名，归一只发生在聚合展示层。
/// [Engineering Decision] 新增独立 @Model 对轻量迁移安全（旧库只多一张表，不动旧模型存储结构）。
@Model
final class MerchantGroupRule {
    @Attribute(.unique) var uuid: UUID
    var kindRaw: String                 // MerchantGroupRuleKind
    /// merge：用户指定的主名。split：无主名概念，恒为空串。
    var canonicalName: String
    /// merge = 组内全部商户名（含主名）；split = 拆开/拒绝时的成员名单。
    var memberNames: [String]
    var createdAt: Date

    init(id: UUID = UUID(), kind: MerchantGroupRuleKind,
         canonicalName: String, memberNames: [String]) {
        self.uuid = id
        self.kindRaw = kind.rawValue
        self.canonicalName = canonicalName
        self.memberNames = memberNames
        self.createdAt = Date()
    }

    var kind: MerchantGroupRuleKind {
        get { MerchantGroupRuleKind(rawValue: kindRaw) ?? .merge }
        set { kindRaw = newValue.rawValue }
    }
}

/// 定期账单状态。枚举以 String raw 存储（同项目约定）。
enum BillStatus: String {
    case active
    case paused
}

/// 定期账单模板（Stage 17）：房租、会员订阅等固定周期支出。
/// 到期入账由 LedgerStore.RecurringBills.processDueBills 在 App 启动/回前台时执行（纯本地无后台任务）。
/// [Engineering Decision] 幂等不建独立执行记录表：交易表 recurringBillUUID + 自然日 key 查重即可，
/// 用户删除自动账单时把该日 key 记入 skippedKeys，防止下次执行悄悄重生。
@Model
final class RecurringBill {
    @Attribute(.unique) var uuid: UUID
    var name: String
    var amountCents: Int64                 // 恒为正，方向固定为支出
    var categoryName: String?
    var accountName: String?
    var note: String?
    var frequencyRaw: String               // BillFrequency（LedgerCore）
    var weekday: Int?                      // weekly：Calendar.weekday（1=周日…7=周六）
    var dayOfMonth: Int?                   // monthly/yearly：1…31（引擎钳制月末，锚点不丢失）
    var month: Int?                        // yearly：1…12
    var startDate: Date                    // 首个发生日下限（自然日语义）
    var endDate: Date?                     // 可选：之后不再生成（v1 未出 UI，模型先行）
    var statusRaw: String                  // BillStatus
    /// 规则生效日：创建、改周期结构（周期/扣费日/开始日期）、恢复时重置为当天——之前的缺口一律不补。
    var effectiveFrom: Date
    /// 用户删除自动账单后记录的自然日 key（"2026-10-22"），防止补账时重新生成。
    var skippedKeys: [String]?
    var pausedAt: Date?
    var createdAt: Date
    var updatedAt: Date

    init(id: UUID = UUID(), name: String, amountCents: Int64, categoryName: String?,
         accountName: String? = nil, note: String? = nil,
         frequency: BillFrequency, weekday: Int? = nil, dayOfMonth: Int? = nil, month: Int? = nil,
         startDate: Date, endDate: Date? = nil, effectiveFrom: Date = Date()) {
        self.uuid = id
        self.name = name
        self.amountCents = amountCents
        self.categoryName = categoryName
        self.accountName = accountName
        self.note = note
        self.frequencyRaw = frequency.rawValue
        self.weekday = weekday
        self.dayOfMonth = dayOfMonth
        self.month = month
        self.startDate = startDate
        self.endDate = endDate
        self.statusRaw = BillStatus.active.rawValue
        self.effectiveFrom = effectiveFrom
        self.skippedKeys = nil
        self.pausedAt = nil
        self.createdAt = Date()
        self.updatedAt = Date()
    }

    var status: BillStatus {
        get { BillStatus(rawValue: statusRaw) ?? .active }
        set { statusRaw = newValue.rawValue; updatedAt = Date() }
    }

    /// 引擎用的纯值规则（周期结构不含金额/分类等展示字段）。
    var rule: RecurringRule {
        get {
            let frequency = BillFrequency(rawValue: frequencyRaw) ?? .monthly
            return RecurringRule(frequency: frequency, weekday: weekday,
                                 dayOfMonth: dayOfMonth, month: month)
        }
        set {
            frequencyRaw = newValue.frequency.rawValue
            weekday = newValue.weekday
            dayOfMonth = newValue.dayOfMonth
            month = newValue.month
            updatedAt = Date()
        }
    }
}

/// 储蓄计划（Stage 18）：定期存款规划与增长曲线预估。
/// [Engineering Decision] 纯"规划模拟"工具：所有金额都是按参考利率推算的预估口径，
/// 不与流水勾稽、不产生交易（真实存单管理记入待办，docs/02 §5）。
/// 新增独立表对老库无迁移风险（SwiftData 轻量迁移允许加新表）。
@Model
final class SavingsPlan {
    @Attribute(.unique) var uuid: UUID
    var name: String
    /// 每月固定存入（分，恒为正）。
    var monthlyCents: Int64
    /// 初始已有一笔本金（分，可为 0）。
    var initialCents: Int64
    /// 首月锚点：取该日期所在月份为第 1 个月。
    var startDate: Date
    /// 规划期（月）：12 / 36 / 60 / 120。
    var totalMonths: Int
    var strategyRaw: String              // SavingsStrategyKind
    var tierRaw: String                  // BankTier（旧版三档，保留兼容：旧计划不静默换成具体银行）
    /// 具体银行（细化版）。nil = 旧版计划仍走 tierRaw 档位；用户编辑保存时写入。
    /// [Engineering Decision] 可选列：SwiftData 轻量迁移对老库只加可选列才安全（项目铁律）。
    var bankRaw: String?
    /// 储蓄目标金额（分，可选）。目标进度只按「已记录存入本金」统计，不含利息（Arena 9.1）。
    var targetCents: Int64?
    /// 月额修改冻结基数（Arena 复审 R1 P1-1）：修改每月金额时冻结截至当月的累计计划，
    /// 之后累计计划 = 冻结值 + 此后月数 × 新月额，避免改写历史执行基准。多次修改叠加。
    var baselinePlannedCents: Int64?
    var baselineMonthIndex: Int?
    /// 主计划标记（主计划轮）：主计划承载真实储蓄池（初始本金 + 全部存入记录），至多一个；
    /// 其余计划是「备用方案」= 纯情景，初始本金引用主计划储蓄池、不单独记录存入。
    /// nil = 旧数据未迁移（视为 false，由 LedgerStore.SavingsPlans.ensurePrimary 在启动时补齐）。
    /// [Engineering Decision] 可选列：SwiftData 轻量迁移对老库只加可选列才安全（项目铁律）。
    var isPrimary: Bool?
    /// 创建/编辑时的利率快照（bp）。参考利率随 App 版本可能调整，历史计划必须锁定
    /// 当时的计算依据，否则老计划的预测会随更新悄然变化（Arena R2 P1-6）。
    /// 用户在编辑页保存 = 主动确认按新参考利率重算，快照随之刷新。
    /// [Engineering Decision] 可选列：SwiftData 轻量迁移对老库只加可选列才安全（项目铁律）。
    var demandRateBpSnapshot: Int?
    var newDepositRateBpSnapshot: Int?
    var rolloverRateBpSnapshot: Int?
    var createdAt: Date
    var updatedAt: Date

    init(id: UUID = UUID(), name: String, monthlyCents: Int64, initialCents: Int64,
         startDate: Date, totalMonths: Int, strategy: SavingsStrategyKind, tier: BankTier,
         bank: SavingsBank? = nil, targetCents: Int64? = nil) {
        self.uuid = id
        self.name = name
        self.monthlyCents = monthlyCents
        self.initialCents = initialCents
        self.startDate = startDate
        self.totalMonths = totalMonths
        self.strategyRaw = strategy.rawValue
        self.tierRaw = tier.rawValue
        self.bankRaw = bank?.rawValue
        self.targetCents = targetCents
        self.demandRateBpSnapshot = Self.rates(strategy: strategy, bank: bank, tier: tier).demand
        self.newDepositRateBpSnapshot = Self.rates(strategy: strategy, bank: bank, tier: tier).new
        self.rolloverRateBpSnapshot = Self.rates(strategy: strategy, bank: bank, tier: tier).roll
        self.createdAt = Date()
        self.updatedAt = Date()
    }

    /// 策略对应的（活期, 新单, 滚存利率）。银行优先，旧计划回退档位。
    private static func rates(strategy: SavingsStrategyKind, bank: SavingsBank?, tier: BankTier) -> (demand: Int, new: Int, roll: Int) {
        func pair() -> (Int, Int) {
            switch strategy {
            case .demand: return (0, 0)
            case .monthlySlip1Y:
                let y1 = bank?.rateBp(term: .y1) ?? tier.rateBp(term: .y1)
                return (y1, y1)
            case .rollingLadder:
                return (bank?.rateBp(term: .y1) ?? tier.rateBp(term: .y1),
                        bank?.rateBp(term: .y3) ?? tier.rateBp(term: .y3))
            case .threeYearLock:
                let y3 = bank?.rateBp(term: .y3) ?? tier.rateBp(term: .y3)
                return (y3, y3)
            }
        }
        let (new, roll) = pair()
        return (bank?.demandRateBp ?? tier.demandRateBp, new, roll)
    }

    /// 编辑保存时刷新快照（用户主动确认新参考利率）。
    func refreshRateSnapshot() {
        let rates = Self.rates(strategy: strategy, bank: bank, tier: tier)
        demandRateBpSnapshot = rates.demand
        newDepositRateBpSnapshot = rates.new
        rolloverRateBpSnapshot = rates.roll
    }

    var strategy: SavingsStrategyKind {
        get { SavingsStrategyKind(rawValue: strategyRaw) ?? .monthlySlip1Y }
        set { strategyRaw = newValue.rawValue; updatedAt = Date() }
    }

    /// 读取口径：nil = false。
    var isPrimaryPlan: Bool { isPrimary ?? false }

    /// 迁移/切换决策用的只读快照（LedgerCore 纯函数输入）。
    func snapshot(contributionCount: Int) -> SavingsPlanSnapshot {
        SavingsPlanSnapshot(id: uuid, name: name, createdAt: createdAt, startDate: startDate,
                            isPrimary: isPrimaryPlan, initialCents: initialCents,
                            contributionCount: contributionCount)
    }

    /// 情景口径的引擎输入：备用方案把初始本金替换为主计划储蓄池实时值（同一笔钱不重复计算）。
    /// 主计划直接用自己的 input。
    func scenarioInput(poolCents: Int64) -> SavingsInput {
        var base = input
        base.initialCents = max(0, poolCents)
        return base
    }

    var tier: BankTier {
        get { BankTier(rawValue: tierRaw) ?? .stateOwned }
        set { tierRaw = newValue.rawValue; updatedAt = Date() }
    }

    /// 具体银行；旧计划（未选择银行）为 nil。
    var bank: SavingsBank? {
        get { bankRaw.flatMap(SavingsBank.init(rawValue:)) }
        set { bankRaw = newValue?.rawValue; updatedAt = Date() }
    }

    /// 利率来源显示名：具体银行名，或旧版档位名（提示可细选）。
    var rateSourceName: String {
        if let bank { return bank.displayName }
        switch tier {
        case .stateOwned: return "国有大行（旧版档）"
        case .jointStock: return "股份制银行（旧版档）"
        case .cityRural: return "其他银行参考档"
        }
    }

    /// 引擎输入：优先用创建/编辑时的利率快照（历史计划可复现）；
    /// 旧数据无快照（nil）时按 当前银行/档位 参考值回退。
    var input: SavingsInput {
        let rates = Self.rates(strategy: strategy, bank: bank, tier: tier)
        return SavingsInput(initialCents: initialCents, monthlyCents: monthlyCents,
                            totalMonths: totalMonths, strategy: strategy,
                            demandRateBp: demandRateBpSnapshot ?? rates.demand,
                            newDepositRateBp: newDepositRateBpSnapshot ?? rates.new,
                            rolloverRateBp: rolloverRateBpSnapshot ?? rates.roll)
    }

    /// 进度计算用的冻结基数（从未改过月额为 nil）。冻结月数钳制在当前规划期内。
    var progressBaseline: SavingsPlanBaseline? {
        guard let planned = baselinePlannedCents, let monthIndex = baselineMonthIndex,
              monthIndex >= 0 else { return nil }
        return SavingsPlanBaseline(plannedCents: planned, monthIndex: min(monthIndex, totalMonths))
    }

    /// 编辑保存时若月额发生变化：冻结「截至当前已开始月数」的累计计划基准
    /// （旧基数 + 旧月额 × 已开始月数，递归叠加）。已开始月数 = 0 时不冻结（无历史可保）。
    /// - Parameters:
    ///   - previousMonthlyCents: 修改前的月额。
    ///   - previousBaseline: 修改前的冻结基数。
    ///   - monthsElapsed: 当前已开始月数（调用方按 today 与 startDate 计算）。
    func freezeBaselineIfNeeded(previousMonthlyCents: Int64, monthsElapsed: Int) {
        guard monthsElapsed > 0, previousMonthlyCents != monthlyCents else { return }
        let elapsed = min(monthsElapsed, totalMonths)
        let previous = progressBaseline
        let monthsSinceFreeze = max(0, elapsed - (previous?.monthIndex ?? 0))
        let (frozen, overflow) = (previous?.plannedCents ?? 0)
            .addingReportingOverflow(previousMonthlyCents * Int64(monthsSinceFreeze))
        baselinePlannedCents = overflow ? (previous?.plannedCents ?? 0) : frozen
        baselineMonthIndex = elapsed
    }
}

/// 实际存入记录（储蓄计划细化）：一个月可多笔，金额可与每月计划不同。
/// [Engineering Decision] 只做「投入纪律」追踪：不与流水勾稽（储蓄是资产内部转移，
/// 不是消费）；累计存入 ≠ 银行账户资产（App 不知道真实产品/起息日/提前支取，Arena 4.7/4.8）。
/// uuid 关联计划而非 SwiftData relationship——与 Transaction.recurringBillUUID 同风格，
/// 轻量迁移安全；删除计划时由 LedgerStore.SavingsPlans 级联清理。
@Model
final class SavingsContribution {
    @Attribute(.unique) var uuid: UUID
    var planUUID: UUID
    /// 存入金额（分，恒为正；UI 校验，引擎对负数按脏数据忽略）。
    var amountCents: Int64
    /// 存入日期（进度统计按日历月归集）。
    var contributionDate: Date
    var note: String?
    var createdAt: Date

    init(id: UUID = UUID(), planUUID: UUID, amountCents: Int64,
         contributionDate: Date, note: String? = nil) {
        self.uuid = id
        self.planUUID = planUUID
        self.amountCents = amountCents
        self.contributionDate = contributionDate
        self.note = note
        self.createdAt = Date()
    }
}

// MARK: - 便利映射

/// 心情打卡记录（T6 竞品图「每天打卡」）：与钱完全无关的按日事实，独立模型而非 Transaction 挂列。
/// [Engineering Decision] 新增独立 @Model 对轻量迁移安全（旧库直接多一张表，不动旧模型存储结构）；
/// 每人每天至多一条：dayKey 唯一约束 + MoodStore.upsert 覆盖语义，重复打卡 = 改主意。
@Model
final class MoodRecord {
    /// "yyyy-MM-dd"（严格构造，见 LedgerCore.MoodDayKey；时区跟随设备日历）。
    @Attribute(.unique) var dayKey: String
    var moodRaw: String                 // MoodType
    var createdAt: Date
    var updatedAt: Date

    init(id: UUID = UUID(), dayKey: String, mood: MoodType) {
        self.dayKey = dayKey
        self.moodRaw = mood.rawValue
        self.createdAt = Date()
        self.updatedAt = Date()
    }

    var mood: MoodType? {
        get { MoodType(rawValue: moodRaw) }
        set {
            moodRaw = newValue?.rawValue ?? moodRaw
            updatedAt = Date()
        }
    }
}

extension Transaction {
    /// 读取口径：nil = false。
    var isExcludedFromStats: Bool { excludeFromStats ?? false }

    /// 大额不进预算读取口径：nil = false。
    var isExcludedFromBudget: Bool { excludeFromBudget ?? false }

    /// 可报销读取口径：nil = false。
    var isReimbursableFlag: Bool { isReimbursable ?? false }

    /// 滑动标记/取消报销（T5）。
    func toggleReimbursable() {
        isReimbursable = isReimbursableFlag ? nil : true
        updatedAt = Date()
    }

    /// 聚合用的只读投影（LedgerCore 可测）。
    /// 可归入集合的只有支出：收入 / 转账即使带 collectionUUID（脏数据）也按日常（nil）投影。
    var ledgerEntry: LedgerEntry {
        LedgerEntry(id: uuid, type: type, amountCents: amountCents,
                    categoryName: categoryName, transactionDate: transactionDate,
                    merchantKey: merchantKey, merchantName: merchant,
                    isRefund: isRefund, relatedID: relatedTransactionId,
                    excludeFromStats: isExcludedFromStats,
                    excludeFromBudget: isExcludedFromBudget,
                    accountName: accountName, toAccountName: toAccountName,
                    collectionID: collectionIDForAggregation,
                    safeToSpendMark: includeInSafeToSpend)
    }

    /// 集合归属的读取口径：仅支出类型有效。
    var collectionIDForAggregation: UUID? {
        type == .expense ? collectionUUID : nil
    }
}

enum MonthKey {
    static func key(for date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }
}
