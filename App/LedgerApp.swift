import SwiftUI
import SwiftData
import LedgerCore

@main
struct LedgerApp: App {
    @State private var appLock = AppLockController()
    private let container: ModelContainer?

    init() {
        container = try? LedgerStore.makeContainer()
    }

    var body: some Scene {
        WindowGroup {
            if let container {
                ThemeRoot {
                    RootView()
                }
                .modelContainer(container)
                .environment(appLock)
            } else {
                // 极端情况：磁盘满或数据库损坏。单机应用无库不可继续。
                ContentUnavailableView("无法打开账本", systemImage: "externaldrive.badge.exclamationmark",
                                       description: Text("存储空间可能不足，请清理后重试。"))
            }
        }
    }
}

struct RootView: View {
    @Environment(AppLockController.self) private var appLock
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext
    @AppStorage("hasOnboarded") private var hasOnboarded = false
    /// 秒开模式（优化点 #1）：冷启动直达截图记账。
    @AppStorage("quickOpen") private var quickOpen = false
    @State private var showQuickOpenSheet = false
    /// C13（2026-12-11 交互审查）：锁屏 fullScreenCover 与秒开 sheet 是同视图上的两个
    /// presentation，同帧/叠层竞争会互相顶掉（锁不出现或 sheet 不出现）。改「先记账、
    /// 解锁后再开」：落锁/已锁时把秒开意图挂到 pendingQuickOpen，解锁 onChange 补开。
    @State private var pendingQuickOpen = false

    var body: some View {
        Group {
            if hasOnboarded {
                MainTabView()
            } else {
                WelcomeView()
            }
        }
        .privacyCover()
        .fullScreenCover(isPresented: Binding(
            get: { appLock.isLocked },
            set: { appLock.isLocked = $0 })) {
            LockScreenView()
        }
        .sheet(isPresented: $showQuickOpenSheet) {
            ScreenshotSheet()
        }
        .onChange(of: scenePhase) { _, phase in
            appLock.scenePhaseChanged(phase)
            // C13：退后台落锁前先收起秒开 sheet——fullScreenCover 盖不到已呈现的 sheet 上
            if phase == .background, showQuickOpenSheet {
                showQuickOpenSheet = false
                if quickOpen { pendingQuickOpen = true }
            }
            // 小组件快照：退后台兜底本次会话的全部改动；回前台上兜底跨午夜翻篇
            // （MainTabView 补完定期账单后还会再刷一次，保证快照晚于补账落库）。
            if phase == .background || phase == .inactive || phase == .active {
                WidgetSnapshotWriter.refresh(context: modelContext)
            }
        }
        .onOpenURL { url in
            if let link = AppDeepLink.from(url) {
                AppDeepLink.post(link)
            }
        }
        #if DEBUG
        .task {
            // 截图审查专用：`-demoData` 自动填充演示数据；`-demoDataEdge` 再叠加图表边界样本（AGENTS.md §3）
            if ProcessInfo.processInfo.arguments.contains("-demoDataEdge") {
                DemoData.insertSampleData(context: modelContext)
                DemoData.insertEdgeCaseData(context: modelContext)
                WidgetSnapshotWriter.refresh(context: modelContext)
            } else if ProcessInfo.processInfo.arguments.contains("-demoData") {
                DemoData.insertSampleData(context: modelContext)
                WidgetSnapshotWriter.refresh(context: modelContext)
            }
        }
        #endif
        .onAppear {
            // 每次冷启动只直开一次；普通点图标也走秒开（设置可关）。
            // C13：已落锁时不与锁屏抢呈现，解锁后再开。
            if quickOpen && hasOnboarded {
                if appLock.isLocked {
                    pendingQuickOpen = true
                } else {
                    showQuickOpenSheet = true
                }
            }
        }
        .onChange(of: appLock.isLocked) { _, locked in
            if !locked, pendingQuickOpen, quickOpen, hasOnboarded {
                pendingQuickOpen = false
                showQuickOpenSheet = true
            }
        }
    }
}
/// 底部四 Tab：首页 / 收支（明细·图表·日历）/ 储蓄计划 / 设置。选中态品牌蓝 + 切换触觉（UI 方案 §3.1）。
/// Stage 19 信息架构重构：原「流水」「统计」两 Tab 合并为「收支」页（三段 segmented），
/// 储蓄计划从设置二级页升级为一级 Tab（设置页旧入口已移除）。
/// 首页 FAB 是主入口；其余页 toolbar 的 +（confirmationDialog 二选一）保底。
/// 同时消费 App Intent 收件箱（快捷指令入口的落地页）。
struct MainTabView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var inboxImport: InboxImport?
    @State private var selection: MainTab = .home
    /// 收支页内部模式（明细/图表），跨 Tab 保留。
    @State private var txnSection: TxnSection = .details
    /// 小组件深链 ledger://add → 随手记账（含快速文字解析）。
    @State private var showWidgetAdd = false

    private enum MainTab: Hashable {
        case home, transactions, savings, settings
    }

    private struct InboxImport: Identifiable {
        let id = UUID()
        let data: Data
        let result: PaymentResult
    }

    #if DEBUG
    /// DEBUG 无头审查路由（-show）：确认页 / 手动记账 / 转账 / 截图选择 / 预算 / 账户 / 分类管理 / 筛选 / 定期账单 / 新建定期账单 / 储蓄计划 / 账单导入 / 二级 sheet（利率明细·存法指南·分类编辑·账户编辑·日期·备注·商户·选账户）。
    private enum DemoSheet: String, Identifiable {
        case confirmation, manual, transfer, screenshot, budget, shortcutGuide
        case accounts, categories, filter, bills, billNew
        case savings, savingsNew, savingsDetail
        case billImport = "import"
        case rateDetail, strategyGuide, categoryEdit, accountEdit
        case entryDate, entryNote, entryMerchant, entryAccount
        case newCategory, restore
        case wishNew, wishDeposit, wishDetail
        case collectionNew, collectionDetail, collectionAdd
        case dailyExpenses = "daily"
        case allCollections
        case txnDetail
        case widgetSettings
        case categoryDrillDown = "drilldown"
        case merchantDrillDown = "merchant"
        case merchantMerge = "merchantMerge"
        case merchantMergeEditor = "merchantMergeEditor"
        case budgetExcluded = "budgetExcluded"
        case safeToSpend = "safeToSpend"
        case rangeDrillDown = "rangedrill"
        var id: String { rawValue }
    }
    @State private var demoSheet: DemoSheet?

    init() {
        switch DemoRoute.initialTab {
        case "transactions":
            _selection = State(initialValue: .transactions)
        case "stats":
            // 兼容旧路由名：直接落到收支页图表段（截图审查用）
            _selection = State(initialValue: .transactions)
            _txnSection = State(initialValue: .charts)
        case "calendar":
            // 兼容旧路由名：日历已并入收支·明细（月历头），直接落明细段
            _selection = State(initialValue: .transactions)
            _txnSection = State(initialValue: .details)
        case "savings":
            _selection = State(initialValue: .savings)
        case "settings":
            _selection = State(initialValue: .settings)
        default: break
        }
        _demoSheet = State(initialValue: DemoRoute.showRoute.flatMap(DemoSheet.init(rawValue:)))
    }
    /// -show wishDeposit/wishDetail 路由：取最早的愿望演示（需配合 -demoData 先播种）。
    private func firstDemoWish(context: ModelContext) -> Wish? {
        let descriptor = FetchDescriptor<Wish>(sortBy: [SortDescriptor(\.createdAt)])
        return (try? context.fetch(descriptor))?.first
    }
    /// -show collectionDetail/collectionAdd 路由：取最早创建的专项演示。
    private func firstDemoCollection(context: ModelContext) -> SpendingCollection? {
        let descriptor = FetchDescriptor<SpendingCollection>(sortBy: [SortDescriptor(\.createdAt)])
        return (try? context.fetch(descriptor))?.first
    }
    #endif

    var body: some View {
        TabView(selection: $selection) {
            HomeView()
                .themeTabBar()
                .tabItem { Label("首页", systemImage: "house.fill") }
                .tag(MainTab.home)
            TransactionListView(section: $txnSection)
                .themeTabBar()
                .tabItem { Label("收支", systemImage: "arrow.up.arrow.down") }
                .tag(MainTab.transactions)
            NavigationStack { SavingsHomeView() }
                .themeTabBar()
                .tabItem { Label("储蓄计划", systemImage: "banknote.fill") }
                .tag(MainTab.savings)
            SettingsView()
                .themeTabBar()
                .tabItem { Label("设置", systemImage: "gearshape.fill") }
                .tag(MainTab.settings)
        }
        .sensoryFeedback(.selection, trigger: selection)
        .task {
            // 定期账单到期入账：纯本地无后台任务，冷启动即补齐（Stage 17）。
            LedgerStore.RecurringBills.processDueBills(context: context)
            // 主计划轮：旧库/旧备份无主标记 → 最早创建者为主（幂等，不动任何资金或记录）。
            LedgerStore.SavingsPlans.ensurePrimary(context: context)
            // 专项集合：清掉指向已删专项的孤儿引用（Stage 30，幂等自愈）。
            LedgerStore.Collections.repairOrphanReferences(context: context)
            // 补账可能落了新账目：补完再刷小组件快照（保证快照晚于补账）。
            WidgetSnapshotWriter.refresh(context: context)
            await checkInbox()
        }
        // 快捷指令热启动：意图在 App 进程内写入收件箱并广播；回前台再兜底查一次，
        // 覆盖冷启动时 perform() 晚于首个 .task 的时序（2026-09-21 真机反馈）。
        .onReceive(NotificationCenter.default.publisher(for: InboxStore.didEnqueueNotification)) { _ in
            Task { await checkInbox() }
        }
        // 小组件深链：ledger://home / add / transactions
        .onReceive(NotificationCenter.default.publisher(for: AppDeepLink.didReceiveNotification)) { notification in
            guard let link = AppDeepLink.extract(from: notification) else { return }
            switch link {
            case .home: selection = .home
            case .transactions: selection = .transactions
            case .add: showWidgetAdd = true
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            // 回前台同样补账：几天没打开 App 的缺口在这里一次补齐（幂等，可反复执行）。
            LedgerStore.RecurringBills.processDueBills(context: context)
            WidgetSnapshotWriter.refresh(context: context)
            Task { await checkInbox() }
        }
        .sheet(isPresented: $showWidgetAdd) {
            NavigationStack { ManualEntryView() }
        }
        .sheet(item: $inboxImport) { payload in
            ConfirmationView(result: payload.result, imageData: payload.data, onFinished: {})
        }
        #if DEBUG
        .sheet(item: $demoSheet) { sheet in
            switch sheet {
            case .confirmation:
                NavigationStack {
                    ConfirmationView(result: DemoRoute.makeConfirmationResult(),
                                     imageData: nil, onFinished: {})
                }
            case .manual:
                // -entryType income/transfer：指定初始类型（收入「计入可花」开关行的截图审查用）。
                switch DemoRoute.value(after: "-entryType") {
                case "income":
                    NavigationStack { ManualEntryView(initialType: .income) }
                case "transfer":
                    NavigationStack { ManualEntryView(initialType: .transfer) }
                default:
                    NavigationStack { ManualEntryView() }
                }
            case .transfer:
                NavigationStack { ManualEntryView(initialType: .transfer) }
            case .screenshot:
                ScreenshotSheet()
            case .budget:
                NavigationStack {
                    BudgetView(monthOffsetFromNow: DemoRoute.budgetMonthOffset ?? 0,
                               debugSectionsOnly: DemoRoute.value(after: "-budgetSection"))
                }
            case .shortcutGuide:
                NavigationStack { ShortcutGuideView() }
            case .accounts:
                NavigationStack { AccountsView() }
            case .categories:
                NavigationStack { CategoryManagerView() }
            case .filter:
                NavigationStack {
                    TxnFilterSheet(filter: .constant(TxnFilter(
                        type: .expense,
                        categories: ["餐饮", "交通"],
                        accountNames: ["微信"],
                        from: nil, to: nil)))
                }
            case .bills:
                NavigationStack { BillsView() }
            case .billNew:
                NavigationStack { BillEditSheet(existing: nil) }
            case .savings:
                NavigationStack { SavingsHomeView() }
            case .savingsNew:
                NavigationStack { SavingsPlanEditSheet(existing: nil) }
            case .savingsDetail:
                savingsDetailSheet
            case .billImport:
                NavigationStack { ImportView() }
            // 二级 sheet 无头截图路由（主题和谐度审查用；演示参数，不写库）。
            case .rateDetail:
                NavigationStack { BankRateDetailView(bank: .icbc) }
            case .strategyGuide:
                NavigationStack { SavingsStrategyGuideView() }
            case .categoryEdit:
                NavigationStack { CategoryEditSheet(kind: .expense, existing: nil) }
            case .accountEdit:
                NavigationStack { AccountEditSheet(existing: nil) }
            case .entryDate:
                NavigationStack { EntryDateSheet(date: Date(), onConfirm: { _ in }) }
            case .entryNote:
                NavigationStack { EntryNoteSheet(note: "上周和同事聚餐 AA", onConfirm: { _ in }) }
            case .entryMerchant:
                NavigationStack {
                    EntryMerchantSheet(merchant: "瑞幸咖啡",
                                       recentMerchants: [("瑞幸咖啡", "餐饮"), ("盒马", "购物"), ("滴滴出行", "交通")],
                                       onConfirm: { _ in })
                }
            case .entryAccount:
                NavigationStack {
                    EntryAccountSheet(accounts: (try? context.fetch(FetchDescriptor<Account>())) ?? [],
                                      selectedName: "微信",
                                      onConfirm: { _ in })
                }
            case .newCategory:
                NavigationStack {
                    NewCategorySheet(kind: .expense,
                                     onCreate: { _, _ in },
                                     onCancel: {})
                }
            case .wishNew:
                NavigationStack { WishCreateSheet {} }
            case .wishDeposit:
                if let wish = firstDemoWish(context: context) {
                    WishDepositSheet(wish: wish) {}
                }
            case .wishDetail:
                if let wish = firstDemoWish(context: context) {
                    NavigationStack { WishDetailView(wish: wish) }
                }
            case .collectionNew:
                NavigationStack { CollectionEditSheet(editing: nil) { _ in } }
            case .collectionDetail:
                if let collection = firstDemoCollection(context: context) {
                    NavigationStack { CollectionDetailView(collection: collection) }
                }
            case .collectionAdd:
                if let collection = firstDemoCollection(context: context) {
                    CollectionAddSheet(collection: collection) { _ in }
                }
            case .dailyExpenses:
                NavigationStack { DailyExpensesView() }
            case .allCollections:
                NavigationStack { AllCollectionsView() }
            case .widgetSettings:
                NavigationStack { WidgetSettingsView() }
            case .txnDetail:
                if let txn = (try? context.fetch(FetchDescriptor<Transaction>(
                    sortBy: [SortDescriptor(\.transactionDate, order: .reverse)])))?.first {
                    NavigationStack { TransactionDetailView(transaction: txn) }
                }
            // 下钻页无头截图路由：近 30 天演示区间，覆盖餐饮多商户（商户 Top 点击来源）。
            case .categoryDrillDown:
                NavigationStack {
                    CategoryDrillDownView(categoryName: "餐饮",
                                          start: Calendar.current.date(byAdding: .day, value: -30,
                                                                       to: Calendar.current.startOfDay(for: Date())) ?? Date(),
                                          end: Date(), title: "近30天")
                }
            case .merchantDrillDown:
                NavigationStack {
                    MerchantDrillDownView(categoryName: "餐饮",
                                          start: Calendar.current.date(byAdding: .day, value: -30,
                                                                       to: Calendar.current.startOfDay(for: Date())) ?? Date(),
                                          end: Date(), merchantName: "海底捞", title: "近30天")
                }
            // 商户合并管理页（Stage 42 无头截图路由）：演示数据含自动归一/建议合并样例。
            case .merchantMerge:
                NavigationStack { MerchantMergeManageView() }
            // 大额下钻页（Stage 43 无头截图路由）：当月演示含两笔大额标记。
            case .budgetExcluded:
                let comps = Calendar.current.dateComponents([.year, .month], from: Date())
                NavigationStack {
                    BudgetExcludedListView(year: comps.year ?? 2026, month: comps.month ?? 1,
                                           title: "本月大额支出")
                }
            // 安全可花明细页（Stage 44 无头截图路由）：-demoData 已锚定本周期工资/奖金/预留。
            case .safeToSpend:
                NavigationStack { SafeToSpendDetailView() }
            // 新建合并编辑器（预选两名）：simctl 无点击注入，sheet 经路由直达。
            case .merchantMergeEditor:
                NavigationStack {
                    MerchantMergeEditorView(preselect: ["美团外卖", "美团"])
                }
            // 区间支出下钻（图表柱点击落点）：当月演示区间。
            case .rangeDrillDown:
                NavigationStack {
                    RangeDrillDownView(start: Calendar.current.date(byAdding: .day, value: -30,
                                                                    to: Calendar.current.startOfDay(for: Date())) ?? Date(),
                                       end: Date(), title: "近30天")
                }
            case .restore:
                SettingsView().restoreSheet(BackupStore.Backup(
                    formatVersion: BackupStore.formatVersion,
                    exportedAt: Date(),
                    transactions: [], budgets: [], merchantRules: [],
                    accounts: [], recurringBills: [],
                    savingsPlans: [], savingsContributions: [], moodRecords: [],
                    merchantGroupRules: []))
            }
        }
        #endif
    }

    /// 快捷指令 / 自动化传入的截图在这里变成确认页（Stage 13）。
    private func checkInbox() async {
        guard inboxImport == nil, let data = InboxStore.shared.pending() else { return }
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try PaymentPipeline.process(data: data)
            }.value
            inboxImport = InboxImport(data: data, result: result)
        } catch {
            // 收件箱内容损坏：直接丢弃（数据已 clear）。
        }
    }

    #if DEBUG
    /// 截图审查直达储蓄详情（-show savingsDetail）：取第一个计划；
    /// 没有就现插一个演示计划（DEBUG-only，与 DemoData 样例一致）。
    @ViewBuilder
    private var savingsDetailSheet: some View {
        let demo = (try? context.fetch(LedgerStore.SavingsPlans.plans()).first)
            ?? SavingsPlan(name: "每月存 5000", monthlyCents: 500_000, initialCents: 2_000_000,
                           startDate: LedgerStore.SavingsPlans.monthAnchor(Date()),
                           totalMonths: 36, strategy: .monthlySlip1Y, tier: .stateOwned)
        NavigationStack { SavingsPlanDetailView(plan: demo) }
    }
    #endif
}

/// toolbar + 统一入口：截图记账 / 手动记账（confirmationDialog）。
struct AddMenuButton: View {
    @State private var showScreenshot = false
    @State private var showManual = false
    @State private var showDialog = false

    var body: some View {
        Button {
            showDialog = true
        } label: {
            Image(systemName: "plus")
        }
        .accessibilityIdentifier("add.menu")
        .confirmationDialog("记一笔", isPresented: $showDialog, titleVisibility: .visible) {
            Button("从截图记账") { showScreenshot = true }
            Button("手动记一笔") { showManual = true }
        }
        .sheet(isPresented: $showScreenshot) { ScreenshotSheet() }
        .sheet(isPresented: $showManual) {
            NavigationStack { ManualEntryView() }
        }
    }
}
