import SwiftUI
import SwiftData
import LedgerCore

/// 定期账单（Stage 17）：房租、会员订阅等固定周期支出，设一次按周期自动入账。
/// 入口 = 设置 → 记账 → 定期账单；到期入账在 App 启动/回前台时由 RecurringBills.processDueBills 完成。
struct BillsView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.modelContext) private var context
    @Query private var bills: [RecurringBill]
    @Query(sort: \Transaction.transactionDate, order: .reverse) private var transactions: [Transaction]

    @State private var showNew = false
    @State private var editingBill: RecurringBill?
    @State private var pendingDelete: RecurringBill?

    /// 定期账单统一用固定日历（公历 + Asia/Shanghai）：展示与入账同一自然日语义，
    /// 不随设备时区漂移（Arena 复审 P0，见 RecurringCalendar 注释）。
    private var calendar: Calendar { RecurringCalendar.current }

    /// 进行中账单在前、暂停在后，再按名称排。
    private var sortedBills: [RecurringBill] {
        bills.sorted {
            if $0.status != $1.status { return $0.status == .active }
            return $0.name.localizedCompare($1.name) == .orderedAscending
        }
    }

    /// 本月三口径（Arena 复审 P1 修正）：
    /// 已入账 = 本月定期来源交易实额合计（含手动改过金额的，反映真实入账）；
    /// 待入账 = 本月计划发生、尚未生成且未被删除的发生日金额之和（独立计算，非差额）；
    /// 预计 = 已入账 + 待入账（用户手动删除的期次与已暂停账单不计入）。
    private var monthOverview: (planned: Int64, booked: Int64, pending: Int64) {
        let now = Date()
        guard let range = LedgerAggregator.monthRange(
            year: calendar.component(.year, from: now),
            month: calendar.component(.month, from: now), calendar: calendar) else {
            return (0, 0, 0)
        }
        let monthEnd = range.end.addingTimeInterval(-1)
        let booked = transactions
            .filter { $0.source == .recurring && $0.transactionDate >= range.start && $0.transactionDate < range.end }
            .reduce(Int64(0)) { $0 + $1.amountCents }

        var pending: Int64 = 0
        // 已生成 key 按模板分组：同一天可能有多个账单发生，不能全局合并误判。
        var generatedByBill: [UUID: Set<String>] = [:]
        for txn in transactions where txn.source == .recurring {
            guard let billUUID = txn.recurringBillUUID, let key = txn.recurringOccurrenceKey else { continue }
            generatedByBill[billUUID, default: []].insert(key)
        }
        for bill in bills where bill.status == .active {
            let windowStart = calendar.startOfDay(for: max(bill.effectiveFrom, bill.startDate))
            let skipped = Set(bill.skippedKeys ?? [])
            let generated = generatedByBill[bill.uuid] ?? []
            let occurrences = RecurringEngine.occurrences(rule: bill.rule,
                                                          from: max(windowStart, range.start),
                                                          to: monthEnd,
                                                          calendar: calendar)
            for occurrence in occurrences {
                if let end = bill.endDate, occurrence > calendar.startOfDay(for: end) { continue }
                let key = RecurringEngine.dayKey(occurrence, calendar: calendar)
                if generated.contains(key) || skipped.contains(key) { continue }
                pending += bill.amountCents
            }
        }
        return (booked + pending, booked, pending)
    }

    /// 未来 7 天将扣费（不含今天——今天的在启动时已入账）；下界同入账窗口口径，
    /// 开始日期在未来的账单不提前出现在这里。
    private var upcoming: [(bill: RecurringBill, date: Date)] {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date()))!
        let horizon = calendar.date(byAdding: .day, value: 7, to: tomorrow)!
        var result: [(RecurringBill, Date)] = []
        for bill in bills where bill.status == .active {
            let windowStart = calendar.startOfDay(for: max(bill.effectiveFrom, bill.startDate))
            for date in RecurringEngine.occurrences(rule: bill.rule, from: max(tomorrow, windowStart), to: horizon, calendar: calendar) {
                if let end = bill.endDate, date > calendar.startOfDay(for: end) { continue }
                result.append((bill, date))
            }
        }
        return result.sorted { $0.1 < $1.1 }
    }

    var body: some View {
        Group {
            if bills.isEmpty {
                ContentUnavailableView("没有定期账单", systemImage: "repeat",
                                       description: Text("房租、会员订阅这类固定支出，设一次就能按周期自动记账。"))
            } else {
                list
            }
        }
        .background { ThemePageBackground() }
        .navigationTitle("定期账单")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showNew = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("新建定期账单")
            }
        }
        .sheet(isPresented: $showNew) {
            NavigationStack { BillEditSheet(existing: nil) }
                .presentationDetents([.large])
        }
        .sheet(item: $editingBill) { bill in
            NavigationStack { BillEditSheet(existing: bill) }
                .presentationDetents([.large])
        }
        .confirmationDialog("删除「\(pendingDelete?.name ?? "")」？",
                            isPresented: Binding(get: { pendingDelete != nil },
                                                 set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("删除定期账单", role: .destructive) {
                if let bill = pendingDelete {
                    LedgerStore.RecurringBills.deleteBill(bill, context: context)
                    UINotificationFeedbackGenerator().notificationOccurred(.warning)
                }
                pendingDelete = nil
            }
            Button("取消", role: .cancel) { pendingDelete = nil }
        } message: {
            let count = pendingDelete.map { LedgerStore.RecurringBills.transactions(of: $0, context: context).count } ?? 0
            Text("之后不再自动入账；已生成的 \(count) 笔历史账目会保留。")
        }
        .onAppear {
            // 从别页回到这里也兜底补一次（覆盖启动后长期挂后台的场景）。
            LedgerStore.RecurringBills.processDueBills(context: context)
        }
    }

    private var list: some View {
        List {
            if bills.count > 0 {
                overviewSection
            }
            if !upcoming.isEmpty {
                upcomingSection
            }
            billsSection
        }
        .themeListScrollBackground()
    }

    // MARK: 概览

    private var overviewSection: some View {
        let overview = monthOverview
        return Section {
            HStack(spacing: 0) {
                overviewCell("本月预计", overview.planned)
                Divider()
                overviewCell("已入账", overview.booked)
                Divider()
                overviewCell("待入账", overview.pending)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, DS.s2)
            .listRowBackground(Color.clear)
        } footer: {
            Text("预计 = 已入账 + 待入账，按整月计划口径；已暂停的账单与手动删除的期次不计入。")
        }
    }

    private func overviewCell(_ title: String, _ cents: Int64) -> some View {
        VStack(spacing: DS.s1) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(MoneyFormatter.string(cents: cents))
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: 即将扣费

    private var upcomingSection: some View {
        Section {
            ForEach(Array(upcoming.enumerated()), id: \.offset) { _, item in
                // 明细行统一可点： upcoming 行点开即对应定期账单的编辑页。
                Button { editingBill = item.bill } label: {
                    HStack(spacing: DS.s3) {
                        Text(relativeDayLabel(item.date))
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(theme.palette.brand)
                            .frame(width: 52, alignment: .leading)
                        Text(item.bill.name)
                            .lineLimit(1)
                        Spacer()
                        Text(MoneyFormatter.string(cents: item.bill.amountCents))
                            .font(theme.amountFont())
                            .monospacedDigit()
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .themeListRow()
            }
        } header: {
            Text("即将扣费（7 天内）")
        }
    }

    private func relativeDayLabel(_ date: Date) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: Date()), to: date).day ?? 0
        switch days {
        case 1: return "明天"
        case 2: return "后天"
        default: return "\(days)天后"
        }
    }

    // MARK: 账单列表

    private var billsSection: some View {
        Section {
            ForEach(sortedBills) { bill in
                Button { editingBill = bill } label: {
                    billRow(bill)
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) { pendingDelete = bill } label: {
                        Label("删除", systemImage: "trash")
                    }
                    Button {
                        togglePause(bill)
                    } label: {
                        Label(bill.status == .active ? "暂停" : "恢复",
                              systemImage: bill.status == .active ? "pause.circle" : "play.circle")
                    }
                    .tint(.gray)
                }
                .themeListRow()
            }
        } header: {
            Text("账单")
        }
    }

    private func billRow(_ bill: RecurringBill) -> some View {
        HStack(spacing: DS.s3) {
            CategoryIcon(categoryName: bill.categoryName, kind: .expense)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: DS.s1) {
                    Text(bill.name)
                        .font(.body)
                        .foregroundStyle(bill.status == .active ? .primary : .secondary)
                        .lineLimit(1)
                    if bill.status == .paused {
                        Text("已暂停")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.fill.quaternary, in: Capsule())
                    }
                }
                Text(rowSubtitle(bill))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: DS.s2)
            AmountText(cents: bill.amountCents,
                       color: bill.status == .active ? .primary : .secondary)
        }
        .padding(.vertical, 2)
    }

    private func rowSubtitle(_ bill: RecurringBill) -> String {
        var parts = [frequencyText(bill)]
        if bill.status == .active, let next = nextDisplayDate(bill) {
            parts.append("下次 \(TxnDisplay.dayTitle(for: next, calendar: calendar))")
        }
        return parts.joined(separator: " · ")
    }

    private func frequencyText(_ bill: RecurringBill) -> String {
        switch bill.rule.frequency {
        case .weekly:
            let symbols = ["日", "一", "二", "三", "四", "五", "六"]
            let index = (bill.weekday ?? 1) - 1
            return "每周\(symbols[index])"
        case .monthly:
            return "每月\(bill.dayOfMonth ?? 1)日"
        case .yearly:
            return "每年\(bill.month ?? 1)月\(bill.dayOfMonth ?? 1)日"
        }
    }

    /// 行内展示的下次入账：与入账窗口同下界（max(今天, 生效日, 开始日)），
    /// 不再出现早于开始日期的"下次"（真机反馈修复，逻辑在 LedgerStore.RecurringBills 可测）。
    private func nextDisplayDate(_ bill: RecurringBill) -> Date? {
        LedgerStore.RecurringBills.nextDisplayDate(of: bill, calendar: calendar)
    }

    private func togglePause(_ bill: RecurringBill) {
        if bill.status == .active {
            LedgerStore.RecurringBills.pause(bill)
        } else {
            LedgerStore.RecurringBills.resume(bill)
            LedgerStore.RecurringBills.processDueBills(context: context)
        }
        try? context.save()
        UISelectionFeedbackGenerator().selectionChanged()
    }
}

// MARK: - 创建 / 编辑

/// 定期账单表单（新增/复用）。周期结构（周期/扣费日/开始日期）改动会让补账窗口前移到当天，
/// 已生成的历史账目不受任何编辑影响。
struct BillEditSheet: View {
    @Environment(\.appTheme) private var theme
    let existing: RecurringBill?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var categories: [Category]
    @Query private var accounts: [Account]

    @State private var name = ""
    @State private var amountText = ""
    @State private var categoryName: String?
    @State private var accountName: String?
    @State private var note = ""
    @State private var frequency: BillFrequency = .monthly
    @State private var weekday = 2          // 周一
    @State private var dayOfMonth = 1
    @State private var monthOfYear = 1
    @State private var startDate = Date()
    @State private var inputError: String?

    /// 与入账同一固定日历（RecurringCalendar），「下一期」预览与实际补账口径一致。
    private var calendar: Calendar { RecurringCalendar.current }

    private var expenseCategories: [Category] {
        categories.filter { $0.kindRaw == TxnType.expense.rawValue && !$0.isHidden }
            .sorted { $0.sortOrder < $1.sortOrder }
    }

    private var shownAccounts: [Account] {
        accounts.filter { !$0.isHidden }.sorted { $0.sortOrder < $1.sortOrder }
    }

    private var rule: RecurringRule {
        switch frequency {
        case .weekly: return .weekly(weekday)
        case .monthly: return .monthly(dayOfMonth)
        case .yearly: return .yearly(month: monthOfYear, day: dayOfMonth)
        }
    }

    /// 新建时随周期变化给出「下一个扣费日」作为默认开始日期；编辑时不打扰用户已选日期。
    private func refreshDefaultStartDate() {
        guard existing == nil else { return }
        startDate = RecurringEngine.nextOccurrence(rule: rule, onOrAfter: Date(), calendar: calendar) ?? Date()
    }

    var body: some View {
        Form {
            Section {
                TextField("名称（如：房租、iCloud）", text: $name)
                TextField("金额（元）", text: $amountText)
                    .keyboardType(.decimalPad)
                    .monospacedDigit()
                Picker("分类", selection: $categoryName) {
                    Text("未分类").tag(String?.none)
                    ForEach(expenseCategories) { category in
                        Text(category.name).tag(String?.some(category.name))
                    }
                }
                Picker("账户", selection: $accountName) {
                    Text("不选").tag(String?.none)
                    ForEach(shownAccounts) { account in
                        Text(account.name).tag(String?.some(account.name))
                    }
                }
                TextField("备注（可选）", text: $note)
            } header: {
                Text("基本信息")
            }
            .themeListRow()

            Section {
                Picker("重复周期", selection: $frequency) {
                    Text("每周").tag(BillFrequency.weekly)
                    Text("每月").tag(BillFrequency.monthly)
                    Text("每年").tag(BillFrequency.yearly)
                }
                .onChange(of: frequency) { _, _ in refreshDefaultStartDate() }
                switch frequency {
                case .weekly:
                    Picker("扣费日", selection: $weekday) {
                        Text("周一").tag(2)
                        Text("周二").tag(3)
                        Text("周三").tag(4)
                        Text("周四").tag(5)
                        Text("周五").tag(6)
                        Text("周六").tag(7)
                        Text("周日").tag(1)
                    }
                    .onChange(of: weekday) { _, _ in refreshDefaultStartDate() }
                case .monthly:
                    Picker("扣费日", selection: $dayOfMonth) {
                        ForEach(1...31, id: \.self) { day in
                            Text("每月\(day)日").tag(day)
                        }
                    }
                    .onChange(of: dayOfMonth) { _, _ in refreshDefaultStartDate() }
                case .yearly:
                    Picker("月份", selection: $monthOfYear) {
                        ForEach(1...12, id: \.self) { m in
                            Text("\(m)月").tag(m)
                        }
                    }
                    .onChange(of: monthOfYear) { _, _ in refreshDefaultStartDate() }
                    Picker("日期", selection: $dayOfMonth) {
                        ForEach(1...31, id: \.self) { day in
                            Text("\(day)日").tag(day)
                        }
                    }
                    .onChange(of: dayOfMonth) { _, _ in refreshDefaultStartDate() }
                }
                DatePicker("开始日期", selection: $startDate, displayedComponents: .date)
                    .environment(\.locale, Locale(identifier: "zh_CN"))
            } header: {
                Text("周期")
            } footer: {
                Text(nextPreview + "开始日期之前的账单不会补记；31 日在小月自动按月末入账。")
            }
            .themeListRow()

            if let inputError {
                Text(inputError)
                    .font(.footnote)
                    .foregroundStyle(theme.palette.overspend)
                    .themeListRow()
            }
        }
        .themeListScrollBackground()
        .background { ThemePageBackground() }
        .navigationTitle(existing == nil ? "新建定期账单" : "编辑定期账单")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("取消") { dismiss() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("保存") { save() }
                    .fontWeight(.semibold)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .onAppear {
            if let bill = existing {
                name = bill.name
                amountText = MoneyFormatter.digits(cents: bill.amountCents)
                categoryName = bill.categoryName
                accountName = bill.accountName
                note = bill.note ?? ""
                let stored = bill.rule
                frequency = stored.frequency
                weekday = stored.weekday ?? 2
                dayOfMonth = stored.dayOfMonth ?? 1
                monthOfYear = stored.month ?? 1
                startDate = bill.startDate
            } else {
                refreshDefaultStartDate()
            }
        }
    }

    private var nextPreview: String {
        guard let next = RecurringEngine.nextOccurrence(rule: rule, onOrAfter: max(startDate, Date()),
                                                        calendar: calendar) else { return "" }
        return "下一期 \(TxnDisplay.dayTitle(for: next, calendar: calendar))。"
    }

    private func save() {
        let finalName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let cents = MoneyParser.parse(amountText), cents > 0 else {
            inputError = "请填写大于 0 的金额。"
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }
        inputError = nil

        if let bill = existing {
            bill.name = finalName
            bill.amountCents = cents
            bill.categoryName = categoryName
            bill.accountName = accountName
            bill.note = note.isEmpty ? nil : note
            let oldRule = bill.rule
            let oldStart = bill.startDate
            bill.rule = rule
            bill.startDate = calendar.startOfDay(for: startDate)
            bill.updatedAt = Date()
            // 周期结构变了才前移补账窗口；只改金额/分类不动窗口，避免丢该补的账。
            if oldRule != rule || oldStart != bill.startDate {
                LedgerStore.RecurringBills.applyScheduleEdit(bill)
            }
        } else {
            let bill = RecurringBill(name: finalName, amountCents: cents,
                                     categoryName: categoryName, accountName: accountName,
                                     note: note.isEmpty ? nil : note,
                                     frequency: frequency, weekday: weekday,
                                     dayOfMonth: dayOfMonth, month: monthOfYear,
                                     startDate: calendar.startOfDay(for: startDate))
            context.insert(bill)
        }
        try? context.save()
        // 新建当天即到期、或编辑后窗口内有缺口，这里立刻补齐。
        LedgerStore.RecurringBills.processDueBills(context: context)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        dismiss()
    }
}
