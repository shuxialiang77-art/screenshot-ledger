import Foundation
import SwiftData
import LedgerCore

/// 专项（Stage 30）：用户手建的「一次性的花费集合」——旅行、演出、活动、装修、购置，数量不限。
/// 「日常开销」不建表：没归入任何专项的支出自动算日常（`Transaction.collectionUUID == nil`），
/// 所以旧账目升级后无需补录；一笔支出最多属于一个专项，日常 + 专项 = 支出恒成立。
/// [Engineering Decision] 与 Transaction 用 uuid 关联而非 SwiftData relationship（同 Wish / SavingsContribution），
/// 轻量迁移安全；删除专项时由 LedgerStore.Collections.delete 在同一次保存里解除全部引用，账目回到日常。
/// 新增独立 @Model 对老库无迁移风险（旧库直接多一张表）。
@Model
final class SpendingCollection {
    @Attribute(.unique) var uuid: UUID
    var name: String
    /// SF Symbol 名（创建页白名单内可选；nil = 默认 sparkles）。
    var symbol: String?
    var note: String?
    /// 开始 / 结束日期，两端都含当天；都可选。只用于展示、状态、候选范围与记账默认值，
    /// **不做硬过滤**——改日期不移动已归类的账目（归属是用户确认过的事实）。
    var startDate: Date?
    var endDate: Date?
    /// 预算（分，恒为正；nil = 没填）。
    var budgetCents: Int64?
    /// 首页显示覆盖：nil = 自动（2026-11-27 起与 true 行为一致——日期自动收起已移除）；
    /// true = 显示；false = 从首页收起。UI 已降维为单 Toggle（B8 修复 2026-12-10），
    /// nil 仅存于旧数据、首次拨动时固化为显式值。
    var pinnedToHome: Bool?
    var createdAt: Date
    var updatedAt: Date

    static let defaultSymbol = "sparkles"

    init(id: UUID = UUID(), name: String, symbol: String? = nil, note: String? = nil,
         startDate: Date? = nil, endDate: Date? = nil, budgetCents: Int64? = nil,
         pinnedToHome: Bool? = nil, createdAt: Date = Date()) {
        self.uuid = id
        self.name = name
        self.symbol = symbol
        self.note = note
        self.startDate = startDate
        self.endDate = endDate
        self.budgetCents = budgetCents
        self.pinnedToHome = pinnedToHome
        self.createdAt = createdAt
        self.updatedAt = Date()
    }

    /// 纯逻辑用的只读投影（状态 / 可见性 / 排序 / 默认归属都在 LedgerCore.CollectionMath）。
    var record: CollectionMath.Record {
        CollectionMath.Record(id: uuid, name: name, startDate: startDate, endDate: endDate,
                              createdAt: createdAt, pinnedToHome: pinnedToHome)
    }

    /// nil 或空串（脏数据）回退默认图标。
    var displaySymbol: String {
        guard let symbol, !symbol.isEmpty else { return Self.defaultSymbol }
        return symbol
    }

    /// 图标候选（全部 SF Symbol；AppTests 有存在性验证）。
    static let symbolChoices = [
        "sparkles", "music.note", "ticket", "airplane", "camera.fill", "bag.fill",
        "gift.fill", "gamecontroller.fill", "fork.knife", "house.fill", "paintpalette.fill",
        "smartphone", "star.fill", "heart.fill", "graduationcap.fill", "figure.run",
    ]

    /// 图标的 VoiceOver 名称（与 SF Symbol 名解耦）。
    static func symbolName(_ symbol: String) -> String {
        switch symbol {
        case "sparkles": return "通用"
        case "music.note": return "演出"
        case "ticket": return "门票"
        case "airplane": return "旅行"
        case "camera.fill": return "相机"
        case "bag.fill": return "购物"
        case "gift.fill": return "礼物"
        case "gamecontroller.fill": return "游戏"
        case "fork.knife": return "聚餐"
        case "house.fill": return "居住"
        case "paintpalette.fill": return "装修"
        case "smartphone": return "数码"
        case "star.fill": return "星星"
        case "heart.fill": return "心愿"
        case "graduationcap.fill": return "学习"
        case "figure.run": return "运动"
        default: return "图标"
        }
    }
}

/// 新建 / 编辑专项的草稿：创建页的状态，也是校验与落库的唯一输入。
struct CollectionDraft: Equatable {
    var name = ""
    var symbol: String = SpendingCollection.defaultSymbol
    var note = ""
    var hasStartDate = false
    var startDate = Calendar.current.startOfDay(for: Date())
    var hasEndDate = false
    var endDate = Calendar.current.startOfDay(for: Date())
    var hasBudget = false
    var budgetInput = MoneyInputState()

    /// 传入 = 用已有专项预填（编辑）；nil = 空白草稿。
    init(editing collection: SpendingCollection? = nil, calendar: Calendar = .current) {
        guard let collection else { return }
        name = collection.name
        symbol = collection.displaySymbol
        note = collection.note ?? ""
        if let start = collection.startDate {
            hasStartDate = true
            startDate = calendar.startOfDay(for: start)
        }
        if let end = collection.endDate {
            hasEndDate = true
            endDate = calendar.startOfDay(for: end)
        }
        if let budget = collection.budgetCents {
            hasBudget = true
            budgetInput = MoneyInputState(nonNegativeCents: budget)
        }
    }

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var trimmedNote: String? {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
    /// 落库 / 校验用的日期：统一归到当天 0 点（DatePicker 可能带时刻分量；比较口径一律按自然日）。
    var effectiveStartDate: Date? { hasStartDate ? Calendar.current.startOfDay(for: startDate) : nil }
    var effectiveEndDate: Date? { hasEndDate ? Calendar.current.startOfDay(for: endDate) : nil }
    var effectiveBudgetCents: Int64? { hasBudget ? (budgetInput.cents ?? 0) : nil }

    func issue(calendar: Calendar = .current) -> CollectionMath.InputIssue? {
        CollectionMath.validate(name: name, note: note, budgetCents: effectiveBudgetCents,
                                startDate: effectiveStartDate, endDate: effectiveEndDate,
                                calendar: calendar)
    }
}

/// 批量归类（移到专项 / 移回日常）的结果。只有「不计入统计之外的支出」能归入集合；
/// 收入、转账、关联退款、不计入统计的账目会被跳过并如实计数。
enum CollectionAssignOutcome: Equatable {
    case saved(moved: Int, skipped: Int)
    /// 目标专项在操作期间被删除（sheet 开着时被删）。
    case collectionMissing
    case saveFailed
}
