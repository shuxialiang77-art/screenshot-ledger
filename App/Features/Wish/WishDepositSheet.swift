import SwiftUI
import SwiftData
import LedgerCore

/// 「省一笔」：把省下的钱记进愿望。只有金额（快捷 chips 预设）+ 可选备注，
/// 完成 = 落一条 WishDeposit；允许超额省入（进度封顶 100%，达成态自动派生）。
struct WishDepositSheet: View {
    let wish: Wish
    var onFinished: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.appTheme) private var theme

    @State private var input = MoneyInputState()
    @State private var note = ""
    @FocusState private var noteFocused: Bool
    @State private var invalidAmount = false
    /// 已保存：收起动画期间再点「完成」不会重复记省入。
    @State private var isSaved = false

    /// 快捷金额（分）。
    private let quickChips: [Int64] = [1_000, 2_000, 5_000, 10_000]

    /// 金额显示：编辑中保留原始形态（"12." / "12.0"），初始 "0" 显示为 "0.00"（与随手记账一致）。
    private var amountDisplayText: String {
        input.rawValue == "0" ? "0.00" : input.rawValue
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: DS.s4) {
                        VStack(spacing: DS.s1) {
                            HStack(spacing: DS.s2) {
                                Image(systemName: wish.displaySymbol)
                                    .foregroundStyle(theme.palette.accentOchre)
                                Text(wish.name)
                                    .font(.headline)
                                    .lineLimit(1)
                            }
                            Text("这次省下了多少？")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        amountDisplay

                        HStack(spacing: DS.s2) {
                            ForEach(quickChips, id: \.self) { cents in
                                Button {
                                    input = MoneyInputState(nonNegativeCents: cents)
                                    // chip 直接写金额：顺带收回备注键盘，让自定义键盘回到可用态。
                                    noteFocused = false
                                } label: {
                                    Text(MoneyFormatter.string(cents: cents))
                                        .font(.footnote.weight(.medium))
                                        .monospacedDigit()
                                        .padding(.horizontal, DS.s3)
                                        .padding(.vertical, 6)
                                        .themeCard(radius: DS.cornerS)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("输入\(MoneyFormatter.digits(cents: cents))元")
                                .accessibilityIdentifier("wish.deposit.chip.\(cents)")
                            }
                            Spacer(minLength: 0)
                        }

                        TextField("备注：比如 没喝奶茶 / 没打车", text: $note)
                            .font(.body)
                            .padding(DS.s2)
                            .themeCard(radius: DS.cornerS)
                            .focused($noteFocused)
                            .submitLabel(.done)
                            .onSubmit { noteFocused = false }
                            .accessibilityIdentifier("wish.deposit.note")

                        if invalidAmount {
                            Label("金额要在 ¥0.01 – ¥999,999.99 之间", systemImage: "exclamationmark.circle")
                                .font(.footnote)
                                .foregroundStyle(theme.palette.overspend)
                        }
                        Text("存的是「省下来的钱」，不产生一笔真实账目，预算和统计不受影响。")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(DS.s4)
                }
                .scrollDismissesKeyboard(.immediately)

                // 备注聚焦（系统键盘弹出）时隐藏自定义键盘：两块键盘同屏互压（用户反馈 Stage 28）。
                if !noteFocused {
                    MoneyKeypadView(input: $input,
                                    canComplete: true,
                                    onComplete: save,
                                    completeIdentifier: "wish.deposit.complete")
                }
            }
            .background { ThemePageBackground() }
            .navigationTitle("记一笔省入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { onFinished() }
                        .accessibilityIdentifier("wish.deposit.cancel")
                }
            }
        }
        .themeTabBar()
    }

    // MARK: - 金额显示

    /// 与随手记账同款 hero 金额（ ManualEntryView.amountDisplay ）：大号 tabular 数字，
    /// 否则自定义键盘输入时用户看不到已输入的值（用户反馈 Stage 28）。
    private var amountDisplay: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.s1) {
            Text("¥")
                .font(theme.amountFont(.title2, weight: .semibold))
                .foregroundStyle(input.isPositive ? theme.palette.primaryText : theme.palette.secondaryText)
            Text(amountDisplayText)
                .font(.system(size: 40, weight: .bold, design: theme.heroDesign))
                .monospacedDigit()
                .foregroundStyle(theme.palette.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityLabel("金额 \(amountDisplayText) 元")
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, DS.s2)
        .accessibilityIdentifier("wish.deposit.amount")
    }

    private func save() {
        guard !isSaved else { return }
        guard let cents = input.cents, WishMath.isValidDeposit(cents) else {
            invalidAmount = true
            return
        }
        invalidAmount = false
        context.insert(WishDeposit(wishUUID: wish.uuid, amountCents: cents,
                                   depositedAt: Date(),
                                   note: note.isEmpty ? nil : note))
        try? context.save()
        isSaved = true
        onFinished()
    }
}
