import SwiftUI
import SwiftData
import LedgerCore

/// 首页滑动区的三个固定页签（Stage 30）：数量不随专项多少而变。
enum HomeTabPage: String, CaseIterable, Identifiable {
    case daily
    case special
    case wish

    var id: String { rawValue }

    var title: String {
        switch self {
        case .daily: return LedgerStore.Collections.dailyName
        case .special: return "专项"
        case .wish: return "愿望清单"
        }
    }

    /// 循环的下一页 / 上一页（VoiceOver 自定义操作用）。
    var next: HomeTabPage {
        let all = Self.allCases
        let index = all.firstIndex(of: self) ?? 0
        return all[(index + 1) % all.count]
    }

    var previous: HomeTabPage {
        let all = Self.allCases
        let index = all.firstIndex(of: self) ?? 0
        return all[(index + all.count - 1) % all.count]
    }

    var ordinal: Int {
        (Self.allCases.firstIndex(of: self) ?? 0) + 1
    }
}

/// 专项相关的展示文案（金额一律走 MoneyFormatter，错误与结果一律用户可读中文）。
enum CollectionDisplay {

    static func statusText(_ status: CollectionMath.Status) -> String {
        switch status {
        case .upcoming: return "未开始"
        case .ongoing: return "进行中"
        case .ended: return "已结束"
        }
    }

    /// 状态色：进行中 = 主题强调黄；未开始 = 正文色；已结束 = 次要文字（不只靠颜色，文字本身已说明）。
    static func statusColor(_ status: CollectionMath.Status, theme: ThemeContext) -> Color {
        switch status {
        case .ongoing: return theme.palette.accentOchre
        case .upcoming: return .primary
        case .ended: return .secondary
        }
    }

    static func message(for issue: CollectionMath.InputIssue) -> String {
        switch issue {
        case .emptyName: return "先给这次专项起个名字"
        case .nameTooLong: return "名字最多 \(CollectionMath.maxNameLength) 个字"
        case .noteTooLong: return "备注最多 \(CollectionMath.maxNoteLength) 个字"
        case .invalidBudget: return "预算要在 ¥0.01 – ¥\(MoneyFormatter.digits(cents: CollectionMath.maxBudgetCents)) 之间"
        case .endBeforeStart: return "结束日期不能早于开始日期"
        }
    }

    /// 归类结果的中文反馈。nil = 没有任何账目发生变化（无需提示）。
    static func message(for outcome: CollectionAssignOutcome, targetName: String?) -> String? {
        switch outcome {
        case .saved(let moved, let skipped):
            let skippedPart = skipped > 0 ? "，跳过 \(skipped) 笔（收入、转账或不计入统计的账目不能归类）" : ""
            return moved > 0 ? "已把 \(moved) 笔移到\(targetName ?? LedgerStore.Collections.dailyName)\(skippedPart)" : nil
        case .collectionMissing:
            return "这个专项已被删除，请重新选择"
        case .saveFailed:
            return "保存失败，数据已还原，请重试"
        }
    }

    /// 账目所属集合的显示名（nil = 日常）。
    static func name(of id: UUID?, in collections: [SpendingCollection]) -> String {
        guard let id else { return LedgerStore.Collections.dailyName }
        return collections.first { $0.uuid == id }?.name ?? "未知专项"
    }
}

/// 专项图标：圆角方 + 15% 底色，与 CategoryIcon 同款；默认主题强调黄，日常开销用品牌色。
struct CollectionIcon: View {
    let symbol: String
    var size: CGFloat = 28
    var color: Color?

    @Environment(\.appTheme) private var theme

    var body: some View {
        let tint = color ?? theme.palette.accentOchre
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.15),
                        in: RoundedRectangle(cornerRadius: DS.cornerS, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// 首页卡片里的紧凑账目行（跨天展示，所以副标题带日期）：图标 + 商户/分类 + 分类 · 账户 · 时间 + 金额。
struct CollectionTxnRow: View {
    let transaction: Transaction

    private var title: String {
        transaction.merchant ?? transaction.categoryName ?? "未分类"
    }

    private var subtitle: String {
        var parts: [String] = []
        if let category = transaction.categoryName, category != title { parts.append(category) }
        if let account = transaction.accountName {
            parts.append(account)
        } else if transaction.source != .manual {
            parts.append(TxnDisplay.platform(transaction.platform))
        }
        parts.append(TxnDisplay.dayTitle(for: transaction.transactionDate))
        return parts.joined(separator: " · ")
    }

    var body: some View {
        NavigationLink {
            TransactionDetailView(transaction: transaction)
        } label: {
            HStack(spacing: DS.s3) {
                CategoryIcon(categoryName: transaction.categoryName, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                Spacer(minLength: DS.s2)
                AmountText(cents: transaction.amountCents, type: .expense,
                           font: .subheadline.weight(.semibold))
            }
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("collection.txn.row")
    }
}
