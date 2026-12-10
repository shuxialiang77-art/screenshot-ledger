import SwiftUI
import SwiftData
import LedgerCore

/// 愿望详情：进度头部 + 省入记录列表（新→旧）+ 编辑/归档/删除。
/// 省入记录单条删除走确认（进度会回退，可能从「已达成」退回进行中）。
struct WishDetailView: View {
    let wish: Wish

    @Environment(\.modelContext) private var context
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var showDepositSheet = false
    @State private var showEditSheet = false
    /// 同一视图链只能挂一个 confirmationDialog（第二个会被第一个吞掉），用枚举区分两路确认。
    @State private var confirmAction: ConfirmKind?

    private enum ConfirmKind: Equatable {
        case deleteWish
        case deleteDeposit(UUID)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.s4) {
                header
                actionRow
                depositsSection
            }
            .padding(.horizontal, DS.s4)
            .padding(.top, DS.s2)
            .padding(.bottom, DS.s6)
        }
        .background { ThemePageBackground() }
        .navigationTitle(wish.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        showEditSheet = true
                    } label: {
                        Label("编辑愿望", systemImage: "pencil")
                    }
                    Button {
                        wish.archivedAt = Date()
                        wish.updatedAt = Date()
                        try? context.save()
                        dismiss()
                    } label: {
                        Label("归档（从首页收起）", systemImage: "archivebox")
                    }
                    Button(role: .destructive) {
                        confirmAction = .deleteWish
                    } label: {
                        Label("删除愿望", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                }
                .accessibilityIdentifier("wish.detail.menu")
            }
        }
        .sheet(isPresented: $showDepositSheet) {
            WishDepositSheet(wish: wish) { showDepositSheet = false }
        }
        .sheet(isPresented: $showEditSheet) {
            WishCreateSheet(editing: wish) { showEditSheet = false }
        }
        .confirmationDialog(confirmTitle,
                            isPresented: Binding(get: { confirmAction != nil },
                                                 set: { if !$0 { confirmAction = nil } }),
                            titleVisibility: .visible) {
            switch confirmAction {
            case .deleteWish:
                Button("删除愿望和 \(deposits.count) 条省入记录", role: .destructive) {
                    WishStore.deleteWish(wish, context: context)
                    try? context.save()
                    dismiss()
                }
            case .deleteDeposit:
                Button("删除记录", role: .destructive) {
                    if let id = confirmDepositID,
                       let deposit = deposits.first(where: { $0.uuid == id }) {
                        context.delete(deposit)
                        try? context.save()
                    }
                }
            case nil:
                EmptyView()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(confirmAction == .deleteWish
                 ? "省入记录一并删除，进度无法找回。"
                 : "删除后进度会回退；如果已达成，会退回进行中。")
        }
    }

    // MARK: 进度头部

    private var summary: WishMath.Summary {
        WishStore.summary(of: wish, deposits: deposits)
    }

    @Query(sort: \WishDeposit.depositedAt, order: .reverse)
    private var allDeposits: [WishDeposit]

    private var deposits: [WishDeposit] {
        allDeposits.filter { $0.wishUUID == wish.uuid }
    }

    private var header: some View {
        let summary = summary
        return VStack(alignment: .leading, spacing: DS.s3) {
            HStack(spacing: DS.s2) {
                Image(systemName: wish.displaySymbol)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(summary.isAchieved ? theme.palette.accentGreen
                                                        : theme.palette.accentOchre)
                Text(summary.isAchieved ? "已达成" : "进行中")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(summary.isAchieved ? theme.palette.accentGreen : .secondary)
                Spacer()
            }
            Text(MoneyFormatter.string(cents: summary.depositedCents))
                .font(.system(.largeTitle, design: theme.amountDesign, weight: .bold))
                .monospacedDigit()
            if summary.isAchieved {
                Text("目标 \(MoneyFormatter.string(cents: summary.targetCents)) 攒够了！可以从右上角菜单把它归档，让清单轻一点。")
                    .font(.footnote)
                    .foregroundStyle(theme.palette.accentGreen)
            } else {
                Text("目标 \(MoneyFormatter.string(cents: summary.targetCents)) · 还差 \(MoneyFormatter.string(cents: summary.remainingCents))")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.palette.border.opacity(0.25))
                    Capsule()
                        .fill(summary.isAchieved ? theme.palette.accentGreen : theme.palette.brand)
                        .frame(width: max(0, geo.size.width * summary.progress))
                }
            }
            .frame(height: 10)
            .animation(.spring(duration: 0.45), value: summary.progress)
            if let pace = WishMath.dailyPaceCents(remainingCents: summary.remainingCents,
                                                  deadline: wish.deadline,
                                                  now: Date(), calendar: Calendar.current),
               let deadline = wish.deadline {
                Text("\(deadlineText(deadline))前 · 每天约省 \(MoneyFormatter.string(cents: pace))")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            if let note = wish.note, !note.isEmpty {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.s5)
        .themeCard()
        .accessibilityElement(children: .combine)
    }

    private var actionRow: some View {
        Button {
            showDepositSheet = true
        } label: {
            Label("记一笔省入", systemImage: "plus.circle.fill")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(ThemePrimaryButtonStyle())
        .controlSize(.large)
        .accessibilityIdentifier("wish.detail.deposit")
    }

    // MARK: 省入记录

    @ViewBuilder
    private var depositsSection: some View {
        VStack(alignment: .leading, spacing: DS.s2) {
            Text("省入记录").font(.headline)
            if deposits.isEmpty {
                Text("还没有省入。少喝一杯奶茶、少打一次车，回来点「记一笔省入」。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, DS.s3)
            } else {
                VStack(spacing: 0) {
                    ForEach(deposits) { deposit in
                        depositRow(deposit)
                        if deposit.uuid != deposits.last?.uuid {
                            Divider().opacity(0.5)
                        }
                    }
                }
                .padding(.horizontal, DS.s4)
                .padding(.vertical, DS.s2)
                .themeCard()
            }
        }
    }

    private func depositRow(_ deposit: WishDeposit) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.s3) {
            VStack(alignment: .leading, spacing: 2) {
                Text(depositDateText(deposit.depositedAt))
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                if let note = deposit.note, !note.isEmpty {
                    Text(note)
                        .font(.footnote)
                        .lineLimit(2)
                }
            }
            // 合并只包左侧文本列：整行合并会让内部删除按钮不可点（容器 a11y 已知坑）
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Text("+\(MoneyFormatter.string(cents: deposit.amountCents))")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(theme.palette.accentGreen)
            Button {
                confirmAction = .deleteDeposit(deposit.uuid)
            } label: {
                Image(systemName: "minus.circle")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("删除\(depositDateText(deposit.depositedAt))的省入记录")
            .accessibilityIdentifier("wish.deposit.delete")
        }
        .padding(.vertical, DS.s2)
    }

    // MARK: 文案

    private var confirmTitle: String {
        if confirmAction == .deleteWish {
            return "删除「\(wish.name)」？"
        }
        return "删除这条省入记录？"
    }

    private var confirmDepositID: UUID? {
        if case .deleteDeposit(let id) = confirmAction { return id }
        return nil
    }

    private func deadlineText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.setLocalizedDateFormatFromTemplate("Md")
        return formatter.string(from: date)
    }

    private func depositDateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.setLocalizedDateFormatFromTemplate("yyyyMd")
        return formatter.string(from: date)
    }
}
