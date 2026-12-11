import SwiftUI
import SwiftData
import UIKit
import LedgerCore

/// 收支（Stage 19 三段合并 → 主计划轮两段重排）：
/// 顶部「明细 ｜ 图表」两段；原「日历」并入明细——月头可展开月历（点某日只看该日、长按补记），
/// 并给出工作日/周末日均与单日峰值的消费节律。职责边界：
/// 明细 = 「每一笔是什么 + 什么时候花」（审计 + 时间模式），图表 = 「钱去哪了 / 趋势如何」（聚合）。
/// 月份状态：明细（含月历）用流水月份；图表与首页共享 statsMonthOffset（统计维度，互不影响）。
/// 明细 = 月维度（‹ ›切月 + 当月收支汇总头，钱迹口径）+ 高级筛选（类型/分类/账户/时间）；
/// 搜索或筛选激活时自动切到「全部时间」模式，清除后回到月维度。
enum TxnSection: String, CaseIterable, Identifiable {
    case details = "明细"
    case charts = "图表"
    var id: Self { self }
}

struct TransactionListView: View {
    @Environment(\.appTheme) private var theme
    /// 收支页内部模式（由 MainTabView 持有：首页「全部」跳转需先落到明细段）。
    @Binding var section: TxnSection

    @Query(sort: \Transaction.transactionDate, order: .reverse) private var transactions: [Transaction]

    @State private var searchText = ""
    @State private var filter = TxnFilter()
    @State private var monthOffset = 0
    @State private var showFilterSheet = false
    @State private var showBillReceipt = false
    @State private var showMoodYear = false
    // 图表段状态（自定义区间/下钻路由）已内聚到 StatisticsPane：区间用 @AppStorage 持久化，
    // 天然跨切段、跨 Tab、跨 App 重启不丢。

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ThemeSegmentedPicker(label: "模式", selection: $section,
                                     options: TxnSection.allCases.map {
                                         .init(value: $0, title: $0.rawValue)
                                     })
                .padding(.horizontal, DS.s4)
                .padding(.bottom, DS.s2)
                switch section {
                case .details:
                    TransactionListPane(transactions: transactions,
                                        searchText: $searchText,
                                        filter: $filter,
                                        monthOffset: $monthOffset,
                                        showFilterSheet: $showFilterSheet)
                case .charts:
                    StatisticsPane()
                }
            }
            .background { ThemePageBackground() }
            .navigationTitle("收支")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { AddMenuButton() }
                if section == .details {
                    ToolbarItem(placement: .topBarLeading) { filterButton }
                }
                if section == .charts {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        Button {
                            showMoodYear = true
                        } label: {
                            Image(systemName: "face.smiling")
                        }
                        .accessibilityIdentifier("mood.year.entry")
                        .accessibilityLabel("心情记录")
                        Button {
                            showBillReceipt = true
                        } label: {
                            Image(systemName: "receipt")
                        }
                        .accessibilityIdentifier("receipt.entry")
                        .accessibilityLabel("账单小票")
                    }
                }
            }
            .sheet(isPresented: $showBillReceipt) {
                BillReceiptView(transactions: transactions)
            }
            // 心情年视图：初始年份 = 明细段当前展示月所在年（monthOffset 推算）。
            .sheet(isPresented: $showMoodYear) {
                MoodYearView(initialYear: moodInitialYear)
            }
        }
        .sensoryFeedback(.selection, trigger: section)
    }

    /// 心情年视图初始年份 = 明细段当前展示月所在年（monthOffset 推算，规则见 MoodYearView 注释）。
    private var moodInitialYear: Int {
        let target = Calendar.current.date(byAdding: .month, value: -monthOffset, to: Date()) ?? Date()
        return Calendar.current.component(.year, from: target)
    }

    private var filterButton: some View {
        Button {
            showFilterSheet = true
        } label: {
            Image(systemName: filter.isActive
                  ? "line.3.horizontal.decrease.circle.fill"
                  : "line.3.horizontal.decrease.circle")
                .overlay(alignment: .topTrailing) {
                    if filter.activeCount > 1 {
                        Text("\(filter.activeCount)")
                            .font(.system(size: 9, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(3)
                            .background(theme.palette.brand, in: Circle())
                            .offset(x: 6, y: -6)
                    }
                }
        }
        .accessibilityLabel(filter.isActive ? "筛选（已启用）" : "筛选")
    }
}

// MARK: - 筛选模型（类型 / 分类 / 账户 / 时间范围）

struct TxnFilter: Equatable {
    var type: TxnType? = nil
    var categories: Set<String> = []
    var accountNames: Set<String> = []
    var from: Date? = nil
    var to: Date? = nil

    var isActive: Bool {
        type != nil || !categories.isEmpty || !accountNames.isEmpty || from != nil || to != nil
    }

    /// 筛选按钮角标计数（类型算 1，分类/账户各算 1，时间算 1）。
    var activeCount: Int {
        (type != nil ? 1 : 0) + (!categories.isEmpty ? 1 : 0)
            + (!accountNames.isEmpty ? 1 : 0) + (from != nil || to != nil ? 1 : 0)
    }

    mutating func reset() {
        self = TxnFilter()
    }

    func matches(_ txn: Transaction, calendar: Calendar = .current) -> Bool {
        if let type, txn.type != type { return false }
        if !categories.isEmpty, let category = txn.categoryName, !categories.contains(category) {
            return false
        }
        if !categories.isEmpty, txn.categoryName == nil { return false }
        if !accountNames.isEmpty {
            let from = txn.accountName.map { accountNames.contains($0) } ?? false
            let to = txn.toAccountName.map { accountNames.contains($0) } ?? false
            guard from || to else { return false }
        }
        if let from, txn.transactionDate < calendar.startOfDay(for: from) { return false }
        if let to {
            let endOfTo = calendar.date(byAdding: .day, value: 1,
                                        to: calendar.startOfDay(for: to)) ?? to
            if txn.transactionDate >= endOfTo { return false }
        }
        return true
    }
}

// MARK: - 列表模式（月维度 + 汇总头 + 日 sticky header）

private struct TransactionListPane: View {
    @Environment(\.appTheme) private var theme
    let transactions: [Transaction]
    @Binding var searchText: String
    @Binding var filter: TxnFilter
    @Binding var monthOffset: Int
    @Binding var showFilterSheet: Bool

    @Environment(\.modelContext) private var context
    @State private var quickAddDate = Date()
    @State private var showQuickAdd = false
    // 月历头（原「日历」段并入）：展开/收起 + 只看某日。
    @State private var monthGridExpanded = false
    @State private var selectedDay: Date?
    @AppStorage("weekStartMonday") private var weekStartMonday = true
    @AppStorage("calendarAmountMode") private var calendarAmountMode = true
    // 批量编辑模式（T5 长按批量删除）：选择限定当前可见结果；
    // 搜索/筛选/日过滤/切月任一变化即退出并清空选择，防止误删不可见行。
    @State private var editMode: EditMode = .inactive
    @State private var selectedUUIDs: Set<UUID> = []
    @State private var showBatchConfirm = false
    /// A5 修复：单笔滑动删除的确认槽位（item 驱动，同 splitTarget/refundTarget 惯例）。
    @State private var pendingDelete: Transaction?
    @State private var batchToast: String?
    // 拆分 / 退款 sheet（item 槽位；@Model 自动 Identifiable）
    @State private var splitTarget: Transaction?
    @State private var refundTarget: Transaction?
    // 批量归类（Stage 30）：移到专项（sheet 选目标）/ 移回日常
    @State private var showMoveSheet = false
    @State private var moveTargets: [Transaction] = []

    private struct Section_ {
        let date: Date
        let title: String
        let total: String
        let items: [Transaction]
    }

    private var calendar: Calendar {
        var c = Calendar.current
        c.firstWeekday = weekStartMonday ? 2 : 1
        return c
    }

    private var monthDate: Date {
        calendar.date(byAdding: .month, value: -monthOffset, to: Date()) ?? Date()
    }

    private var monthComponents: (year: Int, month: Int) {
        let c = calendar.dateComponents([.year, .month], from: monthDate)
        return (c.year ?? 2026, c.month ?? 1)
    }

    /// 搜索词（去首尾空白）：纯空格不算搜索，避免只敲了个空格就进全局模式看到空态。
    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 搜索或筛选激活 → 全部时间模式（钱迹：搜索即全局）。
    private var isGlobalMode: Bool {
        !query.isEmpty || filter.isActive
    }

    private var monthRange: (start: Date, end: Date)? {
        LedgerAggregator.monthRange(year: monthComponents.year,
                                    month: monthComponents.month, calendar: calendar)
    }

    /// 列表数据：先类型/分类/账户/时间筛选，再文本搜索（商户/备注/分类/账户/账单名 + 金额），最后按月收口。
    private var visible: [Transaction] {
        var list = transactions
        if filter.isActive { list = list.filter { filter.matches($0, calendar: calendar) } }
        if !query.isEmpty {
            let q = query
            list = list.filter { txn in
                (txn.merchant?.localizedCaseInsensitiveContains(q) ?? false)
                    || (txn.note?.localizedCaseInsensitiveContains(q) ?? false)
                    || (txn.categoryName?.localizedCaseInsensitiveContains(q) ?? false)
                    || (txn.accountName?.localizedCaseInsensitiveContains(q) ?? false)
                    || (txn.recurringBillName?.localizedCaseInsensitiveContains(q) ?? false)
                    || AmountSearch.matches(cents: txn.amountCents, query: q)
            }
        }
        if !isGlobalMode, let range = monthRange {
            list = list.filter { $0.transactionDate >= range.start && $0.transactionDate < range.end }
        }
        return list
    }

    /// 当月收支汇总头（钱迹口径：不受搜索与筛选影响，排除转账与「不计入」）。
    private var monthSummary: MonthSummary? {
        guard let range = monthRange else { return nil }
        let entries = transactions
            .filter { $0.transactionDate >= range.start && $0.transactionDate < range.end }
            .map(\.ledgerEntry)
        return LedgerAggregator.monthSummary(of: entries,
                                             year: monthComponents.year,
                                             month: monthComponents.month, calendar: calendar)
    }

    /// 列表数据：在 visible 之上叠加「只看某日」（月历选中日）。
    private var listTransactions: [Transaction] {
        guard let day = selectedDay, !isGlobalMode else { return visible }
        let start = calendar.startOfDay(for: day)
        return visible.filter { calendar.startOfDay(for: $0.transactionDate) == start }
    }

    /// 月历用：该月每天 {支出, 收入, 笔数}。
    private var dayAggregates: [Date: DayAggregate] {
        LedgerAggregator.dayAggregates(inMonth: monthComponents.month, ofYear: monthComponents.year,
                                       of: transactions.map(\.ledgerEntry), calendar: calendar)
    }

    private var sections: [Section_] {
        let cal = calendar
        var buckets: [(Date, [Transaction])] = []
        for txn in listTransactions {
            let day = cal.startOfDay(for: txn.transactionDate)
            if let last = buckets.last, last.0 == day {
                buckets[buckets.count - 1].1.append(txn)
            } else {
                buckets.append((day, [txn]))
            }
        }
        return buckets.map { day, items in
            let expense = items.filter { $0.type == .expense && !$0.isExcludedFromStats }
                .reduce(Int64(0)) { $0 + $1.amountCents }
            let income = items.filter { $0.type == .income && !$0.isExcludedFromStats }
                .reduce(Int64(0)) { $0 + $1.amountCents }
            let net = income - expense
            let total = net == 0
                ? (expense == 0 ? "" : MoneyFormatter.string(cents: expense))
                : MoneyFormatter.signed(cents: net)
            return Section_(date: day, title: TxnDisplay.dayTitle(for: day), total: total, items: items)
        }
    }

    /// 结果为空的四种原因。提示里点名的按钮（「回到当月」「查看整月」‹ ›）必须真的在页面上——
    /// 空态是 List 里的一行，月头 / 横幅 / 搜索栏与它同在，不会再一起消失。
    private enum EmptyResults {
        case search(hasFilter: Bool)
        case filter
        case day
        case month

        var title: String {
            switch self {
            case .search: return "没有找到相关账目"
            case .filter: return "这个筛选下没有账目"
            case .day: return "这天没有账目"
            case .month: return "这个月没有账目"
            }
        }

        var message: String {
            switch self {
            case .search(let hasFilter):
                return hasFilter
                    ? "换个关键词或筛选条件试试，或点上方「回到当月」。"
                    : "换个关键词试试，或点上方「回到当月」。"
            case .filter: return "换个条件试试，或点上方「回到当月」。"
            case .day: return "点上方「查看整月」回到整月流水，或长按月历中的这一天补记。"
            case .month: return "换个月份看看，或点右上角 + 补一笔。"
            }
        }

        var icon: String {
            switch self {
            case .search, .filter: return "magnifyingglass"
            case .day, .month: return "calendar"
            }
        }
    }

    private var emptyResults: EmptyResults {
        if isGlobalMode {
            return query.isEmpty ? .filter : .search(hasFilter: filter.isActive)
        }
        return selectedDay != nil ? .day : .month
    }

    var body: some View {
        Group {
            if transactions.isEmpty {
                ContentUnavailableView("还没有账目", systemImage: "tray",
                                       description: Text("付款后截一张图，或点右上角 + 记第一笔。"))
            } else {
                // 结果为空也必须走 list：.searchable 与所有恢复入口都挂在它上面，
                // 整体换成空态视图会把搜索栏一起卸载，searchText 留着 "w" 页面就锁死（拼音没拼完即触发）。
                list
            }
        }
        .sheet(isPresented: $showQuickAdd) {
            NavigationStack { ManualEntryView(initialDate: quickAddDate) }
        }
        .sheet(item: $refundTarget) { original in
            NavigationStack { ManualEntryView(refundOf: original) }
        }
        .sheet(item: $splitTarget) { target in
            TxnSplitSheetView(transaction: target, onCompleted: {
                batchToast = "已拆分为多笔"
                scheduleToastDismiss()
            })
        }
        .sheet(isPresented: $showFilterSheet) {
            TxnFilterSheet(filter: $filter)
        }
        .sheet(isPresented: $showMoveSheet) {
            CollectionTargetSheet(txns: moveTargets) { message in
                if let message {
                    batchToast = message
                    scheduleToastDismiss()
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    exitBatchMode()
                }
            }
        }
        .confirmationDialog(batchConfirmTitle, isPresented: $showBatchConfirm, titleVisibility: .visible) {
            Button("删除 \(selectedUUIDs.count) 笔", role: .destructive) {
                commitBatchDelete()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(batchSummaryText)
        }
        .confirmationDialog("删除这笔账目？", isPresented: Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                if let txn = pendingDelete { delete(txn) }
                pendingDelete = nil
            }
            Button("取消", role: .cancel) { pendingDelete = nil }
        } message: {
            if let txn = pendingDelete {
                Text("「\(TxnDisplay.dayTitle(for: txn.transactionDate)) · \(MoneyFormatter.string(cents: txn.amountCents))」删除后无法恢复。\(txn.isRefund || hasLinkedRefunds(txn) ? "关联退款的抵扣关系会一并失效。" : "")")
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .calendarQuickAdd)) { note in
            // 月历长按补记：同时退出批量模式，避免编辑态与新 sheet 叠加
            exitBatchMode()
            if let day = note.object as? Date {
                quickAddDate = day
                showQuickAdd = true
            }
        }
        .onChange(of: isGlobalMode) { _, global in
            // 搜索/筛选即全局模式：收起月历与日过滤，避免两个时间口径叠加
            if global {
                selectedDay = nil
                monthGridExpanded = false
            }
        }
        // 任一结果范围变化 → 退出批量模式并清空选择（防误删不可见行，Arena T5 §8.2）
        .onChange(of: searchText) { _, _ in exitBatchMode() }
        .onChange(of: filter) { _, _ in exitBatchMode() }
        .onChange(of: selectedDay) { _, _ in exitBatchMode() }
        .onChange(of: monthOffset) { _, _ in exitBatchMode() }
    }

    // MARK: 月头 + 汇总

    private var monthHeader: some View {
        VStack(spacing: DS.s1) {
            HStack {
                Button {
                    monthOffset += 1
                    selectedDay = nil
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("txn.month.prev")
                Button {
                    monthOffset = 0
                    selectedDay = nil
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    Text("\(String(monthComponents.year))年\(monthComponents.month)月")
                        .font(.headline)
                        .monospacedDigit()
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("txn.month.header")
                .onLongPressGesture { monthOffset = 0; selectedDay = nil }
                Button {
                    monthOffset -= 1
                    selectedDay = nil
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    Image(systemName: "chevron.right")
                }
                .buttonStyle(.borderless)
                .disabled(monthOffset == 0)
                .accessibilityIdentifier("txn.month.next")
                Spacer()
                // 月历开关放在「今天」之前；两个按钮都必须 .borderless——
                // List 行内默认样式的 Button 会整行接管点击，一次点击同时触发
                // 「今天」(月份归零) 与开关（实测会话复现，Arena 方案未预见的真 bug）。
                Button {
                    withAnimation(.snappy) { monthGridExpanded.toggle() }
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    Image(systemName: monthGridExpanded ? "calendar.badge.minus" : "calendar")
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("txn.grid.toggle")
                .accessibilityLabel(monthGridExpanded ? "收起月历" : "展开月历")
                // 「回到今天」（原「今天」升级，identifier 不变兼容 UITest）：
                // 展示月不是本月，或选中了非今天的日子时出现。点击 = 回本月 + 清除日过滤
                // （恢复整月流水；注意语义是「回到今天的月份」，不是「选中今天」）。
                if monthOffset != 0 || selectedDayIsPastOrOtherDay {
                    Button("回到今天") {
                        monthOffset = 0
                        selectedDay = nil
                        UISelectionFeedbackGenerator().selectionChanged()
                    }
                    .font(.subheadline)
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("txn.month.today")
                }
            }
            if let summary = monthSummary {
                HStack(spacing: DS.s5) {
                    // B4（2026-12-11 交互审查）：明细页月头是毛支出（与日历格/日分组头同口径、能配平），
                    // 而首页/统计默认净支出——同月三个页面三个「支出」数必须能对上。
                    // 有关联退款时补一个净数：用户拿它即可与首页/统计核账。
                    Text("支出 \(MoneyFormatter.string(cents: summary.totalExpenseCents))")
                        .font(.footnote.weight(.medium))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if summary.netExpenseCents != summary.totalExpenseCents {
                        // arena 复审（Stage 47）条件①：辅助数必须明确标「净支出」，不能是含糊的「净」
                        Text("净支出 \(MoneyFormatter.string(cents: summary.netExpenseCents))")
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .accessibilityLabel("净支出（已扣关联退款）\(MoneyFormatter.digits(cents: summary.netExpenseCents)) 元")
                    }
                    Text("收入 \(MoneyFormatter.string(cents: summary.totalIncomeCents))")
                        .font(.footnote.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(theme.palette.income)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Spacer()
                }
                .padding(.leading, DS.s1)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, DS.s4)
        .padding(.bottom, DS.s1)
    }

    /// 全部时间模式的提示条（搜索/筛选中）。「回到当月」= 清搜索、清筛选、月份归零三件事一起做：
    /// 只清前两项时，用户若在 7 月搜过东西会被送回 7 月而不是当月，按钮文案就说谎了。
    private var globalModeBanner: some View {
        HStack(spacing: DS.s2) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.footnote)
                .foregroundStyle(theme.palette.brand)
            Text("全部时间 · \(visible.count)笔")
                .font(.footnote.weight(.medium))
                .monospacedDigit()
            Spacer()
            Button("回到当月") {
                searchText = ""
                filter.reset()
                monthOffset = 0
                selectedDay = nil
                UISelectionFeedbackGenerator().selectionChanged()
            }
            .font(.footnote.weight(.medium))
            .buttonStyle(.borderless)
            .accessibilityIdentifier("txn.global.clear")
        }
        .padding(.horizontal, DS.s4)
        .padding(.vertical, DS.s1)
    }

    /// 选中了非今天的日子（月头是否需要「回到今天」的第二条件）。
    private var selectedDayIsPastOrOtherDay: Bool {
        guard let day = selectedDay else { return false }
        return !calendar.isDateInToday(day)
    }

    private var list: some View {
        List(selection: $selectedUUIDs) {
            if isGlobalMode {
                Section {
                    globalModeBanner
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            } else {
                Section {
                    monthHeader
                    // 日历账单条（竞品图 5）：常驻、与月历共享 selectedDay；全局模式（搜索/筛选）下
                    // 与月历一起收起，避免两个时间口径叠加。
                    if !isGlobalMode {
                        DayStripView(monthDate: monthDate,
                                     selectedDay: $selectedDay,
                                     aggregates: dayAggregates,
                                     calendar: calendar)
                    }
                    if monthGridExpanded {
                        monthGridCard
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                if selectedDay != nil {
                    Section {
                        DaySummaryCard(day: calendar.startOfDay(for: selectedDay ?? Date()),
                                       aggregate: selectedDay.flatMap { dayAggregates[$0] },
                                       onShowWholeMonth: { selectedDay = nil })
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets())
                        // 心情打卡条（T6）：选中日非空时紧随日汇总卡；全局搜索/筛选模式本段不渲染。
                        if !isGlobalMode {
                            MoodCheckinStrip(day: calendar.startOfDay(for: selectedDay ?? Date()))
                                .listRowBackground(Color.clear)
                                .listRowInsets(EdgeInsets())
                        }
                    }
                }
            }
            if sections.isEmpty {
                Section {
                    ContentUnavailableView(emptyResults.title, systemImage: emptyResults.icon,
                                           description: Text(emptyResults.message))
                        .padding(.vertical, DS.s8)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .accessibilityIdentifier("txn.emptyState")
                }
            }
            ForEach(sections, id: \.date) { section in
                Section {
                    ForEach(section.items) { txn in
                        row(for: txn)
                    }
                } header: {
                    // 点日期区直接补记该日（钱迹口径）；B9：加一个可点暗示（＋号），
                    // 否则这是整页唯一的隐形按钮——没有任何视觉线索表明日期头可以点。
                    Button {
                        quickAddDate = section.date
                        showQuickAdd = true
                    } label: {
                        HStack {
                            Image(systemName: "plus.circle")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                            Text(section.title)
                                .foregroundStyle(.secondary)
                            Spacer()
                            if !section.total.isEmpty {
                                Text(section.total)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("在\(section.title)补记一笔")
                }
            }
        }
        .listStyle(.insetGrouped)
        .themeListScrollBackground()
        .searchable(text: $searchText, prompt: "搜商户 / 备注 / 金额 / 账户")
        .environment(\.editMode, $editMode)
        .toolbar {
            // 批量编辑工具条（与父级 筛选/+/小票 入口同层合并）
            if editMode == .active {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { exitBatchMode() }
                        .accessibilityIdentifier("txn.batch.cancel")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .destructive) {
                        showBatchConfirm = true
                    } label: {
                        Text("删除(\(selectedUUIDs.count))")
                            .monospacedDigit()
                    }
                    .disabled(selectedUUIDs.isEmpty)
                    .accessibilityIdentifier("txn.batch.delete")
                }
                // 批量归类（Stage 30）：只有支出能进专项；移回日常把误归的账目还原
                ToolbarItemGroup(placement: .bottomBar) {
                    Button {
                        moveTargets = selectedTransactions
                        showMoveSheet = true
                    } label: {
                        Label("移到专项", systemImage: "sparkles")
                    }
                    .disabled(selectedUUIDs.isEmpty)
                    .accessibilityIdentifier("txn.batch.move")
                    Spacer()
                    Button {
                        applyAssign(LedgerStore.Collections.assign(selectedTransactions, to: nil, context: context),
                                    targetName: LedgerStore.Collections.dailyName)
                    } label: {
                        Label("移回日常", systemImage: "tray.full")
                    }
                    .disabled(selectedUUIDs.isEmpty)
                    .accessibilityIdentifier("txn.batch.daily")
                }
            } else {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        enterBatchMode()
                    } label: {
                        Image(systemName: "checkmark.circle")
                    }
                    .accessibilityIdentifier("txn.batch.enter")
                    .accessibilityLabel("选择多笔")
                }
            }
        }
        .overlay(alignment: .bottom) {
            if let batchToast {
                Text(batchToast)
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, DS.s4)
                    .padding(.vertical, DS.s2)
                    .background(.fill.tertiary, in: Capsule())
                    .padding(.bottom, DS.s6)
                    .transition(.opacity)
                    .accessibilityIdentifier("txn.batch.toast")
            }
        }
    }

    // MARK: 批量编辑（T5 长按批量删除）

    private var batchConfirmTitle: String {
        "删除选中的 \(selectedUUIDs.count) 笔账目？"
    }

    /// 合计按类型分项展示：收入/支出/转账混选时不出无解释的混合总额。
    private var batchSummaryText: String {
        let selected = transactions.filter { selectedUUIDs.contains($0.uuid) }
        let expense = selected.filter { $0.type == .expense }
            .reduce(Int64(0)) { $0 + $1.amountCents }
        let income = selected.filter { $0.type == .income }
            .reduce(Int64(0)) { $0 + $1.amountCents }
        let transfers = selected.filter { $0.type == .transfer }.count
        var lines: [String] = []
        if expense > 0 { lines.append("支出合计 \(MoneyFormatter.string(cents: expense))") }
        if income > 0 { lines.append("收入合计 \(MoneyFormatter.string(cents: income))") }
        if transfers > 0 { lines.append("转账 \(transfers) 笔") }
        return (lines.joined(separator: " · ") + "。删除后不可恢复。")
    }

    private func enterBatchMode(selecting uuid: UUID? = nil) {
        selectedUUIDs = uuid.map { [$0] } ?? []
        editMode = .active
        UISelectionFeedbackGenerator().selectionChanged()
    }

    /// 当前勾选的账目（批量归类用）。
    private var selectedTransactions: [Transaction] {
        transactions.filter { selectedUUIDs.contains($0.uuid) }
    }

    /// 批量归类的统一反馈：成功进 toast 并退出批量模式；无可操作项 / 失败如实提示。
    private func applyAssign(_ outcome: CollectionAssignOutcome, targetName: String) {
        defer { exitBatchMode() }
        if let message = CollectionDisplay.message(for: outcome, targetName: targetName) {
            batchToast = message
            scheduleToastDismiss()
            if case .saved(let moved, _) = outcome, moved > 0 {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } else {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }

    private func exitBatchMode() {
        guard editMode == .active || !selectedUUIDs.isEmpty else { return }
        editMode = .inactive
        selectedUUIDs = []
        showBatchConfirm = false
    }

    private func commitBatchDelete() {
        let targets = transactions.filter { selectedUUIDs.contains($0.uuid) }
        guard !targets.isEmpty else {
            exitBatchMode()
            return
        }
        if LedgerStore.RecurringBills.deleteTransactions(targets, context: context) {
            batchToast = "已删除 \(targets.count) 笔"
            scheduleToastDismiss()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            exitBatchMode()
        } else {
            // deleteTransactions 内部已 rollback：数据原样保留
            batchToast = "删除失败，数据已还原，请重试"
            scheduleToastDismiss()
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            exitBatchMode()
        }
    }

    @State private var toastDismissWork: DispatchWorkItem?
    private func scheduleToastDismiss() {
        toastDismissWork?.cancel()
        let work = DispatchWorkItem {
            withAnimation(.easeOut(duration: 0.25)) { batchToast = nil }
        }
        toastDismissWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    // MARK: 单行（滑动动作 + 批量选择 + 导航）

    /// 可拆分：非转账、非退款本身、且没有挂在本行上的关联退款（拆分会断开 relatedTransactionId）。
    private func isSplittable(_ txn: Transaction) -> Bool {
        guard txn.type != .transfer, !txn.isRefund else { return false }
        return !transactions.contains { $0.relatedTransactionId == txn.uuid }
    }

    @ViewBuilder
    private func row(for txn: Transaction) -> some View {
        NavigationLink {
            TransactionDetailView(transaction: txn)
        } label: {
            TransactionRowView(transaction: txn)
        }
        // 长按行弹菜单进批量模式（竞品「长按批量删除」）。注意不能用 onLongPressGesture
        // 挂在行内容上——实测它会吞掉 swipeActions 的手势识别（滑动动作再也弹不出来）。
        .contextMenu {
            Button {
                enterBatchMode(selecting: txn.uuid)
            } label: {
                Label("选择多笔", systemImage: "checkmark.circle")
            }
            // 归类（Stage 30）：只有可归类的支出显示；已归入专项的给「移回日常」
            if txn.type == .expense, !txn.isExcludedFromStats {
                Button {
                    moveTargets = [txn]
                    showMoveSheet = true
                } label: {
                    Label("归入专项…", systemImage: "sparkles")
                }
                if txn.collectionUUID != nil {
                    Button {
                        applyAssign(LedgerStore.Collections.assign([txn], to: nil, context: context),
                                    targetName: LedgerStore.Collections.dailyName)
                    } label: {
                        Label("移回日常开销", systemImage: "tray.full")
                    }
                }
            }
        }
        .tag(txn.uuid)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                // A5 修复（2026-12-10 交互审查）：单笔滑动删除不再立即生效——
                // 本地无废纸篓，删除即物理抹除；与批量删除同一确认口径，消除保护倒挂。
                pendingDelete = txn
            } label: {
                Label("删除", systemImage: "trash")
            }
            Button {
                txn.toggleReimbursable()
                try? context.save()
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } label: {
                Label(txn.isReimbursableFlag ? "取消报销" : "报销",
                      systemImage: txn.isReimbursableFlag ? "briefcase.fill" : "briefcase")
            }
            .tint(theme.palette.brand)
            .accessibilityIdentifier("txn.row.reimburse")
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            if txn.type == .expense {
                Button {
                    refundTarget = txn
                } label: {
                    Label("退款", systemImage: "arrow.uturn.left")
                }
                .tint(theme.palette.income)
                .accessibilityIdentifier("txn.row.refund")
            }
            if isSplittable(txn) {
                Button {
                    splitTarget = txn
                } label: {
                    Label("拆分", systemImage: "arrow.triangle.branch")
                }
                .tint(.indigo)
                .accessibilityIdentifier("txn.row.split")
            }
            Button {
                copyTransaction(txn)
            } label: {
                Label("复制", systemImage: "plus.square.on.square")
            }
            .tint(theme.palette.brand)
        }
        // 行卡随主题（牛皮纸不再叠系统白卡）；账单行与页内日汇总卡/月历卡同色系。
        .themeListRow()
    }

    // MARK: 月历头（原「日历」段并入明细）

    private var monthGridCard: some View {
        VStack(spacing: DS.s2) {
            weekdayRow
            MonthGrid(month: monthDate, selected: Binding(
                get: { selectedDay },
                set: { newValue in
                    if let newValue {
                        if newValue > Date() {
                            UINotificationFeedbackGenerator().notificationOccurred(.warning)
                        } else {
                            UISelectionFeedbackGenerator().selectionChanged()
                        }
                    }
                    selectedDay = newValue
                }
            ), aggregates: dayAggregates,
               showAmounts: calendarAmountMode,
               calendar: calendar)
            .padding(.horizontal, DS.s2)
            rhythmRow
        }
        .padding(.top, DS.s1)
    }

    private var weekdayRow: some View {
        let symbols = weekStartMonday
            ? ["一", "二", "三", "四", "五", "六", "日"]
            : ["日", "一", "二", "三", "四", "五", "六"]
        return HStack(spacing: 0) {
            ForEach(symbols, id: \.self) { symbol in
                Text(symbol)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, DS.s2)
    }

    /// 消费节律（时间模式洞察，LedgerCore 纯函数）：工作日/周末日均 + 单日峰值。
    @ViewBuilder
    private var rhythmRow: some View {
        if let rhythm = LedgerAggregator.spendingRhythm(dayAggregates: dayAggregates,
                                                        year: monthComponents.year,
                                                        month: monthComponents.month,
                                                        asOf: Date(), calendar: calendar) {
            VStack(alignment: .leading, spacing: DS.s1) {
                HStack(spacing: DS.s4) {
                    Label("周一至五日均 \(MoneyFormatter.digits(cents: rhythm.weekdayAverageCents))",
                          systemImage: "briefcase")
                    Label("周六日日均 \(MoneyFormatter.digits(cents: rhythm.weekendAverageCents))",
                          systemImage: "sun.max")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                if let peakDay = rhythm.peakDay {
                    Text("单日最高 \(TxnDisplay.dayTitle(for: peakDay)) \(MoneyFormatter.digits(cents: rhythm.peakCents)) 元，\(rhythm.activeDays) 天有消费")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func delete(_ txn: Transaction) {
        // 定期账单自动入账的删除会记录跳过标记，避免下次补账悄悄重生。
        LedgerStore.RecurringBills.deleteTransaction(txn, context: context)
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }

    /// A5 修复配套：该笔是否有关联退款（删除时提示抵扣关系将失效）。
    private func hasLinkedRefunds(_ txn: Transaction) -> Bool {
        transactions.contains { $0.isRefund && $0.relatedTransactionId == txn.uuid }
    }

    /// 复制一笔：字段原样复制，日期改为现在（高频重复消费场景）。
    private func copyTransaction(_ txn: Transaction) {
        let copy = Transaction(type: txn.type, amountCents: txn.amountCents,
                               categoryName: txn.categoryName, merchant: txn.merchant,
                               note: txn.note, transactionDate: Date(),
                               source: txn.source, platform: txn.platform,
                               ocrAmountConfidence: txn.ocrAmountConfidence,
                               accountName: txn.accountName,
                               toAccountName: txn.toAccountName,
                               isReimbursable: txn.isReimbursableFlag)
        context.insert(copy)
        try? context.save()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

// MARK: - 高级筛选 sheet（类型 / 分类 / 账户 / 时间范围）

struct TxnFilterSheet: View {
    @Environment(\.appTheme) private var theme
    @Binding var filter: TxnFilter
    @Environment(\.dismiss) private var dismiss
    @Query private var allCategories: [Category]
    @Query private var accounts: [Account]

    /// 草稿：确定后才写回，取消即丢弃。
    @State private var draft = TxnFilter()
    /// B10（2026-12-11 交互审查）：时间过滤开关 + 真实草稿值。
    /// 旧实现 DatePicker 用「3 年前~今天」假占位，用户分不清「没筛选」还是「筛了三年」；
    /// 关 = 显式「不限」，开 = 两个真实日期选择器。
    @State private var timeFilterOn = false
    @State private var timeFrom = Date()
    @State private var timeTo = Date()

    private var visibleCategories: [Category] {
        allCategories.filter { !$0.isHidden }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("类型") {
                    ThemeSegmentedPicker(label: "类型", selection: Binding(
                        get: { draft.type },
                        set: { draft.type = $0 }),
                        options: [
                            .init(value: TxnType?.none, title: "全部"),
                            .init(value: TxnType?.some(.expense), title: "支出"),
                            .init(value: TxnType?.some(.income), title: "收入"),
                            .init(value: TxnType?.some(.transfer), title: "转账"),
                        ])
                    .listRowBackground(Color.clear)
                }

                Section {
                    chipGrid(items: visibleCategories.map { ($0.name, CategoryStyle.color(named: $0.name, kind: $0.kind)) },
                             selected: $draft.categories)
                } header: {
                    Text("分类（可多选）")
                } footer: {
                    Text("不选 = 全部分类。")
                }
                .themeListRow()

                Section {
                    chipGrid(items: accounts.map { ($0.name, theme.palette.brand) },
                             selected: $draft.accountNames)
                } header: {
                    Text("账户（可多选）")
                } footer: {
                    Text("转账的两端命中任一账户即算匹配。")
                }
                .themeListRow()

                Section("时间范围") {
                    Toggle("限定时间范围", isOn: $timeFilterOn)
                    if timeFilterOn {
                        DatePicker("从", selection: $timeFrom)
                            .environment(\.locale, Locale(identifier: "zh_CN"))
                        DatePicker("到", selection: $timeTo)
                            .environment(\.locale, Locale(identifier: "zh_CN"))
                    } else {
                        Text("不限——所有时间的账目都参与筛选。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .themeListRow()
            }
            .themeListScrollBackground()
            .background { ThemePageBackground() }
            .navigationTitle("筛选")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("重置") {
                        draft = TxnFilter()
                        timeFilterOn = false
                    }
                    .foregroundStyle(theme.palette.brand)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("确定") {
                        if timeFilterOn {
                            draft.from = timeFrom
                            draft.to = timeTo
                        } else {
                            draft.from = nil
                            draft.to = nil
                        }
                        filter = draft
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                draft = filter
                timeFilterOn = draft.from != nil || draft.to != nil
                timeFrom = draft.from ?? Calendar.current.date(byAdding: .year, value: -3, to: Date())!
                timeTo = draft.to ?? Date()
            }
        }
        .presentationDetents([.large])
    }

    private func chipGrid(items: [(String, Color)], selected: Binding<Set<String>>) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: DS.s2), count: 4),
                  spacing: DS.s2) {
            ForEach(items, id: \.0) { name, color in
                let isSelected = selected.wrappedValue.contains(name)
                Button {
                    if isSelected {
                        selected.wrappedValue.remove(name)
                    } else {
                        selected.wrappedValue.insert(name)
                    }
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    Text(name)
                        .font(.footnote)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(isSelected ? color.opacity(0.18) : Color(.tertiarySystemFill),
                                    in: Capsule())
                        .foregroundStyle(isSelected ? color : Color.secondary)
                        .overlay {
                            if isSelected { Capsule().strokeBorder(color, lineWidth: 1) }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .listRowBackground(Color.clear)
    }
}

/// 月网格（UI 方案 §5.2 骨架 + 补记长按）。
struct MonthGrid: View {
    let month: Date
    let selected: Binding<Date?>
    let aggregates: [Date: DayAggregate]
    let showAmounts: Bool
    let calendar: Calendar

    private var cells: [Date?] {
        guard let monthInterval = calendar.dateInterval(of: .month, for: month),
              let firstWeek = calendar.dateInterval(of: .weekOfMonth, for: monthInterval.start)
        else { return [] }
        let leading = calendar.dateComponents([.day], from: firstWeek.start, to: monthInterval.start).day ?? 0
        let dayCount = calendar.range(of: .day, in: .month, for: month)?.count ?? 30
        return Array(repeating: Date?.none, count: leading)
            + (0..<dayCount).compactMap { calendar.date(byAdding: .day, value: $0, to: monthInterval.start) }
    }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: DS.s2) {
            ForEach(cells.indices, id: \.self) { index in
                if let date = cells[index] {
                    DayCell(date: date,
                            aggregate: aggregates[calendar.startOfDay(for: date)],
                            isToday: calendar.isDateInToday(date),
                            isSelected: selected.wrappedValue.map {
                                calendar.isDate(date, inSameDayAs: $0)
                            } ?? false,
                            isFuture: date > Date(),
                            showAmount: showAmounts)
                        .onTapGesture {
                            // B9（2026-12-11 交互审查）：未来日期原来「点按静默失败、长按才能补记」，
                            // 同一格不可看却可写、两个手势两种行为。统一：未来日期点按 = 直接补记该日
                            //（与长按菜单同一路径；未来日子没有流水可过滤，补记是唯一有意义的动作）。
                            if date > Date() {
                                selected.wrappedValue = nil
                                NotificationCenter.default.post(
                                    name: .calendarQuickAdd, object: calendar.startOfDay(for: date))
                                return
                            }
                            selected.wrappedValue = date
                        }
                        .contextMenu {
                            Button {
                                selected.wrappedValue = date
                                NotificationCenter.default.post(
                                    name: .calendarQuickAdd, object: calendar.startOfDay(for: date))
                            } label: {
                                Label("补记一笔", systemImage: "plus.circle")
                            }
                        }
                } else {
                    Color.clear.frame(height: 48)
                }
            }
        }
    }
}

extension Notification.Name {
    static let calendarQuickAdd = Notification.Name("calendarQuickAdd")
}

/// 日历格：日号 + 金额缩写（或圆点模式）；今天描边、选中蓝底、未来淡化。
struct DayCell: View {
    @Environment(\.appTheme) private var theme
    let date: Date
    let aggregate: DayAggregate?
    let isToday: Bool
    let isSelected: Bool
    let isFuture: Bool
    let showAmount: Bool

    var body: some View {
        VStack(spacing: 2) {
            Text(String(calendar.component(.day, from: date)))
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(isSelected ? Color.white : .primary)
                .frame(width: 30, height: 30)
                .background {
                    if isSelected {
                        Circle().fill(theme.palette.brand)
                    } else if isToday {
                        Circle().strokeBorder(theme.palette.brand, lineWidth: 1.5)
                    }
                }
            if showAmount {
                Text(shortAmount)
                    .font(.system(size: 9).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .opacity(aggregate == nil ? 0 : 1)
            } else {
                HStack(spacing: 2) {
                    if let aggregate {
                        if aggregate.expenseCents > 0 { Circle().fill(theme.palette.expense).frame(width: 5, height: 5) }
                        if aggregate.incomeCents > 0 { Circle().fill(theme.palette.income).frame(width: 5, height: 5) }
                    }
                }
                .frame(height: 12)
            }
        }
        .frame(height: 48)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .opacity(isFuture ? 0.35 : 1)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private var calendar: Calendar { Calendar.current }

    /// 「¥232」→「232」；≥1 万 →「1.2万」。
    private var shortAmount: String {
        guard let aggregate, aggregate.expenseCents > 0 else { return "" }
        let yuan = aggregate.expenseCents / 100
        if yuan >= 10_000 {
            let value = Double(yuan) / 10_000
            return String(format: "%.1f万", value)
        }
        return String(yuan)
    }

    private var accessibilityText: String {
        var parts = TxnDisplay.dayTitle(for: date)
        if let aggregate {
            parts += "，\(aggregate.count)笔"
            if aggregate.expenseCents > 0 { parts += "，支出\(MoneyFormatter.digits(cents: aggregate.expenseCents))元" }
            if aggregate.incomeCents > 0 { parts += "，收入\(MoneyFormatter.digits(cents: aggregate.incomeCents))元" }
        } else {
            parts += "，无记录"
        }
        return parts
    }
}

// MARK: - 交易行（UI 方案 §4.1 行规则，列表/日历/首页共用；docs/03：转账与账户展示）

struct TransactionRowView: View {
    @Environment(\.appTheme) private var theme
    let transaction: Transaction

    var body: some View {
        HStack(spacing: DS.s3) {
            CategoryIcon(categoryName: iconNameCategory, kind: iconKind)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: DS.s1) {
                    Text(title)
                        .font(.body)
                        .lineLimit(1)
                    if transaction.isRefund {
                        Image(systemName: "arrow.uturn.left")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(theme.palette.expense)
                            .accessibilityLabel("退款")
                    }
                    if transaction.source == .recurring {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("定期账单自动入账")
                    }
                    if transaction.isExcludedFromStats {
                        Text("不计入")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.fill.quaternary, in: Capsule())
                    }
                    if transaction.isExcludedFromBudget {
                        Text("不进预算")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.fill.quaternary, in: Capsule())
                            .accessibilityLabel("大额支出，不计入预算")
                    }
                    if transaction.isReimbursableFlag {
                        Text("可报销")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(theme.palette.brand)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(theme.palette.brand.opacity(0.15), in: Capsule())
                            .accessibilityLabel("可报销标记")
                    }
                }
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: DS.s2)
            AmountText(cents: transaction.amountCents, type: transaction.type,
                       color: transaction.type == .income ? theme.palette.income : .primary)
                .accessibilityLabel("\(TxnDisplay.type(transaction.type))，\(MoneyFormatter.digits(cents: transaction.amountCents)) 元")
        }
        .padding(.vertical, 2)
    }

    private var isTransfer: Bool { transaction.type == .transfer }

    /// 转账行：图标用「转账」语义（箭头/蓝），其他用分类。
    private var iconNameCategory: String? { isTransfer ? "转账" : transaction.categoryName }
    private var iconKind: TxnType { isTransfer ? .income : transaction.type }

    /// 标题：转账 =「从 X 转到 Y」（放不下时只显示转账）；定期账单显示模板名；商户优先，其次分类。
    private var title: String {
        if isTransfer {
            let from = transaction.accountName ?? "账户"
            let to = transaction.toAccountName ?? "账户"
            return "\(from) → \(to)"
        }
        if transaction.source == .recurring, let billName = transaction.recurringBillName {
            return billName
        }
        return transaction.merchant ?? transaction.categoryName ?? "未分类"
    }

    /// 副标题 = 「分类 · 账户 · 时间」，标题即分类时省略分类；转账显示「转账」。
    private var subtitle: String {
        var parts: [String] = []
        if isTransfer {
            parts.append("转账")
        } else {
            if transaction.categoryName != title, let category = transaction.categoryName {
                parts.append(category)
            }
            if let account = transaction.accountName {
                parts.append(account)
            } else if transaction.source != .manual {
                parts.append(TxnDisplay.platform(transaction.platform))
            }
        }
        parts.append(timeText)
        return parts.joined(separator: " · ")
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private var timeText: String {
        Self.timeFormatter.string(from: transaction.transactionDate)
    }
}
