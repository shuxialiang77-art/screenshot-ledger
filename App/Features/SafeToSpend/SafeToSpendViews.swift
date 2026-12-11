import SwiftUI
import SwiftData
import LedgerCore

/// 发薪日存储键（@AppStorage）：0 = 未设置（安全可花功能整体隐藏），1…31 = 每月 N 号（小月钳制到月末）。
enum PaydaySetting {
    static let defaultsKey = "paydayOfMonth"
}

/// Stage 44 安全可花的装配层：SwiftData 模型 → LedgerCore 纯函数输入。
/// 首页卡 / 预算页区块 / 明细展开页共用同一口径，数字绝不各算各的。
enum SafeToSpendSupport {

    /// 周期区间文案（"12月10日–1月9日"，跨年自动带年）。
    static func cycleRangeText(_ summary: SafeToSpend.Summary) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日"
        let start = formatter.string(from: summary.cycleStart)
        let endText: String
        if calendarYear(summary.cycleStart) != calendarYear(summary.cycleEnd) {
            formatter.dateFormat = "yyyy年M月d日"
            endText = formatter.string(from: summary.cycleEnd)
        } else {
            endText = formatter.string(from: summary.cycleEnd)
        }
        return "\(start)–\(endText)"
    }

    private static func calendarYear(_ date: Date) -> Int {
        Calendar.current.dateComponents([.year], from: date).year ?? 0
    }

    /// 汇总入口。payDay 未设置（0/越界）返回 nil → 调用方按「未设置」隐藏功能或给引导。
    static func summary(transactions: [Transaction], bills: [RecurringBill],
                        payDay: Int, now: Date = Date(),
                        calendar: Calendar = .current) -> SafeToSpend.Summary? {
        guard (1...31).contains(payDay) else { return nil }
        var recorded = Set<SafeToSpend.RecordedOccurrence>()
        for txn in transactions {
            if let billUUID = txn.recurringBillUUID, let key = txn.recurringOccurrenceKey {
                recorded.insert(SafeToSpend.RecordedOccurrence(billID: billUUID, dayKey: key))
            }
        }
        let activeBills = bills.filter { $0.status == .active }
        for bill in activeBills {
            for key in bill.skippedKeys ?? [] {
                recorded.insert(SafeToSpend.RecordedOccurrence(billID: bill.uuid, dayKey: key))
            }
        }
        return SafeToSpend.summary(entries: transactions.map(\.ledgerEntry),
                                   bills: activeBills.map(\.safeToSpendTemplate),
                                   recordedKeys: recorded,
                                   payDay: payDay, now: now, calendar: calendar)
    }
}

private extension RecurringBill {
    /// 引擎用的纯值投影（active 语义由调用方过滤，这里只做形状转换）。
    var safeToSpendTemplate: SafeToSpend.BillTemplate {
        SafeToSpend.BillTemplate(id: uuid, name: name, amountCents: amountCents,
                                 rule: rule, startDate: startDate, endDate: endDate,
                                 effectiveFrom: effectiveFrom)
    }
}

// MARK: - 首页 / 预算页共用的摘要内容

/// 安全可花卡内容（数字 + 周期区间 + 剩余天数 + 口径摘要一行）。
/// 只做展示不自带卡片底色/导航——首页包 `.themeCard()`，预算页包 `.themeListRow()`，
/// 保证两个入口视觉各归其位而数字同源。
struct SafeToSpendSummaryView: View {
    @Environment(\.appTheme) private var theme
    let summary: SafeToSpend.Summary

    var body: some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            HStack(spacing: DS.s2) {
                Text("安全可花")
                    .font(.footnote.weight(.semibold))
                Spacer()
                Text("\(SafeToSpendSupport.cycleRangeText(summary)) · 剩 \(summary.daysLeft) 天")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(MoneyFormatter.string(cents: summary.safeToSpendCents))
                .font(.title2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(summary.safeToSpendCents < 0 ? theme.palette.overspend : .primary)
                .accessibilityLabel("本周期安全可花 \(MoneyFormatter.digits(cents: summary.safeToSpendCents)) 元，剩 \(summary.daysLeft) 天")
            Text(formulaText)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if summary.bypassIncomeCents > 0 {
                Label("另有额外进账 \(MoneyFormatter.string(cents: summary.bypassIncomeCents)) 未计入",
                      systemImage: "tray.full")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(theme.palette.accentOchre)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    /// 口径摘要一行：收入 X − 已花 Y − 预留 Z（透支时负号自然出现，不粉饰）。
    private var formulaText: String {
        var parts = ["收入 \(MoneyFormatter.string(cents: summary.incomeCents))",
                     "已花 \(MoneyFormatter.string(cents: summary.spentCents))"]
        if summary.reservedCents > 0 {
            parts.append("预留 \(MoneyFormatter.string(cents: summary.reservedCents))")
        }
        return parts.joined(separator: " − ")
    }
}

/// 首页的安全可花卡（themeCard 底 + 整卡进明细展开页）。
/// [坑] themeCard 只画底色不提供内边距，且画在 NavigationLink **外层**时不渲染
/// （首页 heroCard 的既有模式 = padding + themeCard 都在 label 内容上）——照抄该模式。
struct SafeToSpendCard: View {
    let summary: SafeToSpend.Summary

    var body: some View {
        NavigationLink {
            SafeToSpendDetailView()
        } label: {
            SafeToSpendSummaryView(summary: summary)
                .padding(DS.s4)
                .frame(maxWidth: .infinity)
                .themeCard()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home.safeToSpendCard")
    }
}

// MARK: - 未设置发薪日的引导行

/// 「设置发薪日」引导行（虚线描边，点开选择 sheet）。功能未设置时的唯一露出，
/// 不抢视觉；设置后整行消失、换成安全可花卡。
struct SafeToSpendGuideRow: View {
    @State private var showPicker = false

    var body: some View {
        Button {
            showPicker = true
        } label: {
            HStack(spacing: DS.s2) {
                Image(systemName: "circle.dashed")
                    .font(.subheadline)
                Text("设置发薪日，每天回答「到发薪日还能花多少」")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text("去设置")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
            }
            .padding(.horizontal, DS.s4)
            .padding(.vertical, DS.s3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(
                RoundedRectangle(cornerRadius: DS.corner)
                    .strokeBorder(Color.secondary.opacity(0.35),
                                  style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showPicker) { PaydayPickerSheet() }
        .accessibilityIdentifier("home.safeToSpendGuide")
    }
}

/// 发薪日选择 sheet（首页引导行与设置页共用）。
/// 1…31 直接给全量选项；31 日在小月自动按月末（文案说明，不做「月末」特殊档）。
struct PaydayPickerSheet: View {
    @AppStorage(PaydaySetting.defaultsKey) private var payDay = 0
    @Environment(\.dismiss) private var dismiss
    @State private var selection: Int

    init() {
        _selection = State(initialValue: UserDefaults.standard.integer(forKey: PaydaySetting.defaultsKey))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: DS.s4) {
                Picker("发薪日", selection: $selection) {
                    Text("未设置").tag(0)
                    ForEach(1...31, id: \.self) { day in
                        Text("每月 \(day) 日").tag(day)
                    }
                }
                .pickerStyle(.wheel)
                Text("按发薪周期计算「安全可花」：从最近一次发薪日到下一次发薪日。31 日在小月自动按月末算。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, DS.s6)
            }
            .navigationTitle("发薪日")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        payDay = selection
                        dismiss()
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    }
                }
            }
        }
        .presentationDetents([.height(360)])
    }
}

// MARK: - 明细展开页（为什么是这个数）

/// 「安全可花」明细页：主公式逐项展开（透明性第一设计原则）+ 进账明细逐笔「计入可花」开关。
struct SafeToSpendDetailView: View {
    @Environment(\.appTheme) private var theme
    @Query(sort: \Transaction.transactionDate, order: .reverse) private var transactions: [Transaction]
    @Query private var recurringBills: [RecurringBill]
    @AppStorage(PaydaySetting.defaultsKey) private var payDay = 0
    @Environment(\.modelContext) private var context
    /// 英雄数字随动态字体缩放（与首页英雄卡同机制）。
    @ScaledMetric(relativeTo: .largeTitle) private var heroSize = 40

    private var summary: SafeToSpend.Summary? {
        SafeToSpendSupport.summary(transactions: transactions, bills: recurringBills, payDay: payDay)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.s4) {
                if let summary {
                    heroCard(summary)
                    breakdownCard(summary)
                    incomesCard(summary)
                    if summary.safeToSpendCents < 0 {
                        overdraftCard(summary)
                    }
                    Text("可花 = 主线收入 − 周期已花 − 未来固定预留。大额支出不进预算考核，但钱确实花了，照扣不误；奖金、报销等额外进账默认不计入，可在上面逐笔打开。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, DS.s1)
                } else {
                    VStack(spacing: DS.s3) {
                        Image(systemName: "calendar.badge.clock")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("先在 设置 → 记账 → 发薪日 里设置发薪日，这里才会出现「安全可花」。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(DS.s6)
                    .themeCard()
                }
            }
            .padding(.horizontal, DS.s4)
            .padding(.top, DS.s2)
            .padding(.bottom, DS.s6)
        }
        .background { ThemePageBackground() }
        .navigationTitle("安全可花")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: 英雄区

    private func heroCard(_ summary: SafeToSpend.Summary) -> some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            Text("本周期可花（\(SafeToSpendSupport.cycleRangeText(summary))）")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(MoneyFormatter.string(cents: summary.safeToSpendCents))
                .font(.system(size: heroSize, weight: .bold, design: theme.heroDesign))
                .monospacedDigit()
                .foregroundStyle(summary.safeToSpendCents < 0 ? theme.palette.overspend : .primary)
                .contentTransition(.numericText())
                .animation(.snappy, value: summary.safeToSpendCents)
                .accessibilityLabel("本周期安全可花 \(MoneyFormatter.digits(cents: summary.safeToSpendCents)) 元")
            Text("发薪日每月 \(payDay) 日 · 剩 \(summary.daysLeft) 天（含今天）")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.s5)
        .themeCard()
    }

    // MARK: 为什么是这个数（逐项展开）

    private func breakdownCard(_ summary: SafeToSpend.Summary) -> some View {
        VStack(alignment: .leading, spacing: DS.s2) {
            Text("为什么是这个数")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            breakdownRow(symbol: "plus.circle.fill", symbolColor: theme.palette.income,
                         title: "主线收入", caption: incomeCaption(summary),
                         amount: MoneyFormatter.signed(cents: summary.incomeCents),
                         amountColor: theme.palette.income)
            breakdownRow(symbol: "minus.circle", symbolColor: .secondary,
                         title: "周期已花",
                         caption: expenseCaption(summary),
                         amount: MoneyFormatter.signed(cents: -summary.spentCents),
                         amountColor: .primary)
            if summary.bigTicketCents != 0 {
                breakdownRow(symbol: "scale.3d", symbolColor: .secondary,
                             title: "其中大额",
                             caption: "标记不进预算，钱确实花了",
                             amount: MoneyFormatter.signed(cents: -summary.bigTicketCents),
                             amountColor: .primary)
            }
            if summary.reservedCents != 0 {
                breakdownRow(symbol: "calendar.badge.exclamationmark", symbolColor: .secondary,
                             title: "未来固定预留",
                             caption: reservedCaption(summary),
                             amount: MoneyFormatter.signed(cents: -summary.reservedCents),
                             amountColor: .primary)
            }
            Divider()
            HStack {
                Text("本周期可花").font(.subheadline.weight(.bold))
                Spacer()
                Text(MoneyFormatter.string(cents: summary.safeToSpendCents))
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(summary.safeToSpendCents < 0 ? theme.palette.overspend : .primary)
            }
            .accessibilityElement(children: .combine)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.s4)
        .themeCard()
    }

    private func breakdownRow(symbol: String, symbolColor: Color, title: String,
                              caption: String, amount: String, amountColor: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.s2) {
            Image(systemName: symbol)
                .font(.footnote)
                .foregroundStyle(symbolColor)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.medium))
                Text(caption).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: DS.s2)
            Text(amount)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(amountColor)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }

    /// 主线收入的解释行：单笔给「分类 · 日期」，多笔给笔数。
    private func incomeCaption(_ summary: SafeToSpend.Summary) -> String {
        let included = summary.incomes.filter { $0.included }
        guard !included.isEmpty else { return "本周期暂无主线收入" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日"
        if included.count == 1, let item = included.first {
            let name = item.categoryName ?? "收入"
            return "\(name)（\(formatter.string(from: item.date))）"
        }
        return "共 \(included.count) 笔（奖金等已打开的也计入）"
    }

    private func expenseCaption(_ summary: SafeToSpend.Summary) -> String {
        if summary.linkedRefundCents > 0 {
            return "\(summary.expenseCount) 笔 · 已扣退款 \(MoneyFormatter.string(cents: summary.linkedRefundCents))"
        }
        return "\(summary.expenseCount) 笔"
    }

    private func reservedCaption(_ summary: SafeToSpend.Summary) -> String {
        let parts = summary.reservedItems.prefix(3).map { item -> String in
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "zh_CN")
            formatter.dateFormat = "M月d日"
            let name = item.name ?? "账单"
            return "\(name) \(MoneyFormatter.string(cents: item.amountCents))（\(formatter.string(from: item.date))）"
        }
        let rest = summary.reservedItems.count - parts.count
        return parts.joined(separator: " · ") + (rest > 0 ? " 等 \(summary.reservedItems.count) 项" : "")
    }

    // MARK: 进账明细（逐笔「计入可花」开关）

    private func incomesCard(_ summary: SafeToSpend.Summary) -> some View {
        VStack(alignment: .leading, spacing: DS.s2) {
            HStack(spacing: DS.s2) {
                Text("进账明细")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if summary.bypassIncomeCents > 0 {
                    Text("额外进账 \(MoneyFormatter.string(cents: summary.bypassIncomeCents)) 未计入")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(theme.palette.accentOchre)
                }
            }
            if summary.incomes.isEmpty {
                Text("本周期还没有记录收入。工资、奖金等收入记进来后，这里逐笔出现，可单笔决定是否计入可花。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(summary.incomes, id: \.id) { item in
                    incomeRow(item)
                }
                Text("工资类收入默认计入可花；其余默认不计入。点右侧标签可手动指定，也可随时改回跟随自动推断。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.s4)
        .themeCard()
    }

    private func incomeRow(_ item: SafeToSpend.IncomeItem) -> some View {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日"
        return HStack(spacing: DS.s2) {
            VStack(alignment: .leading, spacing: 1) {
                Text(item.categoryName ?? "收入")
                    .font(.subheadline.weight(.medium))
                Text("\(formatter.string(from: item.date)) · \(stateCaption(item))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: DS.s2)
            Text(MoneyFormatter.signed(cents: item.amountCents))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(theme.palette.income)
            // B13（2026-12-11 交互审查）：旧 Toggle 两态一旦手动拨动就回不去自动推断，
            // 「已手动旁路」也是生造词。改三态 Menu：「跟随自动推断」写回 nil 恢复推断。
            Menu {
                Button {
                    setIncomeState(item, to: nil)
                } label: {
                    Label("跟随自动推断", systemImage: item.inferred ? "checkmark" : "wand.and.stars")
                }
                Button {
                    setIncomeState(item, to: true)
                } label: {
                    Label("计入本期生活费", systemImage: !item.inferred && item.included ? "checkmark" : "checkmark.circle")
                }
                Button {
                    setIncomeState(item, to: false)
                } label: {
                    Label("不计入", systemImage: !item.inferred && !item.included ? "checkmark" : "xmark.circle")
                }
            } label: {
                HStack(spacing: 4) {
                    Text(menuStateLabel(item))
                        .font(.footnote.weight(.medium))
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                }
                .foregroundStyle(item.inferred ? Color.secondary : theme.palette.brand)
                .padding(.horizontal, DS.s2)
                .padding(.vertical, 6)
                .background(Color(.tertiarySystemFill), in: Capsule())
            }
            .accessibilityLabel("\(item.categoryName ?? "收入")是否计入可花，当前\(stateCaption(item))")
            .accessibilityIdentifier("sts.income.menu")
        }
        .padding(.vertical, DS.s1)
        .accessibilityElement(children: .contain)
    }

    /// 三态状态词（B13：废弃「已手动旁路」这类工程术语，全部平实中文）。
    private func stateCaption(_ item: SafeToSpend.IncomeItem) -> String {
        if item.inferred {
            return item.included ? "自动推断·计入" : "自动推断·不计入"
        }
        return item.included ? "手动设为计入" : "手动设为不计入"
    }

    private func menuStateLabel(_ item: SafeToSpend.IncomeItem) -> String {
        item.inferred ? "自动" : (item.included ? "计入" : "不计入")
    }

    /// 三态写入：nil = 恢复自动推断，true/false = 手动标记；立即保存并刷新汇总。
    private func setIncomeState(_ item: SafeToSpend.IncomeItem, to newValue: Bool?) {
        guard let txn = transactions.first(where: { $0.uuid == item.id }) else { return }
        txn.includeInSafeToSpend = newValue
        txn.updatedAt = Date()
        try? context.save()
        UISelectionFeedbackGenerator().selectionChanged()
    }

    // MARK: 透支提示（负数红色直说不粉饰）

    private func overdraftCard(_ summary: SafeToSpend.Summary) -> some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            Label("本周期已透支 \(MoneyFormatter.string(cents: -summary.safeToSpendCents))",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.palette.overspend)
            Text("周期内支出已超过主线收入与预留合计。数字如实为负、不做粉饰；非必要支出建议等下个周期。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.s4)
        .themeCard()
        .accessibilityIdentifier("safeToSpend.overdraftCard")
    }
}
