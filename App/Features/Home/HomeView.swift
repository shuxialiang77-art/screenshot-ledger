import SwiftUI
import SwiftData
import LedgerCore

/// 首页（UI 方案 §4.1 + Stage 30）：紧凑头部 + 英雄卡（含预算日均）+ 集合滑动区。
/// 3 秒回答「这个月花了多少、超没超」；滑动区固定三页（日常开销 / 专项 / 愿望清单），
/// 页签数量不随专项多少变化（设计稿 arena-outputs/mock-2026-11-24-home-collections/ v2）。
struct HomeView: View {
    @Query(sort: \Transaction.transactionDate, order: .reverse) private var transactions: [Transaction]
    @Query private var budgets: [Budget]
    @Query(sort: \Wish.createdAt) private var allWishes: [Wish]
    @Query(sort: \WishDeposit.depositedAt, order: .reverse) private var allWishDeposits: [WishDeposit]
    @Query private var collections: [SpendingCollection]
    @Query private var recurringBills: [RecurringBill]
    @Environment(\.modelContext) private var context
    @Environment(\.appTheme) private var theme

    /// 与统计页共享的月份偏移（0 = 本月）。
    @AppStorage("statsMonthOffset") private var monthOffset = 0
    /// 统计口径：扣除关联退款（净支出）。
    @AppStorage("netExpenseMode") private var netExpenseMode = true
    /// 发薪日（Stage 44 安全可花）：0 = 未设置，功能整体隐藏只留引导。
    @AppStorage(PaydaySetting.defaultsKey) private var payDay = 0

    @State private var showScreenshot = false
    @State private var showManual = false
    @State private var showWishCreate = false
    @State private var showWishArchived = false
    @State private var quickDepositWish: Wish?
    @State private var openWish: Wish?
    @ScaledMetric(relativeTo: .largeTitle) private var heroSize = DS.heroAmountBase

    private var calendar: Calendar { Calendar.current }

    init() {
        #if DEBUG
        // 截图审查钩子：-monthOffset 2 = 首页直接落到两个月前（历史月超支横幅审查用，DEBUG-only）。
        // 走进程自身的 UserDefaults 写入（simctl spawn defaults 写全局域会被沙盒容器域遮蔽，实测不生效）。
        if let raw = DemoRoute.value(after: "-monthOffset"),
           let offset = Int(raw), (0...11).contains(offset) {
            UserDefaults.standard.set(offset, forKey: "statsMonthOffset")
        }
        // Stage 44：-payday 0/10 = 强制发薪日（0 = 未设置 → 首页引导行审查；N = 摘要卡审查）。
        if let raw = DemoRoute.value(after: "-payday"),
           let day = Int(raw), (0...31).contains(day) {
            UserDefaults.standard.set(day, forKey: PaydaySetting.defaultsKey)
        }
        #endif
    }

    // MARK: - 数据

    private var targetDate: Date {
        calendar.date(byAdding: .month, value: -monthOffset, to: Date()) ?? Date()
    }

    private var targetComponents: (year: Int, month: Int) {
        let comps = calendar.dateComponents([.year, .month], from: targetDate)
        return (comps.year ?? 2026, comps.month ?? 1)
    }

    private var summary: MonthSummary {
        let target = targetComponents
        return LedgerAggregator.monthSummary(of: transactions.map(\.ledgerEntry),
                                             year: target.year, month: target.month, calendar: calendar)
    }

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

    /// 英雄卡环比（2026-12 用户口径）：按「有支出记录天数」的日均对比，
    /// 不再直接比原始总额——月中才看总额会被天数差放大成虚高百分比。
    /// B5（2026-12-11 交互审查补漏）：分子分母必须跟随大数字的净/毛口径——
    /// 原实现分子恒毛、大数字跟随净/毛开关，同卡主数字与环比 chip 口径相反。
    private var heroDailyAverageChange: Double? {
        let entries = transactions.map(\.ledgerEntry)
        let previous = previousSummary
        // arena 复审（Stage 47）：净模式下退款超过支出会得到负净额，对负数求环比没有意义
        // （日常卡同款防护：netCents >= 0 才显示 chip）——直接隐藏。
        guard headlineExpenseCents >= 0 else { return nil }
        return LedgerAggregator.monthOverMonthDailyAveragePercent(
            currentTotal: headlineExpenseCents,
            currentActiveDays: LedgerAggregator.activeExpenseDayCount(
                of: entries, year: targetComponents.year, month: targetComponents.month,
                calendar: calendar),
            previousTotal: netExpenseMode ? previous.netExpenseCents : previous.totalExpenseCents,
            previousActiveDays: LedgerAggregator.activeExpenseDayCount(
                of: entries, year: previous.year, month: previous.month,
                calendar: calendar))
    }

    private var todayExpenseCents: Int64 {
        LedgerAggregator.todayExpenseCents(of: transactions.map(\.ledgerEntry),
                                           now: Date(), calendar: calendar)
    }

    /// 预算按「当前所显月份」取（2026-12 用户要求）：历史月用自己的预算记录，
    /// 该月没有预算时整块隐藏（旧实现拿本月预算减历史月支出，口径错位）。
    private var monthlyBudget: Budget? {
        let key = MonthKey.key(for: targetDate, calendar: calendar)
        return budgets.first { $0.monthKey == key && $0.categoryName == nil }
    }

    /// 预算消耗口径（跟随净支出设置；Stage 43：大额标记支出不参与预算考核，
    /// 英雄数字 headlineExpenseCents 仍走统计口径 monthSummary）。
    private var budgetSpentCents: Int64 {
        let budget = LedgerAggregator.budgetSpending(of: transactions.map(\.ledgerEntry),
                                                     year: targetComponents.year,
                                                     month: targetComponents.month, calendar: calendar)
        return netExpenseMode ? budget.netExpenseCents : budget.grossExpenseCents
    }

    /// 英雄数字口径：跟随净支出设置（与预算块、统计页一致）。
    private var headlineExpenseCents: Int64 {
        netExpenseMode ? summary.netExpenseCents : summary.totalExpenseCents
    }

    /// 剩余日均只对进行中的本月有意义（历史月天数已定，没有「还能花多少」）。
    private var dailyAllowanceCents: Int64? {
        guard monthOffset == 0, let budget = monthlyBudget else { return nil }
        return LedgerAggregator.dailySpendAllowanceCents(budgetCents: budget.amountCents,
                                                         spentCents: budgetSpentCents,
                                                         now: Date(), calendar: calendar)
    }

    /// 安全可花汇总（仅当月有意义：历史月没有「到发薪日还能花多少」的问题）。
    private var safeToSpend: SafeToSpend.Summary? {
        guard monthOffset == 0 else { return nil }
        return SafeToSpendSupport.summary(transactions: transactions, bills: recurringBills, payDay: payDay)
    }

    // MARK: - 视图

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.s4) {
                    headerRow
                    heroCard
                    safeToSpendBlock
                    if transactions.isEmpty {
                        emptyCTA
                    }
                    HomeCollectionsSection(data: collectionsData,
                                           initialPage: debugInitialPage,
                                           onAddWish: { showWishCreate = true },
                                           onOpenArchivedWishes: { showWishArchived = true },
                                           onQuickDeposit: { quickDepositWish = $0 },
                                           onOpenWish: { openWish = $0 })
                }
                .padding(.horizontal, DS.s4)
                .padding(.top, DS.s1)
                .padding(.bottom, DS.s6)
            }
            .background { ThemePageBackground() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .principal) { EmptyView() } }
            .sheet(isPresented: $showScreenshot) { ScreenshotSheet(onFinished: {}) }
            .sheet(isPresented: $showManual) { NavigationStack { ManualEntryView() } }
            .sheet(isPresented: $showWishCreate) { WishCreateSheet { showWishCreate = false } }
            .sheet(isPresented: $showWishArchived) {
                WishArchivedSheet(wishes: allWishes, summaries: wishSummaries)
            }
            .sheet(item: $quickDepositWish) { wish in
                WishDepositSheet(wish: wish) { quickDepositWish = nil }
            }
            .navigationDestination(item: $openWish) { wish in
                WishDetailView(wish: wish)
            }
            .task {
                // 预算滚月：当月没有预算时自动沿用最近的历史月模板
                LedgerStore.ensureCurrentMonthBudgets(context: context)
            }
            .sensoryFeedback(.selection, trigger: monthOffset)
        }
    }

    /// 紧凑头部：左「9月 ▾」切月，右双动作入口。
    private var headerRow: some View {
        HStack {
            Menu {
                ForEach(0..<12, id: \.self) { offset in
                    Button(monthMenuTitle(offset: offset)) { monthOffset = offset }
                }
            } label: {
                HStack(spacing: DS.s1) {
                    Text("\(String(targetComponents.year))年\(targetComponents.month)月")
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityIdentifier("home.monthMenu")
            Spacer()
            EntryFAB(onScreenshot: { showScreenshot = true },
                     onManual: { showManual = true })
        }
        .padding(.top, DS.s2)
    }

    private func monthMenuTitle(offset: Int) -> String {
        guard offset > 0 else { return "本月" }
        let date = calendar.date(byAdding: .month, value: -offset, to: Date()) ?? Date()
        let comps = calendar.dateComponents([.year, .month], from: date)
        return "\(comps.year ?? 2026)年\(comps.month ?? 1)月"
    }

    // MARK: 英雄卡（本月支出 + 三数 + 预算块）

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: DS.s3) {
            HStack {
                Text(netExpenseMode
                     ? (monthOffset == 0 ? "本月净支出" : "\(targetComponents.month)月净支出")
                     : (monthOffset == 0 ? "本月支出" : "\(targetComponents.month)月支出"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                ComparisonChip(change: heroDailyAverageChange, metric: "日均")
            }
            Text(MoneyFormatter.string(cents: headlineExpenseCents))
                .font(.system(size: heroSize, weight: .bold, design: theme.heroDesign))
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(.snappy, value: headlineExpenseCents)
                .accessibilityLabel("\(monthOffset == 0 ? "本月" : "\(targetComponents.month)月")支出 \(MoneyFormatter.digits(cents: headlineExpenseCents)) 元")

            // P1 三数：竖线分隔的等宽三列
            HStack(spacing: 0) {
                heroMetric("今日", MoneyFormatter.string(cents: todayExpenseCents))
                Divider().frame(height: 26)
                heroMetric("收入", MoneyFormatter.signed(cents: summary.totalIncomeCents),
                           color: summary.totalIncomeCents > 0 ? theme.palette.income : .primary)
                Divider().frame(height: 26)
                heroMetric("结余", MoneyFormatter.signed(cents: summary.balanceCents),
                           color: summary.balanceCents < 0 ? theme.palette.overspend : .primary)
            }

            if let budget = monthlyBudget {
                Divider().opacity(0.5)
                budgetBlock(budget)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.s5)
        .themeCard()
    }

    private func heroMetric(_ caption: String, _ value: String, color: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(caption)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DS.s3)
        .accessibilityElement(children: .combine)
    }

    /// 安全可花块（Stage 44）：已设发薪日 → 摘要卡；未设 → 一行虚线引导（点开选择 sheet）。
    /// 历史月两者皆不出现（「还能花多少」只对进行中的周期有意义）。
    @ViewBuilder
    private var safeToSpendBlock: some View {
        if monthOffset == 0, !transactions.isEmpty {
            if let summary = safeToSpend {
                SafeToSpendCard(summary: summary)
            } else if payDay == 0 {
                SafeToSpendGuideRow()
            }
        }
    }

    /// 预算块：厚条 + 已用 % + 日均还可花（UI 方案 §4.1；>90% 橙、超支红）。
    /// 整块点进「该月预算」页（带月份上下文，2026-12）：超支时页面直接给「花在哪」。
    private func budgetBlock(_ budget: Budget) -> some View {
        NavigationLink {
            BudgetView(monthOffsetFromNow: monthOffset)
        } label: {
            let progress = budget.amountCents > 0 ? Double(budgetSpentCents) / Double(budget.amountCents) : 0
            let remaining = budget.amountCents - budgetSpentCents
            let overspent = remaining < 0
            let warning = !overspent && progress > 0.9
            VStack(alignment: .leading, spacing: DS.s2) {
                HStack(spacing: DS.s2) {
                    Text("预算 \(MoneyFormatter.string(cents: budget.amountCents))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("已用 \(Int((min(progress, 9.99) * 100).rounded()))%")
                        .font(.footnote.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(overspent ? theme.palette.overspend : (warning ? Color.orange : .primary))
                    Spacer()
                    if overspent {
                        Text("已超 \(MoneyFormatter.string(cents: -remaining))")
                            .font(.footnote.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(theme.palette.overspend)
                    } else if progress > 0.9 {
                        Text("快用完了")
                            .font(.footnote)
                            .foregroundStyle(Color.orange)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color(.systemFill))
                        Capsule()
                            .fill(overspent ? theme.palette.overspend : (warning ? Color.orange : theme.palette.brand))
                            .frame(width: max(0, geo.size.width * min(progress, 1)))
                    }
                }
                .frame(height: 8)
                .animation(.spring(duration: 0.5), value: progress)
                if !overspent, let allowance = dailyAllowanceCents {
                    Text("日均还可花 \(MoneyFormatter.string(cents: allowance))")
                        .font(.footnote.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                if overspent {
                    Text("超支了，看看花在哪 →")
                        .font(.footnote)
                        .foregroundStyle(theme.palette.overspend)
                }
            }
            .padding(.top, DS.s1)
        }
        .buttonStyle(.plain)
    }

    // MARK: 集合滑动区（日常 / 专项 / 愿望，Stage 30）

    /// 未归档愿望：进行中在前、已达成在后，各自按创建时间正序（稳定、符合「先许的先攒」直觉）。
    private var displayWishes: [Wish] {
        let active = allWishes.filter { $0.archivedAt == nil }
        return active.filter { wishSummaries[$0.uuid]?.isAchieved != true }
            + active.filter { wishSummaries[$0.uuid]?.isAchieved == true }
    }

    private var archivedWishCount: Int {
        allWishes.filter { $0.archivedAt != nil }.count
    }

    /// uuid → 进度（汇总口径唯一走 WishMath）。
    private var wishSummaries: [UUID: WishMath.Summary] {
        let groups = Dictionary(grouping: allWishDeposits, by: \.wishUUID)
        var result: [UUID: WishMath.Summary] = [:]
        for wish in allWishes {
            result[wish.uuid] = WishMath.summary(
                targetCents: wish.targetCents,
                deposits: (groups[wish.uuid]?.map(\.amountCents)) ?? [])
        }
        return result
    }

    /// DEBUG 截图审查：`-homeTab daily|special|wish` 指定滑动区初始页（Release 恒为日常页）。
    private var debugInitialPage: HomeTabPage {
        #if DEBUG
        switch DemoRoute.value(after: "-homeTab") {
        case "special": return .special
        case "wish": return .wish
        default: return .daily
        }
        #else
        return .daily
        #endif
    }

    /// 滑动区一次刷新只投影、聚合一次（由 HomeView 组装后传入）。
    private var collectionsData: HomeCollectionsSection.Data {
        .init(entries: transactions.map(\.ledgerEntry),
              transactions: transactions,
              collections: collections,
              year: targetComponents.year,
              month: targetComponents.month,
              netExpenseMode: netExpenseMode,
              wishes: displayWishes,
              wishSummaries: wishSummaries,
              archivedWishCount: archivedWishCount)
    }

    // MARK: 空态（UI 方案 §4.6）

    private var emptyCTA: some View {
        VStack(spacing: DS.s4) {
            Text("付款后截一张支付截图，一次确认完成记账。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button {
                showScreenshot = true
            } label: {
                Label("记第一笔", systemImage: "doc.text.viewfinder")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Button {
                showManual = true
            } label: {
                Text("或手动记一笔")
            }
            .font(.subheadline)
        }
        .frame(maxWidth: .infinity)
        .padding(DS.s6)
        .themeCard()
    }
}
