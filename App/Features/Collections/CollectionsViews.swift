import SwiftUI
import SwiftData
import LedgerCore

// MARK: - 专项详情（Stage 30）

/// 专项详情：进度头 + 操作行 + 全部账目。日期与预算只在头卡展示；改日期不移动账目。
/// 以 sheet 模态呈现时传 `showsCloseButton: true`（推入页靠导航返回，无需关闭钮）。
struct CollectionDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    let collection: SpendingCollection
    var showsCloseButton = false

    @Query(sort: \Transaction.transactionDate, order: .reverse) private var allTransactions: [Transaction]
    @Query private var allCollections: [SpendingCollection]

    @State private var showEdit = false
    @State private var showAddSheet = false
    @State private var confirmAction: ConfirmKind?
    @State private var toast: String?
    @State private var toastWork: DispatchWorkItem?

    private enum ConfirmKind: Equatable {
        case deleteCollection
        case moveBack(UUID)
    }

    private var calendar: Calendar { Calendar.current }

    private var entries: [LedgerEntry] { allTransactions.map(\.ledgerEntry) }

    /// 全时期账目（支出 + 抵扣到本专项的关联退款），新 → 旧。
    private var items: [LedgerEntry] {
        LedgerAggregator.collectionEntries(of: entries, collectionID: collection.uuid)
    }

    private var totals: CollectionBucketTotals {
        LedgerAggregator.collectionBreakdown(of: entries).bucket(collection.uuid)
    }

    private var record: CollectionMath.Record { collection.record }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.s4) {
                header
                addButton
                displayControl
                listSection
            }
            .padding(.horizontal, DS.s4)
            .padding(.top, DS.s2)
            .padding(.bottom, DS.s6)
        }
        .background { ThemePageBackground() }
        .navigationTitle(collection.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsCloseButton {
                ToolbarItem(placement: .topBarLeading) {
                    Button("完成") { dismiss() }
                        .accessibilityIdentifier("col.detail.close")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { showEdit = true } label: {
                        Label("编辑专项", systemImage: "pencil")
                    }
                    Button(role: .destructive) { confirmAction = .deleteCollection } label: {
                        Label("删除专项", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityIdentifier("col.detail.menu")
            }
        }
        .sheet(isPresented: $showEdit) {
            CollectionEditSheet(editing: collection) { _ in }
        }
        .sheet(isPresented: $showAddSheet) {
            CollectionAddSheet(collection: collection) { message in
                if let message { showToast(message) }
            }
        }
        .confirmationDialog(confirmTitle, isPresented: Binding(get: { confirmAction != nil },
                                                                set: { if !$0 { confirmAction = nil } }),
                            titleVisibility: .visible) {
            switch confirmAction {
            case .deleteCollection:
                Button("删除专项（\(LedgerStore.Collections.expenseCount(of: collection.uuid, context: context)) 笔账目回到日常）",
                       role: .destructive) {
                    let name = collection.name
                    let ok = LedgerStore.Collections.delete(collection, context: context)
                    showToast(ok ? "已删除「\(name)」，账目回到日常开销" : "删除失败，请重试")
                    if ok { dismiss() }
                }
            case .moveBack(let id):
                Button("移回日常开销", role: .destructive) {
                    if let txn = allTransactions.first(where: { $0.uuid == id }) {
                        apply(LedgerStore.Collections.assign([txn], to: nil, context: context))
                    }
                }
            case nil:
                EmptyView()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(confirmAction == .deleteCollection ? "账目不会被删除，只是回到日常开销。" : "")
        }
        .overlay(alignment: .bottom) { toastView }
    }

    // MARK: 头卡

    private var header: some View {
        let now = Date()
        let status = CollectionMath.status(of: record, now: now, calendar: calendar)
        let dateText = CollectionMath.dateText(start: record.startDate, end: record.endDate,
                                               now: now, calendar: calendar)
        return VStack(alignment: .leading, spacing: DS.s2) {
            HStack(spacing: DS.s2) {
                CollectionIcon(symbol: collection.displaySymbol, size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: DS.s2) {
                        Text(statusText(status)).font(.footnote.weight(.medium))
                            .foregroundStyle(CollectionDisplay.statusColor(status, theme: theme))
                        if let dateText {
                            Text(dateText).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
                Spacer()
            }
            if totals.overflowed {
                // 溢出后饱和值不是真实金额（Arena 复审 P0-2）：如实提示，不展示假数字
                Text("金额超出计算范围")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(theme.palette.overspend)
            } else {
                Text(MoneyFormatter.string(cents: totals.netCents))
                    .font(.system(.largeTitle, design: theme.amountDesign, weight: .bold))
                    .monospacedDigit()
                    .accessibilityLabel("已花 \(MoneyFormatter.digits(cents: totals.netCents)) 元，共 \(totals.count) 笔")
            }
            Text("已花 · \(totals.count) 笔")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            if let budget = collection.budgetCents, budget > 0 {
                budgetBlock(budget)
            }
            if let note = collection.note, !note.isEmpty {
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

    private func statusText(_ status: CollectionMath.Status) -> String {
        CollectionDisplay.statusText(status)
    }

    /// 预算块（与首页预算块同款表达）：进度条 + 已用 % / 已超。
    private func budgetBlock(_ budget: Int64) -> some View {
        let progress = CollectionMath.budgetProgress(spentCents: totals.netCents, budgetCents: budget)
        let overspent = totals.netCents > budget
        let warning = !overspent && progress > 0.9
        return VStack(alignment: .leading, spacing: DS.s2) {
            HStack(spacing: DS.s2) {
                Text("预算 \(MoneyFormatter.string(cents: budget))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(overspent ? "已超 \(MoneyFormatter.string(cents: totals.netCents - budget))"
                               : "已用 \(Int((progress * 100).rounded()))%")
                    .font(.footnote.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(overspent ? theme.palette.overspend
                                               : (warning ? Color.orange : Color.primary))
                Spacer()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(.systemFill))
                    Capsule()
                        .fill(overspent ? theme.palette.overspend : (warning ? Color.orange : theme.palette.accentOchre))
                        .frame(width: max(0, geo.size.width * progress))
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
        }
        .padding(.top, DS.s1)
    }

    private var addButton: some View {
        Button { showAddSheet = true } label: {
            Label("添加账目", systemImage: "plus.circle.fill")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(ThemePrimaryButtonStyle())
        .controlSize(.large)
        .accessibilityIdentifier("col.detail.add")
    }

    /// 首页显示：自动 / 始终显示 / 从首页收起（三态，与设计一致）。
    private var displayControl: some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            Text("首页显示").font(.footnote).foregroundStyle(.secondary)
            ThemeSegmentedPicker(label: "首页显示",
                                 selection: Binding(
                                     get: { collection.pinnedToHome },
                                     set: { newValue in
                                         guard LedgerStore.Collections.setPinned(collection, to: newValue,
                                                                                 context: context) else { return }
                                         UISelectionFeedbackGenerator().selectionChanged()
                                     }),
                                 options: [
                                    .init(value: Bool?.none, title: "自动", identifier: "col.detail.pin.auto"),
                                    .init(value: Bool?.some(true), title: "始终显示", identifier: "col.detail.pin.show"),
                                    .init(value: Bool?.some(false), title: "从首页收起", identifier: "col.detail.pin.hide"),
                                 ],
                                 containerIdentifier: "col.detail.pin")
            Text("专项不会自动收起；不想在首页显示的选「从首页收起」，随时可改回。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, DS.s4)
        .padding(.vertical, DS.s3)
        .themeCard()
    }

    // MARK: 账目清单

    private var listSection: some View {
        VStack(alignment: .leading, spacing: DS.s2) {
            Text("全部账目").font(.headline)
            if items.isEmpty {
                Text("还没有记入这个专项的账目。点「添加账目」从日常里挑，或记账时直接选这个专项。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, DS.s3)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, entry in
                        entryRow(entry)
                        if index < items.count - 1 {
                            Divider().opacity(0.5)
                        }
                    }
                }
                .padding(.horizontal, DS.s4)
                .padding(.vertical, DS.s2)
                .themeCard()
                Text("关联退款按原支出的分类抵扣，净额与统计一致。")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    @ViewBuilder
    private func entryRow(_ entry: LedgerEntry) -> some View {
        if entry.isRefund {
            refundRow(entry)
        } else if let txn = allTransactions.first(where: { $0.uuid == entry.id }) {
            NavigationLink {
                TransactionDetailView(transaction: txn)
            } label: {
                CollectionTxnRow(transaction: txn)
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button {
                    confirmAction = .moveBack(txn.uuid)
                } label: {
                    Label("移回日常开销", systemImage: "tray.full")
                }
            }
        }
    }

    /// 抵扣到本专项的关联退款行（点进去看退款单本身）。
    @ViewBuilder
    private func refundRow(_ entry: LedgerEntry) -> some View {
        if let txn = allTransactions.first(where: { $0.uuid == entry.id }) {
            NavigationLink {
                TransactionDetailView(transaction: txn)
            } label: {
                HStack(spacing: DS.s3) {
                    CategoryIcon(categoryName: "退款", kind: .income, size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(txn.merchant ?? "退款")
                            .font(.subheadline)
                            .lineLimit(1)
                        Text("关联退款 · \(TxnDisplay.dayTitle(for: txn.transactionDate))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Spacer(minLength: DS.s2)
                    AmountText(cents: entry.amountCents, type: nil,
                               font: .subheadline.weight(.semibold),
                               color: theme.palette.income)
                }
                .frame(minHeight: 40)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("col.detail.refund.row")
        }
    }

    // MARK: 杂项

    private var confirmTitle: String {
        if confirmAction == .deleteCollection { return "删除「\(collection.name)」？" }
        return "把这笔账移回日常开销？"
    }

    private var toastView: some View {
        Group {
            if let toast {
                Text(toast)
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, DS.s4)
                    .padding(.vertical, DS.s2)
                    .background(.fill.tertiary, in: Capsule())
                    .padding(.bottom, DS.s6)
                    .transition(.opacity)
                    .accessibilityIdentifier("col.detail.toast")
            }
        }
    }

    private func apply(_ outcome: CollectionAssignOutcome) {
        if let message = CollectionDisplay.message(for: outcome, targetName: LedgerStore.Collections.dailyName) {
            showToast(message)
            UINotificationFeedbackGenerator().notificationOccurred(outcome.savedMessage ? .success : .error)
        }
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

private extension CollectionAssignOutcome {
    var savedMessage: Bool {
        if case .saved(let moved, _) = self { return moved > 0 }
        return false
    }
}

// MARK: - 全部专项（推入页）

/// 全部专项：按年份分组（开始年，无开始日用创建年），每组一行合计；任何专项都能点进去。
struct AllCollectionsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.appTheme) private var theme
    @Query private var collections: [SpendingCollection]
    @Query(sort: \Transaction.transactionDate, order: .reverse) private var allTransactions: [Transaction]

    @State private var showCreate = false
    @State private var confirmDelete: SpendingCollection?
    @State private var toast: String?
    @State private var toastWork: DispatchWorkItem?

    private var calendar: Calendar { Calendar.current }
    private var entries: [LedgerEntry] { allTransactions.map(\.ledgerEntry) }
    private var totals: CollectionBreakdown {
        LedgerAggregator.collectionBreakdown(of: entries)
    }

    private struct YearGroup: Identifiable {
        let year: Int
        let rows: [CollectionMath.Record]
        let amounts: [UUID: CollectionBucketTotals]
        var id: Int { year }
        var totalCents: Int64 {
            rows.reduce(Int64(0)) { sum, record in
                let (added, overflow) = sum.addingReportingOverflow(amounts[record.id]?.netCents ?? 0)
                return overflow ? sum : added
            }
        }
    }

    /// 年份分组（新 → 旧）；组内按首页同款排序。
    private var groups: [YearGroup] {
        let now = Date()
        let records = collections.map(\.record)
        let ordered = CollectionMath.ordered(records, now: now, calendar: calendar)
        var byYear: [Int: [CollectionMath.Record]] = [:]
        for record in ordered {
            byYear[CollectionMath.year(of: record, calendar: calendar), default: []].append(record)
        }
        var amounts: [UUID: CollectionBucketTotals] = [:]
        for (id, bucket) in totals.special { amounts[id] = bucket }
        return byYear.keys.sorted(by: >).map { year in
            YearGroup(year: year, rows: byYear[year] ?? [], amounts: amounts)
        }
    }

    var body: some View {
        Group {
            if collections.isEmpty {
                emptyState
            } else {
                list
            }
        }
        .background { ThemePageBackground() }
        .navigationTitle("全部专项")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showCreate = true } label: {
                    Image(systemName: "plus")
                }
                .accessibilityIdentifier("col.all.add")
                .accessibilityLabel("新建专项")
            }
        }
        .sheet(isPresented: $showCreate) {
            CollectionEditSheet(editing: nil) { _ in }
        }
        .confirmationDialog("删除「\(confirmDelete?.name ?? "")」？",
                            isPresented: Binding(get: { confirmDelete != nil },
                                                 set: { if !$0 { confirmDelete = nil } }),
                            titleVisibility: .visible) {
            Button("删除专项（账目回到日常）", role: .destructive) {
                if let collection = confirmDelete {
                    let name = collection.name
                    let ok = LedgerStore.Collections.delete(collection, context: context)
                    showToast(ok ? "已删除「\(name)」，账目回到日常开销" : "删除失败，请重试")
                }
                confirmDelete = nil
            }
            Button("取消", role: .cancel) { confirmDelete = nil }
        } message: {
            Text("账目不会被删除，只是回到日常开销。")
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
                    .accessibilityIdentifier("col.all.toast")
            }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("还没有专项", systemImage: "sparkles")
        } description: {
            Text("旅行、演出、装修……把一次性的花费单独算，日常就好看了。")
        } actions: {
            Button("新建专项") { showCreate = true }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("col.all.empty.add")
        }
    }

    private var list: some View {
        List {
            ForEach(groups) { group in
                Section {
                    ForEach(group.rows, id: \.id) { record in
                        row(record, amounts: group.amounts)
                    }
                } header: {
                    HStack {
                        Text("\(String(group.year)) 年 · \(group.rows.count) 个专项")
                        Spacer()
                        Text("合计 \(MoneyFormatter.string(cents: group.totalCents))")
                            .monospacedDigit()
                    }
                } footer: {
                    Text("合计是这些专项的全部净支出（不限于这一年内花的）。")
                }
                .themeListRow()
            }
        }
        .themeListScrollBackground()
    }

    private func row(_ record: CollectionMath.Record,
                     amounts: [UUID: CollectionBucketTotals]) -> some View {
        let now = Date()
        let status = CollectionMath.status(of: record, now: now, calendar: calendar)
        let dateText = CollectionMath.dateText(start: record.startDate, end: record.endDate,
                                               now: now, calendar: calendar) ?? "长期"
        let amount = amounts[record.id]?.netCents ?? 0
        return NavigationLink {
            if let collection = collections.first(where: { $0.uuid == record.id }) {
                CollectionDetailView(collection: collection)
            }
        } label: {
            HStack(spacing: DS.s3) {
                CollectionIcon(symbol: symbol(for: record), size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(record.name)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                    HStack(spacing: DS.s1) {
                        Text(dateText)
                            .foregroundStyle(.secondary)
                        if status != .ongoing {
                            Text("· \(CollectionDisplay.statusText(status))")
                                .foregroundStyle(CollectionDisplay.statusColor(status, theme: theme))
                        } else {
                            Text("· \(CollectionDisplay.statusText(status))")
                                .fontWeight(.semibold)
                                .foregroundStyle(CollectionDisplay.statusColor(status, theme: theme))
                        }
                    }
                    .font(.caption)
                    .monospacedDigit()
                }
                Spacer(minLength: DS.s2)
                Text(MoneyFormatter.string(cents: amount))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
            .padding(.vertical, 2)
        }
        // 行卡随主题：挂在 NavigationLink 本体（label 内部的 listRowBackground 传不到行上，回落系统白）。
        .themeListRow()
        .contextMenu {
            Button(role: .destructive) {
                confirmDelete = collections.first { $0.uuid == record.id }
            } label: {
                Label("删除专项", systemImage: "trash")
            }
        }
        .accessibilityIdentifier("col.all.row")
    }

    /// 图标在模型上、纯逻辑投影里没有：按 id 回查；找不到（不应发生）回退通用图标。
    private func symbol(for record: CollectionMath.Record) -> String {
        collections.first { $0.uuid == record.id }?.displaySymbol ?? SpendingCollection.defaultSymbol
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

// MARK: - 单选集合（记账页 / 账目详情共用）

/// 「日常开销 + 全部专项」单选。选中即回调并关闭；与 CollectionTargetSheet（批量直移）的差别是
/// 这里只改一个选择值，不落库——落库由调用方在保存账目时一并完成。
struct CollectionRadioSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme
    @Query private var collections: [SpendingCollection]
    @Binding var selection: UUID?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    radioRow(id: nil as UUID?, name: LedgerStore.Collections.dailyName,
                             symbol: "sun.max.fill", color: theme.palette.brand)
                    ForEach(collections) { collection in
                        radioRow(id: collection.uuid, name: collection.name,
                                 symbol: collection.displaySymbol,
                                 color: theme.palette.accentOchre)
                    }
                } footer: {
                    Text("一笔支出只属于一个集合；日常 = 没归入任何专项的支出。")
                }
            }
            .themeListScrollBackground()
            .navigationTitle("选择集合")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                        .accessibilityIdentifier("col.radio.cancel")
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func radioRow(id: UUID?, name: String, symbol: String, color: Color) -> some View {
        let isSelected = selection == id
        return Button {
            selection = id
            UISelectionFeedbackGenerator().selectionChanged()
            dismiss()
        } label: {
            HStack(spacing: DS.s3) {
                CollectionIcon(symbol: symbol, size: 32, color: color)
                Text(name)
                    .font(.subheadline)
                    .lineLimit(1)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.palette.brand)
                        .accessibilityHidden(true)
                }
            }
            .themeListRow()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier("col.radio.row")
    }
}

// MARK: - 挑账目加入专项（专项侧）

/// 从日常开销里多选账目加入专项（专项详情「添加账目」、新建后衔接同一张）。
/// 默认候选范围 = CollectionMath.candidateRange（开始/创建日前 30 天 → 结束日次日或今天），可改；绝不自动加入。
struct CollectionAddSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme
    let collection: SpendingCollection
    /// 完成回调（带结果消息，供调用方 toast）。
    var onFinished: (String?) -> Void

    @Query(sort: \Transaction.transactionDate, order: .reverse) private var allTransactions: [Transaction]

    @State private var rangeStart = Calendar.current.startOfDay(for: Date())
    @State private var rangeEnd = Calendar.current.startOfDay(for: Date())
    @State private var selected: Set<UUID> = []
    @State private var didPrefill = false
    @State private var message: String?
    /// 已提交：收起动画期间再点「加入集合」不会重复提交（2026-11-27 用户反馈同款防护）。
    @State private var isCommitting = false

    private var calendar: Calendar { Calendar.current }

    /// 候选 = 时间范围内、还没归入任何专项的支出（不计入统计的除外）。
    private var candidates: [Transaction] {
        allTransactions.filter { txn in
            guard txn.type == .expense, !txn.isExcludedFromStats, txn.collectionUUID == nil else { return false }
            return txn.transactionDate >= rangeStart && txn.transactionDate < endExclusive
        }
    }

    private var endExclusive: Date {
        calendar.date(byAdding: .day, value: 1, to: rangeEnd) ?? rangeEnd
    }

    /// 有效选择 = 仍出现在当前候选里的行（打开期间被删/被改的行不再计入，Arena 复审 P1-9）。
    private var selectedCandidates: [Transaction] {
        candidates.filter { selected.contains($0.uuid) }
    }

    private var selectedCents: Int64 {
        selectedCandidates.reduce(Int64(0)) { sum, txn in
            let (added, overflow) = sum.addingReportingOverflow(txn.amountCents)
            return overflow ? sum : added
        }
    }

    var body: some View {
        NavigationStack {
            List {
                rangeSection
                Section {
                    if candidates.isEmpty {
                        Text("这个时间范围里没有待挑的日常支出。可以放宽范围，或直接在记账时选择这个专项。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .themeListRow()
                    } else {
                        ForEach(candidates) { txn in
                            candidateRow(txn)
                        }
                    }
                } header: {
                    HStack {
                        Text("日常开销 · \(candidates.count) 笔")
                        Spacer()
                        Button(selected.count == candidates.count && !candidates.isEmpty ? "取消全选" : "全选") {
                            toggleSelectAll()
                        }
                        .font(.footnote.weight(.medium))
                        .disabled(candidates.isEmpty)
                        .accessibilityIdentifier("col.add.selectAll")
                    }
                } footer: {
                    Text("加入后这些账目不再算作日常；随时可以移回。")
                }
            }
            .themeListScrollBackground()
            .safeAreaInset(edge: .bottom) {
                bottomBar
            }
            .background { ThemePageBackground() }
            .navigationTitle("添加账目")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                        .accessibilityIdentifier("col.add.cancel")
                }
            }
            .onAppear(perform: prefill)
            .alert(message ?? "", isPresented: Binding(get: { message != nil },
                                                       set: { if !$0 { message = nil } })) {
                Button("好的", role: .cancel) {}
            }
        }
        .themeTabBar()
    }

    private func prefill() {
        guard !didPrefill else { return }
        didPrefill = true
        if let range = CollectionMath.candidateRange(for: collection.record, now: Date(), calendar: calendar) {
            rangeStart = range.start
            rangeEnd = calendar.startOfDay(for: range.end.addingTimeInterval(-1))
        } else {
            rangeStart = calendar.date(byAdding: .day, value: -CollectionMath.candidateLookbackDays,
                                       to: calendar.startOfDay(for: Date())) ?? Date()
            rangeEnd = calendar.startOfDay(for: Date())
        }
    }

    private var rangeSection: some View {
        Section {
            HStack(spacing: DS.s3) {
                DatePicker("从", selection: $rangeStart, displayedComponents: .date)
                DatePicker("到", selection: $rangeEnd, in: rangeStart..., displayedComponents: .date)
            }
            .font(.subheadline)
            .environment(\.locale, Locale(identifier: "zh_CN"))
            .themeListRow()
        } header: {
            Text("时间范围（可改）")
        }
    }

    private func toggleSelectAll() {
        if selected.count == candidates.count {
            selected.removeAll()
        } else {
            selected = Set(candidates.map(\.uuid))
        }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func candidateRow(_ txn: Transaction) -> some View {
        let isSelected = selected.contains(txn.uuid)
        return Button {
            if isSelected { selected.remove(txn.uuid) } else { selected.insert(txn.uuid) }
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            HStack(spacing: DS.s3) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? theme.palette.brand : Color(.tertiarySystemFill))
                    .accessibilityHidden(true)
                TransactionRowView(transaction: txn)
            }
            .themeListRow()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(txn.merchant ?? txn.categoryName ?? "支出") \(MoneyFormatter.digits(cents: txn.amountCents)) 元")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier("col.add.row")
    }

    /// 底部常驻操作条（safeAreaInset：列表滚到底也不会沉进 Tab 玻璃后面，Stage 29 同款）。
    private var bottomBar: some View {
        HStack {
            Text(selectedCandidates.isEmpty
                 ? "未选择账目"
                 : "已选 \(selectedCandidates.count) 笔 · \(MoneyFormatter.string(cents: selectedCents))")
                .font(.footnote.weight(.medium))
                .monospacedDigit()
            Spacer()
            Button("加入集合") { commit() }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, DS.s4)
                .padding(.vertical, DS.s2)
                .background(theme.palette.brand.opacity(selected.isEmpty ? 0.45 : 1),
                            in: Capsule())
                .foregroundStyle(theme.palette.onBrand)
                .disabled(selected.isEmpty)
                .accessibilityIdentifier("col.add.commit")
        }
        .padding(.horizontal, DS.s4)
        .padding(.vertical, DS.s2)
        .background(.bar)
    }

    private func commit() {
        guard !isCommitting else { return }
        // 只提交当前候选里仍可见的选择（范围调整后选中但不可见的行不算，Arena 复审 P1-9）
        let targets = selectedCandidates
        let outcome = LedgerStore.Collections.assign(targets, to: collection.uuid, context: context)
        if case .saved(let moved, _) = outcome, moved > 0 {
            // 复用统一文案：跳过数（收入/转账/不计入统计）一并如实展示
            isCommitting = true
            onFinished(CollectionDisplay.message(for: outcome, targetName: collection.name))
            dismiss()
        } else if let text = CollectionDisplay.message(for: outcome, targetName: collection.name) {
            message = text
        }
    }
}

// MARK: - 选择目标专项（日常 / 批量侧）

/// 把给定账目移到某个专项（日常页「移到专项」、收支页批量「移到专项」共用）。
/// 没有任何专项时给「新建」入口；目标在 sheet 打开期间被删除会如实报错。
struct CollectionTargetSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme
    /// 待归类的账目（调用方已取好引用）。
    let txns: [Transaction]
    /// 完成（带结果消息）；取消 / 关闭不回调，由本页自行 dismiss。
    var onFinished: (String?) -> Void

    @Query private var collections: [SpendingCollection]
    @State private var showCreate = false
    @State private var message: String?
    /// 已提交：收起动画期间再点同一行不会重复提交。
    @State private var isCommitting = false

    var body: some View {
        NavigationStack {
            List {
                if collections.isEmpty {
                    Section {
                        VStack(alignment: .leading, spacing: DS.s2) {
                            Text("还没有专项。先建一个，再把这 \(txns.count) 笔移进去。")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Button("新建专项") { showCreate = true }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .accessibilityIdentifier("col.target.empty.add")
                        }
                        .themeListRow()
                    }
                } else {
                    Section("移到哪个专项") {
                        ForEach(collections) { collection in
                            Button {
                                commit(to: collection)
                            } label: {
                                HStack {
                                    CollectionIcon(symbol: collection.displaySymbol, size: 32)
                                    Text(collection.name)
                                        .font(.subheadline)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .themeListRow()
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("col.target.row")
                        }
                    }
                }
                Section {
                    Button {
                        showCreate = true
                    } label: {
                        Label("新建专项…", systemImage: "plus.circle")
                            .font(.subheadline)
                    }
                    .accessibilityIdentifier("col.target.create")
                } footer: {
                    Text("只有支出能归入专项；收入、转账与「不计入统计」的账目会被跳过。")
                }
            }
            .themeListScrollBackground()
            .navigationTitle("移到专项")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                        .accessibilityIdentifier("col.target.cancel")
                }
            }
            .sheet(isPresented: $showCreate) {
                CollectionEditSheet(editing: nil) { created in
                    if let created {
                        // 建完直接把这批账目移进去（用户就是为此而来；不再二次弹候选）
                        let outcome = LedgerStore.Collections.assign(txns, to: created.uuid, context: context)
                        if case .saved(let moved, _) = outcome, moved > 0 {
                            onFinished("已把 \(moved) 笔移到「\(created.name)」")
                        } else {
                            message = CollectionDisplay.message(for: outcome, targetName: created.name)
                        }
                    }
                }
            }
            .alert(message ?? "", isPresented: Binding(get: { message != nil },
                                                       set: { if !$0 { message = nil } })) {
                Button("好的", role: .cancel) {}
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func commit(to collection: SpendingCollection) {
        guard !isCommitting else { return }
        let outcome = LedgerStore.Collections.assign(txns, to: collection.uuid, context: context)
        if case .saved(let moved, _) = outcome, moved > 0 {
            isCommitting = true
            onFinished("已把 \(moved) 笔移到「\(collection.name)」")
            dismiss()
        } else if let text = CollectionDisplay.message(for: outcome, targetName: collection.name) {
            message = text
        }
    }
}
