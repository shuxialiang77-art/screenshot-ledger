import Foundation
import SwiftData
import LedgerCore

/// 愿望（首页「为愿望攒钱」模块）：想买的东西 / 想做的事情 + 目标金额；
/// 「省入」= 用户主动把省下的不必要支出记进愿望，只代表目标进度，
/// 不产生交易、不影响预算 / 统计 / 储蓄计划（与 SavingsContribution 口径同理）。
/// [Engineering Decision] 新增独立 @Model 对轻量迁移安全（旧库直接多一张表，不动旧模型）；
/// 达成态不落库，由 WishMath.summary 派生（deposited ≥ target），编辑目标后状态自动重算，永不矛盾。
@Model
final class Wish {
    @Attribute(.unique) var uuid: UUID
    var name: String
    /// 目标金额（分，恒为正；入口走 WishMath.validate）。
    var targetCents: Int64
    /// SF Symbol 名（创建页白名单内可选；nil = 默认 star.fill）。
    var symbol: String?
    /// 备注（可选，≤ WishMath.maxNoteLength 字）。
    var note: String?
    /// 可选期限：只用于「每天约省」节奏提示，不参与任何统计与到期行为。
    var deadline: Date?
    var createdAt: Date
    var updatedAt: Date
    /// 归档时间（nil = 未归档）。归档只是从首页清单收起，不删任何数据。
    var archivedAt: Date?

    init(id: UUID = UUID(), name: String, targetCents: Int64,
         symbol: String? = nil, note: String? = nil, deadline: Date? = nil) {
        self.uuid = id
        self.name = name
        self.targetCents = targetCents
        self.symbol = symbol
        self.note = note
        self.deadline = deadline
        self.createdAt = Date()
        self.updatedAt = Date()
    }
}

/// 省入记录：一笔「省下来的钱」。uuid 关联愿望而非 SwiftData relationship
/// ——与 Transaction.recurringBillUUID / SavingsContribution.planUUID 同风格，轻量迁移安全；
/// 删除愿望时由 WishStore 级联清理（孤儿防护同 SavingsPlans）。
@Model
final class WishDeposit {
    @Attribute(.unique) var uuid: UUID
    var wishUUID: UUID
    /// 省入金额（分，恒为正；入口走 WishMath.isValidDeposit）。
    var amountCents: Int64
    /// 省入日期（当下动作，不提供回填日期）。
    var depositedAt: Date
    /// 可选备注，如「没喝奶茶」。
    var note: String?
    var createdAt: Date

    init(id: UUID = UUID(), wishUUID: UUID, amountCents: Int64,
         depositedAt: Date, note: String? = nil) {
        self.uuid = id
        self.wishUUID = wishUUID
        self.amountCents = amountCents
        self.depositedAt = depositedAt
        self.note = note
        self.createdAt = Date()
    }
}

/// 愿望数据的增删查口径（UI 层直接用 @Query 拉全量后按 wishUUID 分组；
/// 这里只放有副作用或跨模型级联的操作，保持视图薄）。
enum WishStore {

    /// 某愿望的省入记录（新→旧）。
    static func deposits(of wishID: UUID, context: ModelContext) -> [WishDeposit] {
        let descriptor = FetchDescriptor<WishDeposit>(
            predicate: #Predicate { $0.wishUUID == wishID },
            sortBy: [SortDescriptor(\.depositedAt, order: .reverse),
                     SortDescriptor(\.createdAt, order: .reverse)])
        return (try? context.fetch(descriptor)) ?? []
    }

    /// 愿望进度汇总（唯一可信口径 = WishMath）。
    static func summary(of wish: Wish, deposits: [WishDeposit]) -> WishMath.Summary {
        WishMath.summary(targetCents: wish.targetCents,
                         deposits: deposits.map(\.amountCents))
    }

    /// 未归档愿望数（创建上限口径）。
    static func nonArchivedCount(context: ModelContext) -> Int {
        (try? context.fetchCount(FetchDescriptor<Wish>(
            predicate: #Predicate { $0.archivedAt == nil }))) ?? 0
    }

    /// 删除愿望并级联删光省入记录（UI 侧必须先弹确认并说明会删 N 条记录）。
    static func deleteWish(_ wish: Wish, context: ModelContext) {
        let id = wish.uuid
        let descriptor = FetchDescriptor<WishDeposit>(
            predicate: #Predicate { $0.wishUUID == id })
        for deposit in (try? context.fetch(descriptor)) ?? [] {
            context.delete(deposit)
        }
        context.delete(wish)
    }
}
