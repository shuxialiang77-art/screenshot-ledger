import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import LedgerCore

/// 设置（spec §35 + UI 方案 §4.5）：信任卡 + 安全 / 记账偏好 / 数据 / 关于。
/// 把「本机隐私」从克制变成品牌资产（信任卡），把「无云」变成可恢复的本地备份（一等公民）。
struct SettingsView: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppLockController.self) private var appLock
    @Environment(\.modelContext) private var context
    @Query(sort: \Transaction.transactionDate, order: .reverse) private var transactions: [Transaction]
    @Query private var budgets: [Budget]
    @Query private var merchantRules: [MerchantRule]
    @Query private var accounts: [Account]
    @Query private var recurringBills: [RecurringBill]
    @Query private var savingsPlans: [SavingsPlan]
    @Query private var savingsContributions: [SavingsContribution]
    @Query private var moodRecords: [MoodRecord]
    @Query private var wishes: [Wish]
    @Query private var wishDeposits: [WishDeposit]
    @Query private var collections: [SpendingCollection]
    @Query private var merchantGroupRules: [MerchantGroupRule]

    @AppStorage("quickOpen") private var quickOpen = false
    @AppStorage("netExpenseMode") private var netExpenseMode = true
    @AppStorage("weekStartMonday") private var weekStartMonday = true
    @AppStorage("calendarAmountMode") private var calendarAmountMode = true
    /// 发薪日（Stage 44 安全可花）：0 = 未设置，功能整体隐藏。
    @AppStorage(PaydaySetting.defaultsKey) private var payDay = 0

    @State private var exportURL: URL?
    @State private var backupURL: URL?
    /// C8 修复（2026-12-10 交互审查）：CSV/JSON 导出失败此前完全静默（返回 nil 无反馈）。
    @State private var exportErrorMessage: String?
    @State private var showImporter = false
    @State private var pendingRestore: BackupStore.Backup?
    @State private var importErrorMessage: String?
    @State private var restoreDoneMessage: String?
    @State private var confirmClear = false
    @State private var lockFailureHint = false

    var body: some View {
        NavigationStack {
            List {
                trustCard

                Section("安全") {
                    Toggle("Face ID 锁", isOn: Binding(
                        get: { appLock.appLockEnabled },
                        set: { newValue in
                            Task {
                                if newValue {
                                    let ok = await appLock.tryEnableLock()
                                    lockFailureHint = !ok
                                } else {
                                    appLock.disableLock()
                                }
                            }
                        }))
                    if lockFailureHint {
                        Text("未能通过验证，请确认设备已设置 Face ID 或锁屏密码。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .themeListRow()

                Section {
                    Toggle("秒开：启动直达截图记账", isOn: $quickOpen)
                    Toggle("统计按净支出（扣除关联退款）", isOn: $netExpenseMode)
                    Picker("日历周起始日", selection: $weekStartMonday) {
                        Text("周一").tag(true)
                        Text("周日").tag(false)
                    }
                    Picker("日历显示", selection: $calendarAmountMode) {
                        Text("金额").tag(true)
                        Text("圆点").tag(false)
                    }
                } header: {
                    Text("记账偏好")
                } footer: {
                    Text("净支出口径影响首页、统计与预算：退款从原支出中抵扣。")
                }
                .themeListRow()

                Section {
                    NavigationLink("定期账单") { BillsView() }
                    NavigationLink("我的账户") { AccountsView() }
                    NavigationLink("分类管理") { CategoryManagerView() }
                    NavigationLink("商户合并") { MerchantMergeManageView() }
                    NavigationLink("月预算") { BudgetView() }
                    Picker("发薪日", selection: $payDay) {
                        Text("未设置").tag(0)
                        ForEach(1...31, id: \.self) { day in
                            Text("每月 \(day) 日").tag(day)
                        }
                    }
                    .pickerStyle(.menu)
                    NavigationLink("快捷指令设置") { ShortcutGuideView() }
                } header: {
                    Text("记账")
                } footer: {
                    Text("发薪日用于计算「安全可花」：从最近一次发薪日到下一次发薪日，随时回答还能花多少。31 日在小月自动按月末算；未设置时首页不显示安全可花。")
                }
                .themeListRow()

                Section("外观") {
                    NavigationLink {
                        ThemePickerView()
                    } label: {
                        Label("主题", systemImage: "paintpalette")
                    }
                }
                .themeListRow()

                Section("小组件") {
                    NavigationLink {
                        WidgetSettingsView()
                    } label: {
                        Label("桌面小组件", systemImage: "square.grid.2x2")
                    }
                }
                .themeListRow()

                Section {
                    NavigationLink {
                        ImportView()
                    } label: {
                        Label("账单导入", systemImage: "tray.and.arrow.down")
                    }
                    .accessibilityIdentifier("import.entry")
                    Button("导出账本 CSV") {
                        // C8 修复：失败（磁盘满等）不再静默，给出可读错误并留在本页。
                        if let url = CSVExporter.export(transactions: transactions,
                                                        collectionNames: collectionNames) {
                            exportURL = url
                        } else {
                            exportErrorMessage = "CSV 文件无法写入本机（可能是存储空间已满）。请清理存储空间后重试。"
                        }
                    }
                    if let exportURL {
                        ShareLink(item: exportURL) {
                            Label("分享导出的 CSV", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button("导出完整备份（JSON）") {
                        if let url = BackupStore.export(transactions: transactions,
                                                        budgets: budgets,
                                                        rules: merchantRules,
                                                        accounts: accounts,
                                                        recurringBills: recurringBills,
                                                        savingsPlans: savingsPlans,
                                                        savingsContributions: savingsContributions,
                                                        moodRecords: moodRecords,
                                                        wishes: wishes,
                                                        wishDeposits: wishDeposits,
                                                        collections: collections,
                                                        merchantGroupRules: merchantGroupRules) {
                            backupURL = url
                        } else {
                            exportErrorMessage = "备份文件无法写入本机（可能是存储空间已满）。请清理存储空间后重试。"
                        }
                    }
                    if let backupURL {
                        ShareLink(item: backupURL) {
                            Label("分享备份文件", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button("从备份恢复…") { showImporter = true }
                    if let restoreDoneMessage {
                        Text(restoreDoneMessage)
                            .font(.footnote)
                            .foregroundStyle(theme.palette.income)
                    }
                    Button("清空所有数据", role: .destructive) { confirmClear = true }
                } header: {
                    Text("数据")
                } footer: {
                    Text("数据只保存在本机，没有云端备份。完整备份 JSON 可随时恢复全部账目、预算、商户记忆、定期账单、储蓄计划、愿望与专项；CSV 适合在 Excel 里查看。")
                }
                .themeListRow()

                Section("关于") {
                    LabeledContent("版本", value: appVersion)
                    NavigationLink("隐私说明") { PrivacyNoteView() }
                }
                .themeListRow()
            }
            .themeListScrollBackground()
            .background { ThemePageBackground() }
            .navigationTitle("设置")
            .confirmationDialog("清空所有账目数据？", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("清空所有数据", role: .destructive) {
                    DemoData.clearAll(context: context)
                    UINotificationFeedbackGenerator().notificationOccurred(.warning)
                }
                Button("取消", role: .cancel) {}
            } message: {
                // C3 修复（2026-12-10 交互审查）：原文案漏列心情/愿望/省入/专项/商户合并，
                // 实际 clearAll 删 11 类模型——破坏性确认必须与真实删除范围一致。
                Text("将删除全部账目、预算、商户记忆、定期账单、储蓄计划与存入记录、心情打卡、愿望与省入、专项集合、商户合并规则，且无法恢复。分类与账户不会被删除。")
            }
            .alert("导出失败", isPresented: Binding(
                get: { exportErrorMessage != nil },
                set: { if !$0 { exportErrorMessage = nil } })) {
                Button("好的", role: .cancel) {}
            } message: {
                Text(exportErrorMessage ?? "")
            }
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: [.json],
                          allowsMultipleSelection: false) { result in
                handleImport(result)
            }
            .alert("备份文件无法读取", isPresented: Binding(
                get: { importErrorMessage != nil },
                set: { if !$0 { importErrorMessage = nil } })) {
                Button("好的", role: .cancel) {}
            } message: {
                Text(importErrorMessage ?? "")
            }
            .sheet(item: Binding(
                get: { pendingRestore.map { RestorePreview(backup: $0) } },
                set: { pendingRestore = $0?.backup })) { preview in
                restoreSheet(preview.backup)
            }
        }
    }

    /// 专项 id → 名称（CSV 集合列）。
    private var collectionNames: [UUID: String] {
        Dictionary(uniqueKeysWithValues: collections.map { ($0.uuid, $0.name) })
    }

    private var trustCard: some View {
        Section {
            VStack(alignment: .leading, spacing: DS.s2) {
                Label {
                    Text("数据只存在这台 iPhone")
                        .font(.headline)
                } icon: {
                    Image(systemName: "lock.iphone.fill")
                        .foregroundStyle(theme.palette.brand)
                }
                Text("没有服务器、没有账号、没有第三方 SDK。支付截图识别后立即释放，数据随时可导出带走。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, DS.s2)
            .themeListRow()
        }
    }

    // MARK: - 备份恢复

    private struct RestorePreview: Identifiable {
        let id = UUID()
        let backup: BackupStore.Backup
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else { return }
        let secured = url.startAccessingSecurityScopedResource()
        defer { if secured { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            guard let backup = BackupStore.decode(data) else {
                importErrorMessage = "这不是本 App 导出的备份文件（或版本不匹配）。"
                return
            }
            pendingRestore = backup
        } catch {
            importErrorMessage = "文件读取失败，请重试。"
        }
    }

    /// 备份恢复确认 sheet（internal 以便 DEBUG 无头路由直达做视觉审查；普通流程走 fileImporter）。
    func restoreSheet(_ backup: BackupStore.Backup) -> some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: DS.s5) {
                Label {
                    Text(BackupStore.summary(of: backup))
                        .font(.subheadline.weight(.medium))
                } icon: {
                    Image(systemName: "tray.and.arrow.down.fill")
                        .foregroundStyle(theme.palette.brand)
                }
                Text("恢复方式：按条目合并。已有记录会被备份内容更新，缺失的记录会补进来，不会删除任何现有数据。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    let result = BackupStore.restoreReported(backup, context: context)
                    if result.saveFailed {
                        restoreDoneMessage = "恢复失败（存储空间可能不足），数据未改动，请重试。"
                        UINotificationFeedbackGenerator().notificationOccurred(.error)
                    } else {
                        var message = "已恢复：新增 \(result.inserted) 条，更新 \(result.updated) 条。"
                        if result.orphanedCollectionReferences > 0 {
                            message += "另有 \(result.orphanedCollectionReferences) 笔账目引用的专项在备份和本机都不存在，已归回日常开销。"
                        }
                        restoreDoneMessage = message
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        pendingRestore = nil
                    }
                } label: {
                    Text("开始恢复")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            .padding(DS.s6)
            .background { ThemePageBackground() }
            .navigationTitle("从备份恢复")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { pendingRestore = nil }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

struct PrivacyNoteView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.s4) {
                point(symbol: "iphone", title: "数据只在本机",
                      text: "所有账目保存在这台 iPhone 上，没有服务器、没有云同步。")
                point(symbol: "doc.text.viewfinder", title: "截图即用即弃",
                      text: "支付截图只在识别的一瞬间存在于内存中，识别完成立即释放，不会保存副本。识别出的文字也不会写入任何文件或日志。")
                point(symbol: "lock.shield", title: "Face ID 只用来锁门",
                      text: "Face ID 仅用于打开账本时的身份验证，由系统完成，本 App 无法接触任何生物信息。")
                point(symbol: "square.and.arrow.up", title: "数据随时可以带走",
                      text: "你可以随时导出 CSV 查看，或导出完整备份 JSON，换机时从备份恢复。")
            }
            .padding(DS.s5)
        }
        .navigationTitle("隐私说明")
        .navigationBarTitleDisplayMode(.inline)
        .background { ThemePageBackground() }
    }

    private func point(symbol: String, title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            Label(title, systemImage: symbol)
                .font(.headline)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - 分类管理（钱迹对标 docs/03 P0-2：增删改 / 图标 / 拖动排序 / 隐藏 / 删除归「其他」）

struct CategoryManagerView: View {
    @Environment(\.modelContext) private var context
    @Query private var allCategories: [Category]

    @State private var kind: TxnType = .expense
    @State private var editingCategory: Category?
    @State private var showNew = false
    @State private var pendingDelete: Category?
    @State private var pendingDeleteUsage = 0

    private var visible: [Category] {
        allCategories
            .filter { $0.kindRaw == kind.rawValue && !$0.isHidden }
            .sorted { $0.sortOrder < $1.sortOrder }
    }

    private var hidden: [Category] {
        allCategories
            .filter { $0.kindRaw == kind.rawValue && $0.isHidden }
            .sorted { $0.sortOrder < $1.sortOrder }
    }

    var body: some View {
        List {
            Section {
                ThemeSegmentedPicker(label: "类型", selection: $kind,
                                     options: [
                                         .init(value: TxnType.expense, title: "支出分类"),
                                         .init(value: TxnType.income, title: "收入分类"),
                                     ])
                .listRowBackground(Color.clear)
            } footer: {
                Text("点右上「编辑」后拖动调整记账页分类顺序；左滑可隐藏或删除。隐藏的分类不再出现在记账选择里，历史账单不受影响。")
            }

            Section {
                ForEach(visible) { category in
                    row(category)
                }
                .onMove(perform: move)
            } header: {
                Text("使用中")
            }
            .themeListRow()

            if !hidden.isEmpty {
                Section("已隐藏") {
                    ForEach(hidden) { category in
                        row(category)
                    }
                }
                .themeListRow()
            }
        }
        .themeListScrollBackground()
        .background { ThemePageBackground() }
        .navigationTitle("分类管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { EditButton() }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showNew = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("新建分类")
            }
        }
        .sheet(isPresented: $showNew) {
            NavigationStack {
                CategoryEditSheet(kind: kind, existing: nil)
            }
            .presentationDetents([.large])
        }
        .sheet(item: $editingCategory) { category in
            NavigationStack {
                CategoryEditSheet(kind: TxnType(rawValue: category.kindRaw) ?? .expense,
                                  existing: category)
            }
            .presentationDetents([.large])
        }
        .confirmationDialog("删除「\(pendingDelete?.name ?? "")」？",
                            isPresented: Binding(get: { pendingDelete != nil },
                                                 set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("删除分类", role: .destructive) {
                if let name = pendingDelete?.name {
                    LedgerStore.CategoryCascade.delete(name: name, context: context)
                    if let object = pendingDelete {
                        context.delete(object)
                        try? context.save()
                    }
                    UINotificationFeedbackGenerator().notificationOccurred(.warning)
                }
                pendingDelete = nil
            }
            Button("取消", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("该分类下有 \(pendingDeleteUsage) 笔账目，删除后将归入「其他」；相关分类预算一并删除，商户记忆改指「其他」。")
        }
    }

    private func row(_ category: Category) -> some View {
        Button {
            editingCategory = category
        } label: {
            HStack(spacing: DS.s3) {
                categoryIcon(category)
                Text(category.name)
                    .foregroundStyle(.primary)
                if category.isSystem {
                    Text("内置")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(.fill.quaternary, in: Capsule())
                }
                Spacer()
                if category.isHidden {
                    Text("已隐藏")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !category.isSystem {
                Button(role: .destructive) {
                    pendingDelete = category
                    pendingDeleteUsage = LedgerStore.CategoryCascade.usageCount(of: category.name, context: context)
                } label: {
                    Label("删除", systemImage: "trash")
                }
            }
            Button {
                category.isHidden.toggle()
                try? context.save()
                UISelectionFeedbackGenerator().selectionChanged()
            } label: {
                Label(category.isHidden ? "显示" : "隐藏",
                      systemImage: category.isHidden ? "eye" : "eye.slash")
            }
            .tint(.gray)
        }
    }

    /// 内置分类按名字映射取图，自定义分类读存储的 symbol；颜色同源。
    private func categoryIcon(_ category: Category) -> some View {
        let kind = TxnType(rawValue: category.kindRaw) ?? .expense
        let color = CategoryStyle.color(named: category.name, kind: kind)
        let symbolName = TxnDisplay.hasSystemSymbol(named: category.name, kind: kind)
            ? TxnDisplay.categorySymbol(named: category.name, kind: kind)
            : category.symbol
        return Image(systemName: symbolName)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: DS.categoryIconSize, height: DS.categoryIconSize)
            .background(color.opacity(0.15),
                        in: RoundedRectangle(cornerRadius: DS.cornerS, style: .continuous))
    }

    private func move(_ source: IndexSet, _ destination: Int) {
        var list = visible
        list.move(fromOffsets: source, toOffset: destination)
        LedgerStore.CategoryCascade.persistOrder(list, context: context)
    }
}

/// 分类编辑（新增/复用）：名称 + 图标宫格；改名级联同步历史账单/预算/商户记忆。
struct CategoryEditSheet: View {
    @Environment(\.appTheme) private var theme
    let kind: TxnType
    let existing: Category?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allCategories: [Category]

    @State private var name = ""
    @State private var symbol = AccountStyle.iconChoices[0]
    @State private var duplicateHint = false

    var body: some View {
        Form {
            Section {
                HStack(spacing: DS.s3) {
                    let color = CategoryStyle.color(named: name.isEmpty ? "未命名" : name, kind: kind)
                    Image(systemName: symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(color)
                        .frame(width: DS.categoryIconSize, height: DS.categoryIconSize)
                        .background(color.opacity(0.15),
                                    in: RoundedRectangle(cornerRadius: DS.cornerS, style: .continuous))
                    TextField("分类名称", text: $name)
                        .accessibilityIdentifier("category.name")
                }
                if duplicateHint {
                    Text("该名称已被使用，请换一个。")
                        .font(.footnote)
                        .foregroundStyle(theme.palette.overspend)
                }
            } footer: {
                Text("颜色按名称自动分配；已有账单不会受颜色影响。")
            }
            .themeListRow()

            Section("图标") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8),
                          spacing: DS.s2) {
                    ForEach(AccountStyle.iconChoices, id: \.self) { choice in
                        Button {
                            symbol = choice
                            UISelectionFeedbackGenerator().selectionChanged()
                        } label: {
                            Image(systemName: choice)
                                .font(.system(size: 16, weight: .semibold))
                                .frame(width: 34, height: 34)
                                .background(symbol == choice
                                            ? CategoryStyle.color(named: name.isEmpty ? "未命名" : name, kind: kind).opacity(0.18)
                                            : Color(.tertiarySystemFill),
                                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .foregroundStyle(symbol == choice
                                                 ? CategoryStyle.color(named: name.isEmpty ? "未命名" : name, kind: kind)
                                                 : Color.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .listRowBackground(Color.clear)
            }
        }
        .themeListScrollBackground()
        .background { ThemePageBackground() }
        .navigationTitle(existing == nil ? "新建分类" : "编辑分类")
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
            if let existing {
                name = existing.name
                symbol = existing.symbol
            }
        }
    }

    private var displayName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func save() {
        let finalName = displayName
        let duplicated = allCategories.contains {
            $0.uuid != existing?.uuid && $0.kindRaw == kind.rawValue && $0.name == finalName
        }
        if duplicated {
            duplicateHint = true
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }
        if let existing {
            let oldName = existing.name
            existing.symbol = symbol
            if oldName != finalName {
                existing.name = finalName
                LedgerStore.CategoryCascade.rename(from: oldName, to: finalName, context: context)
            } else {
                try? context.save()
            }
        } else {
            let maxOrder = allCategories
                .filter { $0.kindRaw == kind.rawValue }
                .map(\.sortOrder)
                .max() ?? -1
            context.insert(Category(name: finalName, symbol: symbol, kind: kind,
                                    sortOrder: maxOrder + 1, isSystem: false))
            try? context.save()
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        dismiss()
    }
}

// MARK: - 我的账户（钱迹对标 docs/03 P1-5：余额 + 净资产 + 初始余额 + 隐藏）

struct AccountsView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.modelContext) private var context
    @Query private var accounts: [Account]
    @Query(sort: \Transaction.transactionDate) private var transactions: [Transaction]

    @State private var editingAccount: Account?
    @State private var showNew = false
    @State private var showTransfer = false
    @State private var pendingDelete: Account?

    private var shownAccounts: [Account] {
        accounts.filter { !$0.isHidden }.sorted { $0.sortOrder < $1.sortOrder }
    }

    /// 全量余额字典（含隐藏账户的账目流），展示时只取未隐藏账户。
    private var balanceByName: [String: Int64] {
        let initials = Dictionary(uniqueKeysWithValues: accounts.map { ($0.name, $0.initialBalanceCents) })
        return AccountBalancer.balances(initials: initials,
                                        entries: transactions.map(\.ledgerEntry))
    }

    private var netAssets: Int64 {
        shownAccounts.reduce(Int64(0)) { total, account in
            total + (balanceByName[account.name] ?? 0)
        }
    }

    private var monthStart: Date? {
        LedgerAggregator.monthRange(year: Calendar.current.component(.year, from: Date()),
                                    month: Calendar.current.component(.month, from: Date()))
            .map { $0.start }
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: DS.s1) {
                    Text("净资产")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(MoneyFormatter.string(cents: netAssets))
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, DS.s2)
                .listRowBackground(Color.clear)
            } footer: {
                Text("余额 = 初始余额 + 收入 − 支出 + 转入 − 转出，随每笔记账实时更新。「不计入统计」的账目仍然影响余额——钱确实动过。")
            }

            Section {
                ForEach(shownAccounts) { account in
                    row(account)
                }
            } header: {
                Text("账户")
            }
            .themeListRow()

            Section {
                Button {
                    showNew = true
                } label: {
                    Label("新增账户", systemImage: "plus.circle")
                }
            } footer: {
                Text("信用卡等负债账户：初始余额填负数金额即可（净资产会相应减少）。")
            }
            .themeListRow()
        }
        .themeListScrollBackground()
        .background { ThemePageBackground() }
        .navigationTitle("我的账户")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showTransfer = true
                } label: {
                    Label("转账", systemImage: "arrow.left.arrow.right")
                }
            }
        }
        .sheet(isPresented: $showTransfer) {
            NavigationStack { ManualEntryView(showsCancel: false, initialType: .transfer) }
        }
        .sheet(isPresented: $showNew) {
            NavigationStack { AccountEditSheet(existing: nil) }
        }
        .sheet(item: $editingAccount) { account in
            NavigationStack { AccountEditSheet(existing: account) }
        }
        .confirmationDialog("删除账户「\(pendingDelete?.name ?? "")」？",
                            isPresented: Binding(get: { pendingDelete != nil },
                                                 set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("删除账户", role: .destructive) {
                if let object = pendingDelete {
                    context.delete(object)
                    try? context.save()
                    UINotificationFeedbackGenerator().notificationOccurred(.warning)
                }
                pendingDelete = nil
            }
            Button("取消", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("历史账单仍会保留该账户名，但它不再出现在账户列表与净资产中。内置账户不能删除，只能隐藏。")
        }
    }

    private func row(_ account: Account) -> some View {
        let balance = balanceByName[account.name] ?? account.initialBalanceCents
        let flows = AccountBalancer.accountFlows(name: account.name,
                                                 entries: transactions.map(\.ledgerEntry),
                                                 from: monthStart)
        return Button {
            editingAccount = account
        } label: {
            HStack(spacing: DS.s3) {
                Image(systemName: account.symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AccountStyle.color(named: account.name))
                    .frame(width: 36, height: 36)
                    .background(AccountStyle.color(named: account.name).opacity(0.15),
                                in: RoundedRectangle(cornerRadius: DS.cornerS, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: DS.s1) {
                        Text(account.name)
                            .font(.body)
                            .foregroundStyle(.primary)
                        if account.isSystem {
                            Text("内置")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(.fill.quaternary, in: Capsule())
                        }
                    }
                    Text("本月支出 \(MoneyFormatter.string(cents: flows.expense))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer()
                Text(MoneyFormatter.string(cents: balance))
                    .font(theme.amountFont())
                    .monospacedDigit()
                    .foregroundStyle(balance < 0 ? theme.palette.overspend : .primary)
            }
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !account.isSystem {
                Button(role: .destructive) {
                    pendingDelete = account
                } label: {
                    Label("删除", systemImage: "trash")
                }
            }
            Button {
                account.isHidden.toggle()
                try? context.save()
                UISelectionFeedbackGenerator().selectionChanged()
            } label: {
                Label(account.isHidden ? "显示" : "隐藏",
                      systemImage: account.isHidden ? "eye" : "eye.slash")
            }
            .tint(.gray)
        }
    }
}

/// 账户编辑（新增/复用）：名称 + 图标 + 初始余额（可选负债语义）。
struct AccountEditSheet: View {
    @Environment(\.appTheme) private var theme
    let existing: Account?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allAccounts: [Account]

    @State private var name = ""
    @State private var symbol = AccountStyle.iconChoices[12]
    @State private var balanceText = ""
    @State private var isDebt = false
    @State private var duplicateHint = false

    var body: some View {
        Form {
            Section {
                HStack(spacing: DS.s3) {
                    Image(systemName: symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AccountStyle.color(named: name.isEmpty ? "账户" : name))
                        .frame(width: 36, height: 36)
                        .background(AccountStyle.color(named: name.isEmpty ? "账户" : name).opacity(0.15),
                                    in: RoundedRectangle(cornerRadius: DS.cornerS, style: .continuous))
                    TextField("账户名称", text: $name)
                }
                if duplicateHint {
                    Text("已有同名账户。")
                        .font(.footnote)
                        .foregroundStyle(theme.palette.overspend)
                }
            }
            .themeListRow()

            Section {
                TextField("初始余额（元）", text: $balanceText)
                    .keyboardType(.decimalPad)
                    .monospacedDigit()
                Toggle("这是负债账户（信用卡等）", isOn: $isDebt)
            } header: {
                Text("初始余额")
            } footer: {
                Text(isDebt ? "将按负数初始余额计算，欠款越多净资产越少。" : "之后每一笔收支都会自动更新余额。")
            }
            .themeListRow()

            Section("图标") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8),
                          spacing: DS.s2) {
                    ForEach(AccountStyle.iconChoices, id: \.self) { choice in
                        Button {
                            symbol = choice
                            UISelectionFeedbackGenerator().selectionChanged()
                        } label: {
                            Image(systemName: choice)
                                .font(.system(size: 16, weight: .semibold))
                                .frame(width: 34, height: 34)
                                .background(symbol == choice
                                            ? AccountStyle.color(named: name.isEmpty ? "账户" : name).opacity(0.18)
                                            : Color(.tertiarySystemFill),
                                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .foregroundStyle(symbol == choice
                                                 ? AccountStyle.color(named: name.isEmpty ? "账户" : name)
                                                 : Color.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .listRowBackground(Color.clear)
            }
        }
        .themeListScrollBackground()
        .background { ThemePageBackground() }
        .navigationTitle(existing == nil ? "新增账户" : "编辑账户")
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
            if let existing {
                name = existing.name
                symbol = existing.symbol
                let cents = existing.initialBalanceCents
                isDebt = cents < 0
                balanceText = MoneyFormatter.digits(cents: abs(cents))
            }
        }
    }

    private func save() {
        let finalName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if allAccounts.contains(where: { $0.uuid != existing?.uuid && $0.name == finalName }) {
            duplicateHint = true
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }
        var initialCents: Int64 = 0
        if let cents = MoneyParser.parse(balanceText), cents > 0 {
            initialCents = isDebt ? -cents : cents
        }
        if let existing {
            let oldName = existing.name
            existing.symbol = symbol
            existing.initialBalanceCents = initialCents
            existing.name = finalName
            if oldName != finalName {
                LedgerStore.AccountCascade.rename(from: oldName, to: finalName, context: context)
            }
        } else {
            let maxOrder = allAccounts.map(\.sortOrder).max() ?? -1
            context.insert(Account(name: finalName, symbol: symbol, sortOrder: maxOrder + 1,
                                   isSystem: false, initialBalanceCents: initialCents))
        }
        try? context.save()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        dismiss()
    }
}
