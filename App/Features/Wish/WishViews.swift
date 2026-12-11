import SwiftUI
import SwiftData
import LedgerCore

/// 单个愿望行（账本条目样式）：符号 + 名称 + 达成徽标 / 细进度线 + 已省·还差。
/// 内容整体是一个「打开详情」按钮（合并朗读）；行尾「+」是独立可达的快速省入入口。
struct WishRowView: View {
    let wish: Wish
    let summary: WishMath.Summary
    var onQuickDeposit: (() -> Void)? = nil
    var onOpen: (() -> Void)? = nil

    @Environment(\.appTheme) private var theme

    var body: some View {
        HStack(alignment: .center, spacing: DS.s3) {
            Button(action: { onOpen?() }) {
                content
            }
            .buttonStyle(.plain)
            // 标识符只挂可点元素自身（不挂容器）：内部快速存入按钮保持独立可达
            .accessibilityLabel(rowAccessibilityLabel)
            .accessibilityHint("双击查看详情与省入记录")
            .accessibilityIdentifier("wish.row")

            if let onQuickDeposit {
                Button {
                    onQuickDeposit()
                } label: {
                    Image(systemName: "plus.circle")
                        .font(.title3)
                        .foregroundStyle(theme.palette.brand)
                        .frame(minWidth: 32, minHeight: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("wish.deposit.quick")
                .accessibilityLabel("给\(wish.name)记一笔省入")
            }
        }
        .padding(.vertical, DS.s2)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: DS.s2) {
                    Image(systemName: wish.displaySymbol)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(summary.isAchieved ? theme.palette.accentGreen
                                                            : theme.palette.accentOchre)
                        .accessibilityHidden(true)
                    Text(wish.name)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                    if summary.isAchieved {
                        Label("已达成", systemImage: "checkmark.seal.fill")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(theme.palette.accentGreen)
                            .labelStyle(.titleAndIcon)
                    } else if isOverdue {
                        // C12（2026-12-11 交互审查）：期限已过未攒够原来看不出任何逾期状态，
                        // 与「没设期限」无从区分；不只靠颜色，徽标带文字。
                        Label("已逾期", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(theme.palette.accentRed)
                            .labelStyle(.titleAndIcon)
                    }
                    Spacer(minLength: 0)
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(theme.palette.border.opacity(0.25))
                        Capsule()
                            .fill(summary.isAchieved ? theme.palette.accentGreen
                                                     : theme.palette.brand)
                            .frame(width: max(0, geo.size.width * summary.progress))
                    }
                }
                .frame(height: 6)
                .animation(.spring(duration: 0.45), value: summary.progress)
                .accessibilityHidden(true) // 进度已由行标签完整朗读，不只靠颜色

                HStack(alignment: .firstTextBaseline) {
                    Text("已省 \(MoneyFormatter.string(cents: summary.depositedCents)) / \(MoneyFormatter.string(cents: summary.targetCents))")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Spacer(minLength: DS.s2)
                    if summary.isAchieved {
                        Text("攒够了")
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(theme.palette.accentGreen)
                    } else {
                        Text("还差 \(MoneyFormatter.string(cents: summary.remainingCents))")
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                    }
                }
                if let pace = dailyPace {
                    Text(pace)
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
            }
    }

    /// C12：期限已过仍未攒够 = 逾期（与「没设期限」区分开）。
    private var isOverdue: Bool {
        guard !summary.isAchieved, let deadline = wish.deadline else { return false }
        let calendar = Calendar.current
        return calendar.startOfDay(for: deadline) < calendar.startOfDay(for: Date())
    }

    private var rowAccessibilityLabel: String {
        if summary.isAchieved {
            return "\(wish.name)，已达成，共攒了 \(MoneyFormatter.digits(cents: summary.depositedCents)) 元"
        }
        var text = "\(wish.name)，已省 \(MoneyFormatter.digits(cents: summary.depositedCents)) 元，目标 \(MoneyFormatter.digits(cents: summary.targetCents)) 元，还差 \(MoneyFormatter.digits(cents: summary.remainingCents)) 元"
        if isOverdue { text += "，已逾期" }
        return text
    }

    /// 设了期限时的节奏提示：「12月18日前 · 每天约省 ¥90」。
    private var dailyPace: String? {
        guard let cents = WishMath.dailyPaceCents(remainingCents: summary.remainingCents,
                                                  deadline: wish.deadline,
                                                  now: Date(), calendar: Calendar.current) else {
            return nil
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.setLocalizedDateFormatFromTemplate("Md")
        let day = formatter.string(from: wish.deadline ?? Date())
        return "\(day)前 · 每天约省 \(MoneyFormatter.string(cents: cents))"
    }
}

extension Wish {
    /// nil = 默认符号；脏数据（空串）也回退默认。
    var displaySymbol: String {
        guard let symbol, !symbol.isEmpty else { return "star.fill" }
        return symbol
    }
}

// MARK: - 已归档愿望

/// 归档清单：恢复或彻底删除（删除带确认，说明会一并删除省入记录）。
struct WishArchivedSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme
    /// 全量愿望（含未归档），内部过滤；避免跨视图再查一次。
    let wishes: [Wish]
    let summaries: [UUID: WishMath.Summary]

    /// 待删除目标（C12：多选删除原来只处理 count == 1，多选时静默无效）。
    @State private var pendingDelete: [Wish]?
    /// 恢复会突破同时进行上限（WishMath.maxWishes）时弹出说明；备份导入不做此限制
    ///（恢复用户自己的备份数据不得静默丢弃，上限只是 App 内主动创建/恢复动作的规则）。
    @State private var showRestoreBlocked = false

    private var archived: [Wish] {
        wishes.filter { $0.archivedAt != nil }
    }

    /// C12：单选点名声、多选报数量。
    private var deleteDialogTitle: String {
        guard let targets = pendingDelete else { return "删除愿望？" }
        return targets.count == 1 ? "删除「\(targets[0].name)」？" : "删除这 \(targets.count) 个已归档愿望？"
    }

    var body: some View {
        NavigationStack {
            Group {
                if archived.isEmpty {
                    ContentUnavailableView("没有已归档的愿望",
                                           systemImage: "archivebox",
                                           description: Text("达成并归档的愿望会收在这里。"))
                        .accessibilityIdentifier("wish.archived.empty")
                } else {
                    List {
                        ForEach(archived) { wish in
                            row(wish)
                        }
                        .onDelete { offsets in
                            // C12：单选/多选都走同一确认——多选原来什么都不发生（坏死交互）。
                            let targets = offsets.map { archived[$0] }
                            if !targets.isEmpty { pendingDelete = targets }
                        }
                    }
                    .themeListScrollBackground()
                }
            }
            .navigationTitle("已归档愿望")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .accessibilityIdentifier("wish.archived.done")
                }
            }
            .confirmationDialog(deleteDialogTitle,
                                isPresented: Binding(get: { pendingDelete != nil },
                                                     set: { if !$0 { pendingDelete = nil } }),
                                titleVisibility: .visible) {
                Button("删除愿望和全部省入记录", role: .destructive) {
                    if let wishes = pendingDelete {
                        for wish in wishes { WishStore.deleteWish(wish, context: context) }
                        try? context.save()
                    }
                    pendingDelete = nil
                }
                Button("取消", role: .cancel) { pendingDelete = nil }
            } message: {
                Text("省入记录一并删除，进度无法找回。")
            }
            .alert("恢复不了", isPresented: $showRestoreBlocked) {
                Button("好的", role: .cancel) {}
                    .accessibilityIdentifier("wish.archived.restore.blocked.ok")
            } message: {
                Text("最多同时进行 \(WishMath.maxWishes) 个愿望，先把其中一个完成或归档，再来恢复它。")
            }
        }
        .themeTabBar()
    }

    private func row(_ wish: Wish) -> some View {
        let summary = summaries[wish.uuid] ?? .init()
        return HStack(spacing: DS.s3) {
            Image(systemName: wish.displaySymbol)
                .foregroundStyle(theme.palette.secondaryText)
            VStack(alignment: .leading, spacing: 2) {
                Text(wish.name).font(.subheadline.weight(.medium))
                Text("已省 \(MoneyFormatter.string(cents: summary.depositedCents)) / \(MoneyFormatter.string(cents: summary.targetCents))")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("恢复") {
                // 与创建入口同一上限口径：未归档满 8 个时拒绝恢复并说明（Arena R1 审查清单项）
                if WishStore.nonArchivedCount(context: context) >= WishMath.maxWishes {
                    showRestoreBlocked = true
                } else {
                    wish.archivedAt = nil
                    wish.updatedAt = Date()
                    try? context.save()
                }
            }
            .font(.footnote.weight(.medium))
            .buttonStyle(.bordered)
            .controlSize(.small)
            .accessibilityIdentifier("wish.archived.restore")
        }
        .themeListRow()
    }
}
