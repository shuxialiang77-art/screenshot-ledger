import SwiftUI
import SwiftData
import LedgerCore

/// 月预算（spec §32 + 优化点 #2；2026-12 按用户反馈重设计）。
/// 带月份上下文：从首页历史月预算块 / 超支横幅点入时，展示「那个月」的数据，
/// 不再固定显示本月（用户投诉：首页看 10 月超支，点进来却是本月预算）。
/// 页面按顺序回答四件事（参考 another.money / YNAB 的预算页模式）：
/// ① 这个月预算状态如何（状态横幅，超支直说超了多少）→ ② 花在哪（分类排行，
/// 点击进既有分类下钻页）→ ③ 节奏（历史月日均 / 本月剩余日均）→ ④ 怎么调（总预算 + 分类预算）。
/// 滚月策略：历史月即模板，新月自动沿用（LedgerStore.ensureCurrentMonthBudgets）。
struct BudgetView: View {
    /// 显示哪个月：0 = 本月；>0 = 往前推 N 个月（首页历史月语境进入时传入）。
    var monthOffsetFromNow: Int = 0
    /// DEBUG 截图审查：`-budgetSection bottom` 只渲染节奏/设置段（页面长、模拟器不能滚动，分段截图用）。
    /// nil = 全页。Release 恒为 nil。
    var debugSectionsOnly: String? = nil

    @Environment(\.appTheme) private var theme
    @Query private var budgets: [Budget]
    @Query(sort: \Transaction.transactionDate, order: .reverse) private var transactions: [Transaction]
    @Query private var expenseCategories: [Category]
    @Query private var recurringBills: [RecurringBill]
    @Environment(\.modelContext) private var context

    @AppStorage("netExpenseMode") private var netExpenseMode = true
    /// 发薪日（Stage 44）：安全可花区块仅当月且有发薪日时出现。
    @AppStorage(PaydaySetting.defaultsKey) private var payDay = 0

    @State private var budgetText = ""
    @State private var confirmClear = false
    @State private var editingCategoryBudget: String?
    @State private var categoryBudgetText = ""
    @State private var showAddCategoryBudget = false

    private var calendar: Calendar { Calendar.current }

    // MARK: - 月份上下文

    private var targetDate: Date {
        calendar.date(byAdding: .month, value: -monthOffsetFromNow, to: Date()) ?? Date()
    }

    private var isCurrentMonth: Bool { monthOffsetFromNow == 0 }

    private var monthKey: String { MonthKey.key(for: targetDate, calendar: calendar) }

    private var targetComponents: (year: Int, month: Int) {
        let comps = calendar.dateComponents([.year, .month], from: targetDate)
        return (comps.year ?? 2026, comps.month ?? 1)
    }

    /// 文案里的月份名（横幅 / Section 头）：本月说「本月」，历史月说「10月」。
    private var monthLabel: String { isCurrentMonth ? "本月" : "\(targetComponents.month)月" }

    private var monthRangeDates: (start: Date, end: Date)? {
        LedgerAggregator.monthRange(year: targetComponents.year,
                                    month: targetComponents.month, calendar: calendar)
    }

    // MARK: - 数据

    private var monthlyBudget: Budget? {
        budgets.first { $0.monthKey == monthKey && $0.categoryName == nil }
    }

    private var categoryBudgets: [Budget] {
        budgets.filter { $0.monthKey == monthKey && $0.categoryName != nil }
            .sorted { ($0.categoryName ?? "") < ($1.categoryName ?? "") }
    }

    private var summary: MonthSummary {
        LedgerAggregator.monthSummary(of: transactions.map(\.ledgerEntry),
                                      year: targetComponents.year,
                                      month: targetComponents.month,
                                      calendar: calendar)
    }

    /// 上一自然月汇总（历史月「比上月日均」用）。
    private var previousSummary: MonthSummary {
        let monthStart = calendar.date(from: DateComponents(year: targetComponents.year,
                                                            month: targetComponents.month,
                                                            day: 1)) ?? Date()
        let previous = calendar.date(byAdding: .month, value: -1, to: monthStart) ?? Date()
        let comps = calendar.dateComponents([.year, .month], from: previous)
        return LedgerAggregator.monthSummary(of: transactions.map(\.ledgerEntry),
                                             year: comps.year ?? 2026, month: comps.month ?? 1,
                                             calendar: calendar)
    }

    /// 预算考核口径（Stage 43）：大额标记支出不进「已花」与分类预算；
    /// 「花在哪」区块仍走统计口径 summary——大额要如实反映花在哪。
    private var budgetSummary: LedgerAggregator.BudgetSpending {
        LedgerAggregator.budgetSpending(of: transactions.map(\.ledgerEntry),
                                        year: targetComponents.year,
                                        month: targetComponents.month,
                                        calendar: calendar)
    }

    /// 横幅数字口径补充说明：有大额豁免时提醒「已花」不含它们（防「实际」误导）。
    private var budgetExemptSuffix: String {
        budgetSummary.excludedCount > 0
            ? "（另有 \(budgetSummary.excludedCount) 笔大额未计入）" : ""
    }

    /// 预算消耗口径（跟随净支出设置；大额标记账目不参与）。
    private var spentCents: Int64 {
        netExpenseMode ? budgetSummary.netExpenseCents : budgetSummary.grossExpenseCents
    }

    /// 当月各分类的预算口径净支出（含退款抵扣、排除大额标记）。
    private var spentByCategory: [String: Int64] {
        Dictionary(uniqueKeysWithValues: budgetSummary.byCategory.map { ($0.name, $0.amountCents) })
    }

    private var progress: Double {
        guard let budget = monthlyBudget, budget.amountCents > 0 else { return 0 }
        return Double(spentCents) / Double(budget.amountCents)
    }

    /// 预算剩余（nil = 没设预算；负 = 超支）。
    private var remainingCents: Int64? {
        monthlyBudget.map { $0.amountCents - spentCents }
    }

    private var overspent: Bool { (remainingCents ?? 1) < 0 }

    /// 有支出记录的自然日数（日均节奏用，与首页环比同口径）。
    private var activeDays: Int {
        LedgerAggregator.activeExpenseDayCount(of: transactions.map(\.ledgerEntry),
                                               year: targetComponents.year,
                                               month: targetComponents.month, calendar: calendar)
    }

    /// 历史月日均环比（比上月日均 ±x%）。
    private var dailyAverageChange: Double? {
        let entries = transactions.map(\.ledgerEntry)
        let previous = previousSummary
        return LedgerAggregator.monthOverMonthDailyAveragePercent(
            currentTotal: summary.totalExpenseCents,
            currentActiveDays: activeDays,
            previousTotal: previous.totalExpenseCents,
            previousActiveDays: LedgerAggregator.activeExpenseDayCount(
                of: entries, year: previous.year, month: previous.month, calendar: calendar))
    }

    private var daysLeft: Int {
        LedgerAggregator.daysLeftInMonth(now: Date(), calendar: calendar)
    }

    var body: some View {
        let showTop = debugSectionsOnly != "bottom"
        let showBottom = debugSectionsOnly != "top"
        List {
            if showTop {
                safeToSpendSection
                statusBannerSection
                overviewSection
                whereSection
            }
            if showBottom {
                paceSection
                categoryBudgetSection
                totalBudgetSection
            }
        }
        .themeListScrollBackground()
        .background { ThemePageBackground() }
        .navigationTitle(isCurrentMonth ? "预算" : "\(targetComponents.month)月预算")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("清除\(monthLabel)预算？", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("清除", role: .destructive) {
                if let budget = monthlyBudget {
                    context.delete(budget)
                    try? context.save()
                }
            }
        }
        .sheet(item: Binding(
            get: { editingCategoryBudget.map { CategoryBudgetEditor(box: $0) } },
            set: { editingCategoryBudget = $0?.box })) { editor in
            NavigationStack {
                VStack(spacing: DS.s4) {
                    TextField("预算金额（元）", text: $categoryBudgetText)
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.center)
                        .padding(.top, DS.s6)
                    Spacer()
                }
                .navigationTitle("「\(editor.box)」预算")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("取消") { editingCategoryBudget = nil }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("保存") {
                            saveCategoryBudget(named: editor.box)
                            editingCategoryBudget = nil
                        }
                        .fontWeight(.semibold)
                        .disabled(MoneyParser.parse(categoryBudgetText) == nil)
                    }
                }
            }
            .presentationDetents([.height(220)])
        }
        .confirmationDialog("添加分类预算", isPresented: $showAddCategoryBudget, titleVisibility: .visible) {
            ForEach(addableCategories, id: \.self) { name in
                Button(name) {
                    editingCategoryBudget = name
                    categoryBudgetText = ""
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(addableCategories.isEmpty ? "所有分类都已有预算" : "选择要设预算的分类")
        }
        .onAppear {
            LedgerStore.ensureCurrentMonthBudgets(context: context)
            if let budget = monthlyBudget {
                budgetText = MoneyFormatter.digits(cents: budget.amountCents)
            }
        }
    }

    // MARK: 安全可花区块（Stage 44：预算答「月额度还剩多少」，可花答「到发薪日还能花多少」）

    /// 仅当月显示；历史月两个问题都失去意义（天数已定、周期已过）。
    @ViewBuilder
    private var safeToSpendSection: some View {
        if isCurrentMonth {
            if let summary = SafeToSpendSupport.summary(transactions: transactions,
                                                        bills: recurringBills, payDay: payDay) {
                Section {
                    NavigationLink {
                        SafeToSpendDetailView()
                    } label: {
                        SafeToSpendSummaryView(summary: summary)
                    }
                    .themeListRow()
                    .accessibilityIdentifier("budget.safeToSpendRow")
                }
            } else if payDay == 0 {
                Section {
                    SafeToSpendGuideRow()
                        .themeListRow()
                }
            }
        }
    }

    // MARK: 状态横幅（直接回答「这个月预算状态如何」）

    private var statusBannerSection: some View {
        Section {
            banner
                .themeListRow()
                .listRowBackground(bannerTint)
        }
    }

    private var bannerTint: Color {
        if overspent { return theme.palette.overspend.opacity(0.12) }
        if monthlyBudget == nil { return theme.palette.cardBackground }
        if progress > 0.9 { return Color.orange.opacity(0.14) }
        return theme.palette.brand.opacity(0.08)
    }

    @ViewBuilder
    private var banner: some View {
        if let budget = monthlyBudget {
            let remaining = budget.amountCents - spentCents
            if overspent {
                let overshootPercent = budget.amountCents > 0
                    ? Int((Double(-remaining) / Double(budget.amountCents) * 100).rounded()) : 0
                VStack(alignment: .leading, spacing: DS.s1) {
                    Label("\(monthLabel)已超支 \(MoneyFormatter.string(cents: -remaining))（超预算 \(overshootPercent)%）",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.palette.overspend)
                    Text("预算 \(MoneyFormatter.string(cents: budget.amountCents))，\(spentLabel) \(MoneyFormatter.string(cents: spentCents))\(budgetExemptSuffix)。下面按分类看钱花在哪，点任意分类看明细。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            } else if progress > 0.9 {
                VStack(alignment: .leading, spacing: DS.s1) {
                    Label("\(monthLabel)预算快用完了", systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.orange)
                    Text("已用 \(Int((progress * 100).rounded()))%，剩余 \(MoneyFormatter.string(cents: remaining))。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            } else if isCurrentMonth {
                VStack(alignment: .leading, spacing: DS.s1) {
                    Label("本月还剩 \(MoneyFormatter.string(cents: remaining)) 可用",
                          systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                    Text("预算 \(MoneyFormatter.string(cents: budget.amountCents)) 已用 \(Int((progress * 100).rounded()))%。按下面的剩余日均额度花，月底刚好用完。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            } else {
                VStack(alignment: .leading, spacing: DS.s1) {
                    Label("\(monthLabel)支出在预算内", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                    Text("预算 \(MoneyFormatter.string(cents: budget.amountCents))，\(spentLabel) \(MoneyFormatter.string(cents: spentCents))\(budgetExemptSuffix)（已用 \(Int((progress * 100).rounded()))%）。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        } else {
            VStack(alignment: .leading, spacing: DS.s1) {
                Label("\(monthLabel)还没有设置预算", systemImage: "gauge")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("\(monthLabel)\(spentLabel) \(MoneyFormatter.string(cents: spentCents))\(budgetExemptSuffix)。设置预算后，这里会直接显示超支状态。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: 概览（环形 + 三行）

    private var overviewSection: some View {
        Section {
            VStack(spacing: DS.s4) {
                ring
                if let budget = monthlyBudget {
                    LabeledContent("\(monthLabel)预算", value: MoneyFormatter.string(cents: budget.amountCents))
                    LabeledContent("已支出", value: MoneyFormatter.string(cents: spentCents))
                    let remaining = budget.amountCents - spentCents
                    LabeledContent(remaining >= 0 ? "剩余" : "已超支",
                                   value: MoneyFormatter.string(cents: abs(remaining)))
                        .foregroundStyle(remaining >= 0 ? .primary : theme.palette.overspend)
                } else {
                    Text("\(monthLabel)还没有设置预算，先在下方「预算设置」里定一个。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, DS.s4)
            .monospacedDigit()
            .themeListRow()
            if budgetSummary.excludedCount > 0 {
                NavigationLink {
                    BudgetExcludedListView(year: targetComponents.year, month: targetComponents.month,
                                           title: "\(monthLabel)大额支出")
                } label: {
                    Label("另有 \(budgetSummary.excludedCount) 笔大额 \(MoneyFormatter.string(cents: budgetSummary.excludedCents)) 未计入预算",
                          systemImage: "scale.3d")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("budget.excludedHint")
                .themeListRow()
            }
        }
    }

    // MARK: 花在哪（P0：点进来就是为了看这个）

    private var whereSection: some View {
        Section {
            if summary.topExpenseCategories.isEmpty {
                Text("\(monthLabel)还没有支出记录。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .themeListRow()
            } else {
                ForEach(summary.topExpenseCategories, id: \.name) { category in
                    NavigationLink {
                        CategoryDrillDownView(categoryName: category.name,
                                              start: monthRangeDates?.start ?? Date(),
                                              end: monthRangeDates?.end ?? Date(),
                                              title: monthLabel)
                    } label: {
                        whereRow(category)
                    }
                    .buttonStyle(.plain)
                    .themeListRow()
                }
            }
        } header: {
            Text("\(monthLabel)花在哪")
        } footer: {
            if !summary.topExpenseCategories.isEmpty {
                Text("点分类看明细：每日走势、商户 Top、逐笔流水。金额已扣除关联退款。")
            }
        }
    }

    private func whereRow(_ category: CategoryTotal) -> some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            HStack(spacing: DS.s2) {
                CategoryIcon(categoryName: category.name, size: 26)
                Text(category.name).font(.subheadline.weight(.medium))
                Spacer()
                Text(MoneyFormatter.string(cents: category.amountCents))
                    .font(.footnote.weight(.semibold).monospacedDigit())
                Text("占 \(Int((category.share * 100).rounded()))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 40, alignment: .trailing)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(.systemFill))
                    Capsule()
                        .fill(overspent && category.share >= 0.3
                              ? theme.palette.overspend
                              : CategoryStyle.color(named: category.name, kind: .expense))
                        .frame(width: max(0, geo.size.width * category.share))
                }
            }
            .frame(height: 5)
        }
        .padding(.vertical, 2)
    }

    // MARK: 节奏（本月=剩余日均；历史月=日均与有支出天数）

    @ViewBuilder
    private var paceSection: some View {
        let showAllowance = isCurrentMonth && monthlyBudget != nil
        let showPace = activeDays > 0
        if showAllowance || showPace {
            Section {
                if showAllowance, let budget = monthlyBudget {
                    let allowance = LedgerAggregator.dailySpendAllowanceCents(
                        budgetCents: budget.amountCents, spentCents: spentCents,
                        now: Date(), calendar: calendar)
                    HStack {
                        Label("剩余日均", systemImage: "calendar.day.timeline.left")
                        Spacer()
                        if allowance >= 0 {
                            Text("\(MoneyFormatter.string(cents: allowance)) / 天")
                                .fontWeight(.semibold)
                        } else {
                            Text("已超支")
                                .foregroundStyle(theme.palette.overspend)
                                .fontWeight(.semibold)
                        }
                    }
                    .themeListRow()
                    if !overspent {
                        Text("还剩 \(daysLeft) 天（含今天）。按这个额度花，月底刚好用完预算。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .themeListRow()
                    }
                }
                if showPace {
                    HStack {
                        Label("\(monthLabel)日均", systemImage: "chart.line.uptrend.xyaxis")
                        Spacer()
                        Text("\(MoneyFormatter.string(cents: summary.totalExpenseCents / Int64(activeDays))) / 天")
                            .fontWeight(.semibold)
                            .monospacedDigit()
                    }
                    .themeListRow()
                    if let change = dailyAverageChange {
                        HStack {
                            Label("比上月日均", systemImage: change < 0 ? "arrow.down.right" : "arrow.up.right")
                            Spacer()
                            Text("\(change >= 0 ? "+" : "")\(String(format: "%.0f", change))%")
                                .fontWeight(.semibold)
                                .monospacedDigit()
                                .foregroundStyle(change < 0 ? Color.green : Color.orange)
                        }
                        .themeListRow()
                    }
                }
            } header: {
                Text("\(monthLabel)节奏")
            } footer: {
                if showPace {
                    Text("\(monthLabel)共 \(activeDays) 天有支出。日均 = 支出总额 ÷ 有支出记录的天数。")
                }
            }
        }
    }

    // MARK: 分类预算

    private var addableCategories: [String] {
        // B12（2026-12-11 交互审查）：本页 @Query 未带谓词，列出的是全部分类——
        // 给收入/隐藏分类设预算会得到一张永远 ¥0 的死预算卡。只允许真实支出分类。
        let budgeted = Set(categoryBudgets.compactMap(\.categoryName))
        return expenseCategories
            .filter { $0.kind == .expense && !$0.isHidden }
            .map(\.name)
            .filter { !budgeted.contains($0) }
    }

    /// B12：横幅口径词跟随净/毛开关——「同屏必须同口径」。
    private var spentLabel: String { netExpenseMode ? "净支出" : "毛支出" }

    private var categoryBudgetSection: some View {
        Section {
            if categoryBudgets.isEmpty {
                Text("给花钱最多的分类单独设预算，比总预算更能改变行为。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .themeListRow()
            }
            ForEach(categoryBudgets, id: \.uuid) { budget in
                let name = budget.categoryName ?? ""
                let spent = spentByCategory[name] ?? 0
                let ratio = budget.amountCents > 0 ? Double(spent) / Double(budget.amountCents) : 0
                let overspentCategory = spent > budget.amountCents
                VStack(alignment: .leading, spacing: DS.s1) {
                    Button {
                        editingCategoryBudget = name
                        categoryBudgetText = MoneyFormatter.digits(cents: budget.amountCents)
                    } label: {
                        HStack(spacing: DS.s2) {
                            CategoryIcon(categoryName: name, size: 26)
                            Text(name).font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                            Spacer()
                            Text("\(MoneyFormatter.string(cents: spent)) / \(MoneyFormatter.string(cents: budget.amountCents))")
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(overspentCategory ? theme.palette.overspend : .secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color(.systemFill))
                            Capsule()
                                .fill(overspentCategory ? theme.palette.overspend : CategoryStyle.color(named: name, kind: .expense))
                                .frame(width: max(0, geo.size.width * min(ratio, 1)))
                        }
                    }
                    .frame(height: 5)
                }
                .padding(.vertical, 2)
                .themeListRow()
            }
            .onDelete { offsets in
                for index in offsets {
                    if let budget = categoryBudgets[safe: index] {
                        context.delete(budget)
                    }
                }
                try? context.save()
            }

            Button {
                showAddCategoryBudget = true
            } label: {
                Label("添加分类预算", systemImage: "plus")
            }
            .themeListRow()
        } header: {
            Text("分类预算")
        }
    }

    // MARK: 总预算设置（读写「所显月份」的 monthKey）

    private var totalBudgetSection: some View {
        Section {
            TextField("预算金额（元）", text: $budgetText)
                .keyboardType(.decimalPad)
                .themeListRow()
            Button("保存预算") { saveBudget() }
                .disabled(MoneyParser.parse(budgetText) == nil)
                .themeListRow()
            if monthlyBudget != nil {
                Button("清除\(monthLabel)预算", role: .destructive) { confirmClear = true }
                    .themeListRow()
            }
        } header: {
            Text("\(monthLabel)预算设置")
        } footer: {
            if !isCurrentMonth {
                // 年份走 String 插值：Text 直接插 Int 会被千分位格式化成「2,026年」。
                Text("改的是 \(String(targetComponents.year))年\(targetComponents.month)月自己的预算，不影响其他月份。")
            }
        }
    }

    private func saveCategoryBudget(named name: String) {
        guard let cents = MoneyParser.parse(categoryBudgetText), cents > 0 else { return }
        if let existing = budgets.first(where: { $0.monthKey == monthKey && $0.categoryName == name }) {
            existing.amountCents = cents
        } else {
            context.insert(Budget(monthKey: monthKey, amountCents: cents, categoryName: name))
        }
        try? context.save()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    private var ring: some View {
        ZStack {
            Circle()
                .stroke(Color(.secondarySystemFill), lineWidth: 10)
            Circle()
                .trim(from: 0, to: min(progress, 1))
                .stroke(progress > 1 ? theme.palette.overspend : (progress > 0.9 ? Color.orange : theme.palette.brand),
                        style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(duration: 0.5), value: progress)
            Text(progress > 0 ? "\(Int((progress * 100).rounded()))%" : "—")
                .font(.title3.weight(.semibold))
                .monospacedDigit()
        }
        .frame(width: 120, height: 120)
    }

    private func saveBudget() {
        guard let cents = MoneyParser.parse(budgetText), cents > 0 else { return }
        if let budget = monthlyBudget {
            budget.amountCents = cents
        } else {
            context.insert(Budget(monthKey: monthKey, amountCents: cents))
        }
        try? context.save()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

/// Sheet 识别用的小盒子。
private struct CategoryBudgetEditor: Identifiable {
    let box: String
    var id: String { box }
}

/// 预算页「另有 N 笔大额」下钻列表（Stage 43）：当月大额标记支出逐笔展示，
/// 点进既有账目详情可随时撤标。「不计入统计」的账目不在此列（整体排除口径优先）。
struct BudgetExcludedListView: View {
    let year: Int
    let month: Int
    let title: String

    @Query(sort: \Transaction.transactionDate, order: .reverse) private var transactions: [Transaction]

    private var calendar: Calendar { Calendar.current }

    private var excludedTxns: [Transaction] {
        guard let range = LedgerAggregator.monthRange(year: year, month: month, calendar: calendar) else { return [] }
        return transactions.filter {
            $0.type == .expense && $0.isExcludedFromBudget && !$0.isExcludedFromStats
                && $0.transactionDate >= range.start && $0.transactionDate < range.end
        }
    }

    var body: some View {
        List {
            Section {
                if excludedTxns.isEmpty {
                    Text("这个月没有大额标记的支出。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .themeListRow()
                }
                ForEach(excludedTxns) { txn in
                    NavigationLink {
                        TransactionDetailView(transaction: txn)
                    } label: {
                        TransactionRowView(transaction: txn)
                    }
                    .themeListRow()
                }
            } footer: {
                Text("这些支出已豁免预算考核；金额仍计入统计、排行与日历，账户余额照常扣减。点进账目可随时撤回标记。")
            }
        }
        .themeListScrollBackground()
        .background { ThemePageBackground() }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
