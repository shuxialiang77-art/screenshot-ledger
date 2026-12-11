import SwiftUI
import SwiftData
import LedgerCore

// MARK: - 日常开销详情（Stage 30）

/// 本月「日常开销」清单：未归入任何专项的支出 + 抵扣到日常的关联退款，按日分组；
/// 支持多选「移到专项」（与收支页批量共用 CollectionTargetSheet）。
struct DailyExpensesView: View {
    /// 进入时显示的月份（0 = 本月），跟随首页当前月份。
    var initialMonthOffset: Int = 0
    /// 从首页「移到专项」进来时直接进入多选。
    var startsSelecting = false

    @Environment(\.modelContext) private var context
    @Environment(\.appTheme) private var theme
    @Query(sort: \Transaction.transactionDate, order: .reverse) private var allTransactions: [Transaction]
    @Query private var collections: [SpendingCollection]
    @AppStorage("netExpenseMode") private var netExpenseMode = true

    @State private var monthOffset = 0
    @State private var didAppear = false
    @State private var editMode: EditMode = .inactive
    @State private var selected: Set<UUID> = []
    @State private var showTargetSheet = false
    @State private var toast: String?
    @State private var toastWork: DispatchWorkItem?

    private var calendar: Calendar { Calendar.current }

    private var monthDate: Date {
        calendar.date(byAdding: .month, value: -monthOffset, to: Date()) ?? Date()
    }

    private var monthComponents: (year: Int, month: Int) {
        let c = calendar.dateComponents([.year, .month], from: monthDate)
        return (c.year ?? 2026, c.month ?? 1)
    }

    private var monthRange: (start: Date, end: Date)? {
        LedgerAggregator.monthRange(year: monthComponents.year, month: monthComponents.month, calendar: calendar)
    }

    private var entries: [LedgerEntry] { allTransactions.map(\.ledgerEntry) }

    /// 本月日常账目（支出 + 抵扣日常的退款），新 → 旧。
    private var items: [LedgerEntry] {
        LedgerAggregator.collectionEntries(of: entries, collectionID: nil,
                                           from: monthRange?.start, to: monthRange?.end)
    }

    private var split: LedgerAggregator.CollectionMonthSplit {
        LedgerAggregator.collectionMonthSplit(of: entries, year: monthComponents.year,
                                              month: monthComponents.month, calendar: calendar)
    }

    private var dailyAmount: Int64 {
        netExpenseMode ? split.daily.netCents : split.daily.expenseCents
    }

    private struct DaySection: Identifiable {
        let day: Date
        let title: String
        let total: String
        let items: [LedgerEntry]
        let transactions: [UUID: Transaction]
        var id: Date { day }
    }

    private var sections: [DaySection] {
        let byUUID = Dictionary(allTransactions.map { ($0.uuid, $0) }, uniquingKeysWith: { first, _ in first })
        var buckets: [(Date, [LedgerEntry])] = []
        for entry in items {
            let day = calendar.startOfDay(for: entry.transactionDate)
            if let last = buckets.last, last.0 == day {
                buckets[buckets.count - 1].1.append(entry)
            } else {
                buckets.append((day, [entry]))
            }
        }
        return buckets.map { day, dayItems in
            let expense = dayItems.filter { !$0.isRefund }
                .reduce(Int64(0)) { $0 + $1.amountCents }
            let refunded = dayItems.filter(\.isRefund)
                .reduce(Int64(0)) { $0 + $1.amountCents }
            let net = expense - refunded
            let total = net < 0
                ? "净 \(MoneyFormatter.string(cents: net))"
                : MoneyFormatter.string(cents: expense)
            return DaySection(day: day, title: TxnDisplay.dayTitle(for: day), total: total,
                              items: dayItems, transactions: byUUID)
        }
    }

    var body: some View {
        List(selection: $selected) {
            Section {
                monthHeader
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
            Section {
                summaryCard
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
            if sections.isEmpty {
                Section {
                    ContentUnavailableView("这个月没有日常支出",
                                           systemImage: "tray",
                                           description: Text("归入专项的账目不算日常；点右上角 + 记一笔。"))
                        .padding(.vertical, DS.s8)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                        .accessibilityIdentifier("daily.emptyState")
                }
            }
            ForEach(sections) { section in
                Section {
                    ForEach(section.items, id: \.id) { entry in
                        row(entry, transactions: section.transactions)
                    }
                } header: {
                    HStack {
                        Text(section.title)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(section.total)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .themeListScrollBackground()
        .environment(\.editMode, $editMode)
        .background { ThemePageBackground() }
        .navigationTitle(editMode == .active ? "选择要移入的账目" : LedgerStore.Collections.dailyName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbarContent }
        .safeAreaInset(edge: .bottom) { selectionBar }
        .sheet(isPresented: $showTargetSheet) {
            CollectionTargetSheet(txns: selectedTransactions) { message in
                if let message {
                    showToast(message)
                    exitSelection()
                }
            }
        }
        .overlay(alignment: .bottom) {
            if let toast {
                Text(toast)
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, DS.s4)
                    .padding(.vertical, DS.s2)
                    .background(.fill.tertiary, in: Capsule())
                    .padding(.bottom, DS.s6)
                    .transition(.opacity)
                    .accessibilityIdentifier("daily.toast")
            }
        }
        .onAppear {
            guard !didAppear else { return }
            didAppear = true
            monthOffset = initialMonthOffset
            if startsSelecting { enterSelection() }
        }
    }

    // MARK: 头部

    private var monthHeader: some View {
        HStack {
            Button {
                monthOffset += 1
                UISelectionFeedbackGenerator().selectionChanged()
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("daily.month.prev")
            Spacer()
            Text("\(String(monthComponents.year))年\(monthComponents.month)月")
                .font(.headline)
                .monospacedDigit()
                .accessibilityIdentifier("daily.month.header")
            Spacer()
            Button {
                monthOffset -= 1
                UISelectionFeedbackGenerator().selectionChanged()
            } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(.borderless)
            .disabled(monthOffset <= 0)
            .accessibilityIdentifier("daily.month.next")
        }
        .padding(.vertical, DS.s2)
    }

    /// B6：汇总行月份词——历史月跟随正上方的月份头（如「10月」），不再硬编码「本月」。
    private var summaryMonthLabel: String {
        monthOffset == 0 ? "本月" : "\(monthComponents.month)月"
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: DS.s2) {
            HStack(alignment: .firstTextBaseline) {
                if split.overflowed {
                    // 溢出后饱和值不是真实金额（Arena 复审 P0-2）
                    Text("金额超出计算范围")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(theme.palette.overspend)
                } else {
                    Text(MoneyFormatter.string(cents: dailyAmount))
                        .font(.system(size: 28, weight: .bold, design: theme.heroDesign))
                        .monospacedDigit()
                }
                Text("· \(split.daily.count) 笔")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
            }
            HStack(spacing: DS.s2) {
                // B6：历史月不再硬编码「本月」——正上方月份头显示「2025年10月」，
                // 汇总行必须跟随（否则同屏两个月份互相矛盾）。
                Text("\(summaryMonthLabel)\(netExpenseMode ? "净支出" : "支出") \(MoneyFormatter.string(cents: netExpenseMode ? split.totalCents : split.grossTotalCents))")
                    .font(.footnote)
                    .monospacedDigit()
                if !netExpenseMode {
                    Text("（未扣退款）")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                Text("专项 \(MoneyFormatter.string(cents: netExpenseMode ? split.specialCents : split.specialExpenseCents))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Text("没归入专项的支出都在这里；给旅行、演出这类花费建个专项，日常就好看了。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(DS.s4)
        .themeCard()
        .accessibilityElement(children: .combine)
    }

    // MARK: 行与选择

    private var selectedTransactions: [Transaction] {
        allTransactions.filter { selected.contains($0.uuid) }
    }

    @ViewBuilder
    private func row(_ entry: LedgerEntry, transactions: [UUID: Transaction]) -> some View {
        if let txn = transactions[entry.id] {
            NavigationLink {
                TransactionDetailView(transaction: txn)
            } label: {
                HStack(spacing: DS.s2) {
                    if entry.isRefund {
                        Image(systemName: "arrow.uturn.left")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(theme.palette.expense)
                            .accessibilityLabel("关联退款")
                    }
                    TransactionRowView(transaction: txn)
                }
            }
            // 行卡随主题：必须挂在 NavigationLink 本体（挂在 label 内部时 listRowBackground
            // 不会传到行上，行卡回落成系统纯白——T15 牛皮纸主题下非常突兀）。
            .themeListRow()
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if editMode == .active {
            ToolbarItem(placement: .topBarLeading) {
                Button("取消") { exitSelection() }
                    .accessibilityIdentifier("daily.batch.cancel")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showTargetSheet = true
                } label: {
                    Text(selected.isEmpty ? "移到专项" : "移到专项（\(selected.count)）")
                        .monospacedDigit()
                }
                .disabled(selected.isEmpty)
                .accessibilityIdentifier("daily.batch.move")
            }
        } else {
            // B6（2026-12-11 交互审查）：本页原来没有任何记账入口，空态却指引「点右上角 +」
            // ——幽灵按钮死锁。补上与其余页同款的 toolbar +（截图/手动二选一），文案即成真。
            ToolbarItem(placement: .topBarTrailing) { AddMenuButton() }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    enterSelection()
                } label: {
                    Image(systemName: "checkmark.circle")
                }
                .accessibilityIdentifier("daily.batch.enter")
                .accessibilityLabel("选择多笔")
            }
        }
    }

    /// 底部常驻选择条（滚动到底也不会沉进 Tab 玻璃后面）。
    @ViewBuilder
    private var selectionBar: some View {
        if editMode == .active {
            HStack {
                Text("已选 \(selected.count) 笔")
                    .font(.footnote.weight(.medium))
                    .monospacedDigit()
                Spacer()
                Button {
                    showTargetSheet = true
                } label: {
                    Text("移到专项")
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, DS.s4)
                .padding(.vertical, DS.s2)
                .background(theme.palette.brand.opacity(selected.isEmpty ? 0.45 : 1), in: Capsule())
                .foregroundStyle(theme.palette.onBrand)
                .disabled(selected.isEmpty)
                .accessibilityIdentifier("daily.batch.move.bar")
            }
            .padding(.horizontal, DS.s4)
            .padding(.vertical, DS.s2)
            .background(.bar)
        }
    }

    private func enterSelection() {
        selected = []
        editMode = .active
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func exitSelection() {
        editMode = .inactive
        selected = []
    }

    private func showToast(_ message: String) {
        toastWork?.cancel()
        withAnimation { toast = message }
        let work = DispatchWorkItem {
            withAnimation(.easeOut(duration: 0.25)) { toast = nil }
        }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4, execute: work)
    }
}

// MARK: - 全部愿望（滑动区溢出页）

/// 愿望完整清单：首页愿望页放不下时（> 3 个）的溢出页；2026-11-27 起也是页签行「更多 ›」
/// 的落点页（页签行的「+」已移入本页右上角）。
struct WishListView: View {
    @Environment(\.appTheme) private var theme
    /// 进行中在前、已达成在后（与首页同序）。
    let wishes: [Wish]
    let summaries: [UUID: WishMath.Summary]
    var onQuickDeposit: (Wish) -> Void
    var onOpen: (Wish) -> Void
    /// 右上角「+」新建愿望。
    var onAddWish: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.s2) {
                ForEach(Array(wishes.enumerated()), id: \.element.uuid) { index, wish in
                    WishRowView(wish: wish,
                                summary: summaries[wish.uuid] ?? .init(),
                                onQuickDeposit: { onQuickDeposit(wish) },
                                onOpen: { onOpen(wish) })
                    if index < wishes.count - 1 {
                        Divider().opacity(0.5)
                    }
                }
                Text("「省一笔」= 把省下的钱记进愿望，只是目标进度，不动账本。")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .padding(.top, DS.s2)
            }
            .padding(DS.s4)
            .padding(.bottom, DS.s6)
        }
        .background { ThemePageBackground() }
        .navigationTitle("全部愿望")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    onAddWish()
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityIdentifier("wish.add")
                .accessibilityLabel("添加愿望")
            }
        }
    }
}
