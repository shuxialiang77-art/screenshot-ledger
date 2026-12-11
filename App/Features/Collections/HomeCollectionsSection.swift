import SwiftUI
import SwiftData
import LedgerCore

/// 首页滑动区（Stage 30，设计稿 arena-outputs/mock-2026-11-24-home-collections/ 的 v2）：
/// 固定三个页签「日常开销 / 专项 / 愿望清单」+ 可左右滑的等高卡片。英雄卡不动，
/// 原「最大分类卡」由本模块取代；页签数量不随专项多少而变。
///
/// - 首页同一次刷新只投影、聚合一次：`Data` 由 HomeView 组装后传入，子视图不再各自全量 map。
/// - 常规字号：固定高度，整机一屏；辅助功能字号：不做横向翻页，三块内容纵向依次排列、高度随内容。
struct HomeCollectionsSection: View {

    struct Data {
        var entries: [LedgerEntry] = []
        /// 已按时间新 → 旧排序。
        var transactions: [Transaction] = []
        var collections: [SpendingCollection] = []
        /// 首页当前显示的月份（跟随英雄卡的月份菜单）。
        var year = 0
        var month = 0
        var netExpenseMode = true
        var wishes: [Wish] = []
        var wishSummaries: [UUID: WishMath.Summary] = [:]
        var archivedWishCount = 0
    }

    /// 首页最多列出的专项数；其余在「全部专项」里。
    static let maxHomeRows = 3
    /// 愿望页最多显示的愿望数；其余进「全部愿望」页。
    static let maxWishRows = 3

    let data: Data
    var initialPage: HomeTabPage = .daily
    let onAddWish: () -> Void
    let onOpenArchivedWishes: () -> Void
    let onQuickDeposit: (Wish) -> Void
    let onOpenWish: (Wish) -> Void

    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var page: HomeTabPage
    /// 单槽位 sheet（同一视图链挂多个 sheet 只有最后一个生效）。
    @State private var activeSheet: ActiveSheet?
    @ScaledMetric(relativeTo: .body) private var cardHeight: CGFloat = 342

    private enum ActiveSheet: Identifiable {
        case createCollection
        /// 新建成功后进入该专项的详情页（2026-11-27 起：无论是否填日期，主流程一致；
        /// 详情页有「添加账目」入口。Arena UX 复审建议 B）。
        case detail(SpendingCollection)

        var id: String {
            switch self {
            case .createCollection: return "create"
            case .detail(let collection): return "detail-\(collection.uuid.uuidString)"
            }
        }
    }

    init(data: Data, initialPage: HomeTabPage = .daily,
         onAddWish: @escaping () -> Void,
         onOpenArchivedWishes: @escaping () -> Void,
         onQuickDeposit: @escaping (Wish) -> Void,
         onOpenWish: @escaping (Wish) -> Void) {
        self.data = data
        self.initialPage = initialPage
        self.onAddWish = onAddWish
        self.onOpenArchivedWishes = onOpenArchivedWishes
        self.onQuickDeposit = onQuickDeposit
        self.onOpenWish = onOpenWish
        _page = State(initialValue: initialPage)
    }

    /// 一次刷新内复用的聚合结果（避免在 body 的多个分支里重复扫全量账目）。
    private struct Model {
        var split = LedgerAggregator.collectionMonthSplit(of: [], year: 2000, month: 1)
        var previousSplit = LedgerAggregator.collectionMonthSplit(of: [], year: 2000, month: 1)
        /// 日常开销桶「有支出记录」的自然日数（本期/上期，日均环比口径 2026-12）。
        var dailyActiveDays = 0
        var previousDailyActiveDays = 0
        var dailyTop: [CollectionCategoryAmount] = []
        var dailyRecent: [Transaction] = []
        var visible: [CollectionMath.Record] = []
        var totals = CollectionBreakdown()
        var monthOffsetFromNow = 0
        var monthLabel = "本月"
    }

    private var calendar: Calendar { Calendar.current }

    var body: some View {
        let model = makeModel(now: Date(), calendar: calendar)
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: DS.s4) {
                    card(fixed: false) { dailyPage(model) }
                    card(fixed: false) { specialPage(model) }
                    card(fixed: false) { wishPage }
                }
            } else {
                VStack(alignment: .leading, spacing: DS.s3) {
                    strip
                    TabView(selection: $page) {
                        card(fixed: true) { dailyPage(model) }.tag(HomeTabPage.daily)
                        card(fixed: true) { specialPage(model) }.tag(HomeTabPage.special)
                        card(fixed: true) { wishPage }.tag(HomeTabPage.wish)
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .frame(height: cardHeight)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("集合与愿望，第 \(page.ordinal) 页，共 \(HomeTabPage.allCases.count) 页")
                    .accessibilityAction(named: Text("下一页")) { page = page.next }
                    .accessibilityAction(named: Text("上一页")) { page = page.previous }
                }
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .createCollection:
                NavigationStack {
                    CollectionEditSheet(editing: nil, onSaved: handleCreated)
                }
            case .detail(let collection):
                NavigationStack {
                    CollectionDetailView(collection: collection, showsCloseButton: true)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: page)
    }

    // MARK: - 数据

    private func makeModel(now: Date, calendar: Calendar) -> Model {
        var model = Model()
        let range = LedgerAggregator.monthRange(year: data.year, month: data.month, calendar: calendar)
        model.split = LedgerAggregator.collectionMonthSplit(of: data.entries, year: data.year,
                                                            month: data.month, calendar: calendar)
        let previousDate = calendar.date(byAdding: .month, value: -1, to: range?.start ?? now) ?? now
        let previous = calendar.dateComponents([.year, .month], from: previousDate)
        model.previousSplit = LedgerAggregator.collectionMonthSplit(
            of: data.entries, year: previous.year ?? 0, month: previous.month ?? 0, calendar: calendar)
        model.dailyActiveDays = LedgerAggregator.activeDailyExpenseDayCount(
            of: data.entries, year: data.year, month: data.month, calendar: calendar)
        model.previousDailyActiveDays = LedgerAggregator.activeDailyExpenseDayCount(
            of: data.entries, year: previous.year ?? 0, month: previous.month ?? 0, calendar: calendar)
        model.dailyTop = LedgerAggregator.collectionSummary(of: data.entries, collectionID: nil,
                                                            from: range?.start, to: range?.end,
                                                            calendar: calendar).byCategory
        model.dailyRecent = Array(data.transactions.filter { txn in
            guard txn.type == .expense, !txn.isExcludedFromStats, txn.collectionUUID == nil else { return false }
            guard let range else { return true }
            return txn.transactionDate >= range.start && txn.transactionDate < range.end
        }.prefix(3))
        let nowComponents = calendar.dateComponents([.year, .month], from: now)
        model.monthOffsetFromNow = ((nowComponents.year ?? 0) - data.year) * 12
            + ((nowComponents.month ?? 0) - data.month)
        model.monthLabel = model.monthOffsetFromNow == 0 ? "本月" : "\(data.month)月"
        model.visible = CollectionMath.orderedByTime(data.collections.map(\.record))
            .filter { CollectionMath.isHomeVisible($0) }
        model.totals = LedgerAggregator.collectionBreakdown(of: data.entries)
        // 专项页只列专项行（2026-11-27 用户要求去掉「最近记入」块）。
        // [2026-11-27 真机崩溃根因，留档] 本函数曾有 `model.recentLimit = [5, 3, 1][min(count, 3)]`
        // ——可见专项 ≥3 时下标越界，启动渲染首页即 SIGTRAP、App 无法打开；该字段已随块移除。
        return model
    }

    /// 首页显示月与今天的月份差（0 = 本月，正数 = 过去的月份）。
    private func dailyAmount(_ split: LedgerAggregator.CollectionMonthSplit) -> Int64 {
        data.netExpenseMode ? split.daily.netCents : split.daily.expenseCents
    }

    private func specialAmount(_ split: LedgerAggregator.CollectionMonthSplit) -> Int64 {
        data.netExpenseMode ? split.specialCents : split.specialExpenseCents
    }

    private func dailyShare(_ split: LedgerAggregator.CollectionMonthSplit) -> Double? {
        data.netExpenseMode ? split.dailyShare : split.grossDailyShare
    }

    // MARK: - 页签行

    private var strip: some View {
        HStack(spacing: DS.s2) {
            ForEach(HomeTabPage.allCases) { tab in
                Button {
                    guard tab != page else { return }
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { page = tab }
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    Text(tab.title)
                        .font(.footnote.weight(page == tab ? .semibold : .regular))
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background {
                            Capsule().fill(page == tab ? AnyShapeStyle(theme.palette.brand)
                                                       : AnyShapeStyle(theme.palette.border.opacity(0.18)))
                        }
                        .foregroundStyle(page == tab ? theme.palette.onBrand : Color.primary)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(page == tab ? [.isSelected] : [])
                .accessibilityIdentifier("home.collection.tab.\(tab.rawValue)")
            }
            Spacer(minLength: DS.s2)
            trailingActions
        }
        .frame(height: 32)
    }

    /// 页签行右侧：只放当前页自己的动作（2026-11-27 用户要求：专项页 = 「更多 ›」进全部专项；
    /// 愿望页 = 已归档（如有）+「更多 ›」进全部愿望，新建入口在对应列表页内）。
    @ViewBuilder
    private var trailingActions: some View {
        switch page {
        case .daily:
            EmptyView()
        case .special:
            NavigationLink {
                AllCollectionsView()
            } label: {
                Text("更多 ›")
                    .font(.footnote)
                    .foregroundStyle(theme.palette.brand)
                    .frame(height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("collection.all")
            .accessibilityLabel("更多，全部专项")
        case .wish:
            if data.archivedWishCount > 0 {
                Button {
                    onOpenArchivedWishes()
                } label: {
                    Text("已归档 \(data.archivedWishCount)")
                        .font(.footnote)
                        .monospacedDigit()
                        .frame(height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("wish.archived")
            }
            NavigationLink {
                WishListView(wishes: data.wishes, summaries: data.wishSummaries,
                             onQuickDeposit: onQuickDeposit, onOpen: onOpenWish,
                             onAddWish: onAddWish)
            } label: {
                Text("更多 ›")
                    .font(.footnote)
                    .foregroundStyle(theme.palette.brand)
                    .frame(height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("wish.more")
            .accessibilityLabel("更多，全部愿望")
        }
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }

    private var hairline: some View {
        Divider().opacity(0.5).padding(.vertical, DS.s2)
    }

    private func card<CardContent: View>(fixed: Bool,
                                         @ViewBuilder content: () -> CardContent) -> some View {
        content()
            .frame(maxWidth: .infinity, maxHeight: fixed ? .infinity : nil, alignment: .topLeading)
            .padding(.horizontal, DS.s4)
            .padding(.top, 14)
            .padding(.bottom, DS.s3)
            .themeCard()
            .accessibilityElement(children: .contain)
    }

    // MARK: - 日常开销页

    private func dailyPage(_ model: Model) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            NavigationLink {
                DailyExpensesView(initialMonthOffset: model.monthOffsetFromNow)
            } label: {
                HStack(spacing: DS.s2) {
                    CollectionIcon(symbol: "sun.max.fill", color: theme.palette.brand)
                    Text(LedgerStore.Collections.dailyName)
                        .font(.subheadline.weight(.medium))
                    Spacer(minLength: DS.s2)
                    // 环比只在两期都不是负数时才有意义（退款超过支出时不显示误导性的百分比）；
                    // 口径为「日均环比」（2026-12：总额 ÷ 有支出记录天数，按日常桶自己的天数）。
                    if model.split.daily.netCents >= 0, model.previousSplit.daily.netCents >= 0,
                       data.netExpenseMode {
                        ComparisonChip(change: LedgerAggregator.monthOverMonthDailyAveragePercent(
                            currentTotal: model.split.daily.netCents,
                            currentActiveDays: model.dailyActiveDays,
                            previousTotal: model.previousSplit.daily.netCents,
                            previousActiveDays: model.previousDailyActiveDays),
                            metric: "日均")
                    }
                    chevron
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home.collection.daily.open")

            HStack(alignment: .firstTextBaseline) {
                if model.split.overflowed {
                    // 溢出后饱和值不是真实金额（Arena 复审 P0-2）：如实提示，不展示假数字
                    Text("金额超出计算范围")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(theme.palette.overspend)
                } else {
                    Text(MoneyFormatter.string(cents: dailyAmount(model.split)))
                        .font(.system(size: 28, weight: .bold, design: theme.heroDesign))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .accessibilityLabel("\(model.monthLabel)日常开销 \(MoneyFormatter.digits(cents: dailyAmount(model.split))) 元")
                }
                Spacer()
                Text("\(model.monthLabel) · \(model.split.daily.count) 笔")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.top, DS.s1)

            composition(model)

            if !model.dailyTop.isEmpty {
                categoryLine(Array(model.dailyTop.prefix(3)))
                    .padding(.top, DS.s2)
            }

            hairline

            if model.dailyRecent.isEmpty {
                Text("\(model.monthLabel)还没有日常支出")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
            } else {
                ForEach(model.dailyRecent) { txn in
                    CollectionTxnRow(transaction: txn)
                }
            }

            Spacer(minLength: DS.s2)

            HStack {
                NavigationLink {
                    DailyExpensesView(initialMonthOffset: model.monthOffsetFromNow)
                } label: {
                    Label("查看\(model.monthLabel)全部", systemImage: "list.bullet")
                }
                .accessibilityIdentifier("home.collection.daily.all")
                Spacer()
                NavigationLink {
                    DailyExpensesView(initialMonthOffset: model.monthOffsetFromNow, startsSelecting: true)
                } label: {
                    Text("移到专项 ›")
                }
                .accessibilityIdentifier("home.collection.daily.move")
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(theme.palette.brand)
            .buttonStyle(.plain)
            .frame(height: 28)
        }
    }

    /// 「本月支出 = 日常 + 专项」堆叠条。两期任一为负、合计为 0 或溢出时不伪造比例，只给金额。
    @ViewBuilder
    private func composition(_ model: Model) -> some View {
        let daily = dailyAmount(model.split)
        let special = specialAmount(model.split)
        let total = data.netExpenseMode ? model.split.totalCents : model.split.grossTotalCents
        VStack(spacing: 6) {
            HStack {
                if model.split.overflowed {
                    Text("金额过大，无法统计")
                        .font(.footnote)
                        .foregroundStyle(theme.palette.overspend)
                } else {
                    Text("\(model.monthLabel)\(data.netExpenseMode ? "净支出" : "支出") \(MoneyFormatter.string(cents: total))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Spacer(minLength: DS.s2)
                    if special != 0 {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(theme.palette.accentOchre)
                                .frame(width: 7, height: 7)
                                .accessibilityHidden(true)
                            Text("专项 \(MoneyFormatter.string(cents: special))")
                                .font(.footnote.weight(.medium))
                                .monospacedDigit()
                        }
                    }
                }
            }
            if !model.split.overflowed {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(theme.palette.border.opacity(0.22))
                        if let share = dailyShare(model.split) {
                            HStack(spacing: 0) {
                                Capsule()
                                    .fill(theme.palette.brand)
                                    .frame(width: geo.size.width * share)
                                Capsule()
                                    .fill(theme.palette.accentOchre)
                                    .frame(width: geo.size.width * (1 - share))
                            }
                        }
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 8)
                .accessibilityHidden(true) // 比例已由金额文字完整表达
            }
        }
        .padding(.top, DS.s2)
    }

    private func categoryLine(_ categories: [CollectionCategoryAmount]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(categories.enumerated()), id: \.offset) { index, category in
                if index > 0 {
                    Text(" · ")
                        .foregroundStyle(.tertiary)
                }
                Text(category.name)
                    .foregroundStyle(.secondary)
                Text(" \(MoneyFormatter.string(cents: category.amountCents))")
                    .fontWeight(.medium)
            }
        }
        .font(.footnote)
        .monospacedDigit()
        .lineLimit(1)
    }

    // MARK: - 专项页

    @ViewBuilder
    private func specialPage(_ model: Model) -> some View {
        if model.visible.isEmpty {
            VStack(spacing: DS.s2) {
                Image(systemName: "sparkles")
                    .font(.title2)
                    .foregroundStyle(theme.palette.accentOchre)
                    .accessibilityHidden(true)
                Text("旅行、演出、装修……把一次性的花费单独算，日常就好看了。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("新建专项") { activeSheet = .createCollection }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("collection.empty.add")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(model.visible.prefix(Self.maxHomeRows).enumerated()),
                        id: \.element.id) { index, record in
                    if index > 0 { hairline }
                    NavigationLink {
                        if let target = collection(for: record) {
                            CollectionDetailView(collection: target)
                        }
                    } label: {
                        CollectionHomeRow(record: record,
                                          symbol: collection(for: record)?.displaySymbol
                                              ?? SpendingCollection.defaultSymbol,
                                          totals: model.totals.bucket(record.id),
                                          budgetCents: collection(for: record)?.budgetCents)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("collection.row.\(index)")
                }
                if model.visible.count > Self.maxHomeRows {
                    NavigationLink {
                        AllCollectionsView()
                    } label: {
                        Text("其余 \(model.visible.count - Self.maxHomeRows) 个在全部专项 ›")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(theme.palette.brand)
                            .frame(height: 28)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("collection.home.more")
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func collection(for record: CollectionMath.Record) -> SpendingCollection? {
        data.collections.first { $0.uuid == record.id }
    }

    // MARK: - 愿望清单页（内容与原行式清单一致，只是搬进了滑动区）

    private var wishPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            if data.wishes.isEmpty {
                VStack(spacing: DS.s2) {
                    Image(systemName: "sparkles")
                        .font(.title2)
                        .foregroundStyle(theme.palette.accentOchre)
                        .accessibilityHidden(true)
                    Text("想买的、想做的，立个愿望，把省下的钱一点点记进去。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button {
                        onAddWish()
                    } label: {
                        Text("许下第一个愿望")
                            .font(.subheadline.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("wish.empty.add")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ForEach(Array(data.wishes.prefix(Self.maxWishRows).enumerated()),
                        id: \.element.uuid) { index, wish in
                    if index > 0 { Divider().opacity(0.5) }
                    WishRowView(wish: wish,
                                summary: data.wishSummaries[wish.uuid] ?? .init(),
                                onQuickDeposit: { onQuickDeposit(wish) },
                                onOpen: { onOpenWish(wish) })
                }
                Spacer(minLength: DS.s2)
                if data.wishes.count > Self.maxWishRows {
                    NavigationLink {
                        WishListView(wishes: data.wishes, summaries: data.wishSummaries,
                                     onQuickDeposit: onQuickDeposit, onOpen: onOpenWish,
                                     onAddWish: onAddWish)
                    } label: {
                        Text("查看全部 \(data.wishes.count) 个愿望 ›")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(theme.palette.brand)
                            .frame(height: 28)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("wish.all")
                }
                Text("「省一笔」= 把省下的钱记进愿望，只是目标进度，不动账本。")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .padding(.top, DS.s2)
            }
        }
    }

    // MARK: - 新建后的衔接

    /// 创建成功 → 进入新专项详情页（无论是否填日期，主流程一致；候选挑选从详情页
    /// 「添加账目」进入，不再自动弹出另一个页面。Arena UX 复审 2026-11-27 建议 B）。
    private func handleCreated(_ created: SpendingCollection?) {
        guard let created else { return }
        // 等创建页的收起动画结束再呈现下一张（同帧切换会叠开两张 sheet）
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            activeSheet = .detail(created)
        }
    }
}

/// 首页专项行：图标 + 名称 + 日期 · 状态 / 已花金额 · 笔数 · 预算进度。
struct CollectionHomeRow: View {
    let record: CollectionMath.Record
    let symbol: String
    let totals: CollectionBucketTotals
    let budgetCents: Int64?

    @Environment(\.appTheme) private var theme

    var body: some View {
        let now = Date()
        let status = CollectionMath.status(of: record, now: now, calendar: .current)
        let dateText = CollectionMath.dateText(start: record.startDate, end: record.endDate,
                                               now: now, calendar: .current) ?? "长期"
        let statusText = CollectionDisplay.statusText(status)
        let amount = MoneyFormatter.string(cents: totals.netCents)
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: DS.s2) {
                CollectionIcon(symbol: symbol)
                Text(record.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Spacer(minLength: DS.s2)
                (Text("\(dateText) · ").foregroundStyle(.secondary)
                    + Text(statusText)
                        .fontWeight(status == .ended ? .regular : .semibold)
                        .foregroundStyle(CollectionDisplay.statusColor(status, theme: theme)))
                    .font(.footnote)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            HStack(alignment: .firstTextBaseline, spacing: DS.s1) {
                Text(amount)
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
                // B7（2026-12-11 交互审查）：专项行金额是全时期累计，而隔壁日常卡是所选月——
                // 同屏双时期必须显式标注，否则用户拿月度心智读累计数。
                Text("累计")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("· \(totals.count) 笔")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer(minLength: DS.s2)
                if let budget = budgetCents, budget > 0 {
                    budgetLabel(budget)
                }
            }
            if let budget = budgetCents, budget > 0 {
                let progress = CollectionMath.budgetProgress(spentCents: totals.netCents, budgetCents: budget)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(theme.palette.border.opacity(0.22))
                        Capsule()
                            .fill(totals.netCents > budget ? theme.palette.overspend : theme.palette.accentOchre)
                            .frame(width: geo.size.width * progress)
                    }
                }
                .frame(height: 6)
                .padding(.top, 2)
                .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText(dateText: dateText, statusText: statusText, amount: amount))
    }

    @ViewBuilder
    private func budgetLabel(_ budget: Int64) -> some View {
        let progress = CollectionMath.budgetProgress(spentCents: totals.netCents, budgetCents: budget)
        let overspent = totals.netCents > budget
        HStack(spacing: DS.s1) {
            Text("预算 \(MoneyFormatter.string(cents: budget))")
                .foregroundStyle(.secondary)
            Text(overspent ? "已超 \(MoneyFormatter.string(cents: totals.netCents - budget))"
                           : "已用 \(Int((progress * 100).rounded()))%")
                .fontWeight(.medium)
                .foregroundStyle(overspent ? theme.palette.overspend
                                           : (progress > 0.9 ? Color.orange : Color.primary))
        }
        .font(.footnote)
        .monospacedDigit()
        .lineLimit(1)
    }

    private func accessibilityText(dateText: String, statusText: String, amount: String) -> String {
        var text = "\(record.name)，\(dateText)，\(statusText)，累计已花 \(MoneyFormatter.digits(cents: totals.netCents)) 元，\(totals.count) 笔"
        if let budget = budgetCents, budget > 0 {
            text += "，预算 \(MoneyFormatter.digits(cents: budget)) 元"
        }
        return text
    }
}
