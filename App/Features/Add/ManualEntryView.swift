import SwiftUI
import SwiftData
import UIKit
import LedgerCore

/// 随手记账（T2 改版，竞品图 3：图标网格 + 自定义数字键盘 + 快捷 chips）。
/// 金额走 MoneyInputState + MoneyKeypadView（不弹系统键盘）；搜索/备注等文本输入
/// 仍用系统键盘（聚焦搜索时自动隐藏数字键盘）。记账/编辑/转账/商户学习业务与
/// 对外初始化签名（editing / source / showsCancel / initialDate / initialType）保持不变。
struct ManualEntryView: View {
    var editing: Transaction?
    var source: TxnSource = .manual
    var showsCancel = true
    /// 日历补记等场景：预填日期。
    var initialDate: Date? = nil
    /// 资产页「转账」等入口：新建时的初始类型。
    var initialType: TxnType = .expense
    /// 流水滑动「退款」入口（T5）：预关联原支出——类型收入、金额=原额、退款标记+关联 uuid 写回。
    var refundOf: Transaction? = nil

    @Environment(\.modelContext) private var context
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var type: TxnType = .expense
    @State private var moneyInput = MoneyInputState()
    @State private var category: String?
    @State private var categorySearch = ""
    @FocusState private var categorySearchFocused: Bool
    @State private var merchant = ""
    @State private var note = ""
    @State private var date = Date()
    /// A8（2026-12-11 交互审查补漏）：打开时的类型/日期基线——新建模式判断「有改动」用，
    /// 只挑了分类或只改了日期再取消原来会静默丢弃。
    @State private var openedType: TxnType = .expense
    @State private var openedDate = Date()
    @State private var recentMerchants: [(name: String, category: String?)] = []
    @State private var account: String?
    @State private var toAccount: String?
    /// 快捷 chips 的 sheet（单槽位：SwiftUI 同一视图链挂多个 sheet(isPresented:) 只有最后一个生效）。
    private enum ActiveSheet: Identifiable, Equatable {
        case date, account, merchant, note, newCategory, collection
        var id: Self { self }
    }
    @State private var activeSheet: ActiveSheet?
    @State private var newCategoryName = ""
    @State private var newCategorySymbol = "tag.fill"
    /// 保存成功覆盖层（创建模式）：自动收起，可「再记一笔」。
    @State private var savedTick = 0
    @State private var showSavedOverlay = false
    /// 退款入口的原支出在 sheet 打开期间被删除（保存时校验）。
    @State private var invalidRefundAlert = false
    @State private var autoCloseWork: DispatchWorkItem?
    /// 所属专项（nil = 日常开销）。手动选过后改日期不重新推荐（Stage 30，与确认页同规则）。
    @State private var collectionID: UUID?
    @State private var collectionAdjusted = false
    @State private var showCollectionPicker = false
    /// 大额不进预算（Stage 43）：只对支出出现；豁免预算考核，统计照常计入。
    @State private var excludeBudget = false
    /// 安全可花手动标记（Stage 44）：只对收入出现。三态：nil = 未手动拨动（按分类默认推断），
    /// true = 计入可花，false = 旁路。拨动即落手动标记，永远优先于推断。
    @State private var includeInSpendManual: Bool? = nil
    /// 取消时若有改动先确认放弃（Arena UX 复审 2026-11-27）。
    @State private var showDiscardConfirm = false
    /// A6 修复（2026-12-10 交互审查）：保存失败不再吞错——不播成功动画、不关页，如实报错留在本页。
    @State private var saveErrorMessage: String?
    // MARK: 快速文字（Stage 37，Budgetine 行为复刻）：顶部一句话 → 下方表单自动填充，均可手改。
    /// 用户手改过的字段在输入框文字再变化时不被覆盖；清空输入框 = 重置覆盖标记（表单值不动）。
    private enum EntryField: Hashable { case amount, type, category, merchant, date }
    @State private var quickText = ""
    @FocusState private var quickTextFocused: Bool
    @State private var quickTextStatus: String?
    /// 快速文字自动识别出分类时，网格上方的一行提示（确认页同款样式）；用户点格子即消失。
    @State private var quickCategoryHint: String?
    @State private var fieldOverrides: Set<EntryField> = []
    /// 解析防抖任务：连续输入只在停顿 200ms 后跑一次解析+查询（Arena 复审 2026-12-08 P1-1）。
    @State private var quickTextDebounceTask: Task<Void, Never>?
    /// 快速文字套用后把金额/日期 chips 滚入视口（数字键盘会盖住表单下半部）。
    @State private var scrollToFormTick = 0

    /// 相对打开时有改动：编辑模式 = 与原账目有差异；退款 = 改过预填值；新建 = 填过实质内容。
    /// （老账目的 account 可能为 nil，打开时会被自动填默认账户，不算用户改动。）
    private var hasUnsavedChanges: Bool {
        if let editing {
            return type != editing.type
                || (moneyInput.cents ?? editing.amountCents) != editing.amountCents
                || category != editing.categoryName
                || merchant != (editing.merchant ?? "")
                || note != (editing.note ?? "")
                || date != editing.transactionDate
                || (editing.accountName != nil && account != editing.accountName)
                || (editing.toAccountName != nil && toAccount != editing.toAccountName)
                || collectionID != editing.collectionUUID
                || (type == .expense && excludeBudget != editing.isExcludedFromBudget)
                || (type == .income && refundOf == nil && includeInSpendManual != editing.includeInSafeToSpend)
        }
        if let refund = refundOf {
            return (moneyInput.cents ?? 0) != refund.amountCents
                || merchant != (refund.merchant ?? "")
                || note != (refund.merchant.map { "退款：\($0)" } ?? "退款")
                || category != refund.categoryName
                || date != openedDate
        }
        // A8：新建模式补齐分类/日期/类型——只挑了分类、只把日期拨到昨天再取消也要确认放弃
        return (moneyInput.cents ?? 0) > 0 || !merchant.isEmpty || !note.isEmpty
            || category != nil || type != openedType || date != openedDate
            || collectionAdjusted || excludeBudget || includeInSpendManual != nil
    }

    private var discardTitle: String {
        if editing != nil { return "要放弃修改吗？" }
        return refundOf != nil ? "要放弃记退款吗？" : "要放弃这笔账吗？"
    }

    @Query private var expenseCategories: [Category]
    @Query private var incomeCategories: [Category]
    @Query private var allCategories: [Category]
    @Query private var accounts: [Account]
    @Query private var collections: [SpendingCollection]

    /// 钱迹「再记」语义的默认账户：记住上一次使用的账户。
    @AppStorage("defaultAccountName") private var defaultAccountName = ""

    init(editing: Transaction? = nil, source: TxnSource = .manual, showsCancel: Bool = true,
         initialDate: Date? = nil, initialType: TxnType = .expense, refundOf: Transaction? = nil) {
        self.editing = editing
        self.source = source
        self.showsCancel = showsCancel
        self.initialDate = initialDate
        self.initialType = initialType
        self.refundOf = refundOf
        _expenseCategories = Query(LedgerStore.categories(kind: .expense))
        _incomeCategories = Query(LedgerStore.categories(kind: .income))
        _allCategories = Query(FetchDescriptor<Category>())
        _accounts = Query(LedgerStore.accounts())
    }

    private var isTransfer: Bool { type == .transfer }
    private var currentCategories: [Category] {
        type == .expense ? expenseCategories : incomeCategories
    }

    private var canSave: Bool {
        guard moneyInput.isPositive else { return false }
        if isTransfer {
            guard let from = account, let to = toAccount, from != to else { return false }
        }
        return true
    }

    /// 金额显示：编辑中保留原始形态（"12." / "12.0"），初始 "0" 显示为 "0.00"。
    private var amountDisplayText: String {
        moneyInput.rawValue == "0" ? "0.00" : moneyInput.rawValue
    }

    var body: some View {
        // 内容滚动区 + 固定键盘（确定性 VStack：safeAreaInset 在 sheet 语境下
        // 不会把短内容顶离键盘，chips 会被盖住）。
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    entryForm
                        .padding(DS.s4)
                }
                .scrollDismissesKeyboard(.immediately)
                .onChange(of: quickTextFocused) { _, focused in
                    // 输入完成（系统键盘收起、数字键盘回归会盖住金额）：滚到金额/日期 chips
                    guard !focused, !quickText.isEmpty else { return }
                    withAnimation(.easeOut(duration: 0.25)) {
                        proxy.scrollTo("entryFormBottom", anchor: .bottom)
                    }
                }
                .onChange(of: scrollToFormTick) { _, _ in
                    withAnimation(.easeOut(duration: 0.25)) {
                        proxy.scrollTo("entryFormBottom", anchor: .bottom)
                    }
                }
            }

            if !categorySearchFocused && !quickTextFocused {
                MoneyKeypadView(input: userMoneyInput,
                                canComplete: canSave,
                                onComplete: save)
            }
        }
        .background { ThemePageBackground() }
        .navigationTitle(refundOf != nil ? "记退款" : (editing == nil ? "随手记账" : "编辑账目"))
        .alert("原支出已不存在", isPresented: $invalidRefundAlert) {
            Button("好的", role: .cancel) {}
        } message: {
            Text("这笔退款关联的原账目已被删除，请关闭本页重新操作。")
        }
        .alert("记账未成功", isPresented: Binding(
            get: { saveErrorMessage != nil },
            set: { if !$0 { saveErrorMessage = nil } })) {
            Button("我知道了", role: .cancel) {}
        } message: {
            Text(saveErrorMessage ?? "")
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsCancel {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") {
                        if hasUnsavedChanges {
                            showDiscardConfirm = true
                        } else {
                            dismiss()
                        }
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("保存") { save() }
                    .fontWeight(.semibold)
                    .disabled(!canSave)
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .date:
                EntryDateSheet(date: date) { date = $0; fieldOverrides.insert(.date) }
            case .account:
                EntryAccountSheet(accounts: accounts, selectedName: account) { account = $0 }
            case .merchant:
                EntryMerchantSheet(merchant: merchant, recentMerchants: recentMerchants) { value in
                    merchantPicked(value)
                }
            case .note:
                EntryNoteSheet(note: note) { note = $0 }
            case .collection:
                CollectionRadioSheet(selection: Binding(
                    get: { collectionID },
                    set: { newValue in
                        collectionID = newValue
                        collectionAdjusted = true
                    }))
            case .newCategory:
                newCategorySheet
            }
        }
        .onAppear(perform: setupInitialValues)
        .onDisappear { quickTextDebounceTask?.cancel() }
        .onChange(of: quickText) { _, newValue in
            handleQuickTextChange(newValue)
        }
        .onChange(of: date) { _, newDate in
            // 未手动选过集合时，日期改动重新推荐（与确认页同规则）；
            // 只对支出行推荐——收入/退款/转账不参与集合（A10：别给出会被保存丢弃的可点控件）
            if !collectionAdjusted, !isTransfer, refundOf == nil, type == .expense {
                collectionID = CollectionMath.suggestedCollectionID(on: newDate, in: collections.map(\.record),
                                                                    calendar: Calendar.current)
            }
        }
        .sensoryFeedback(.success, trigger: savedTick)
        .overlay { savedOverlay }
        .interactiveDismissDisabled(hasUnsavedChanges && !showSavedOverlay)
        .confirmationDialog(discardTitle, isPresented: $showDiscardConfirm, titleVisibility: .visible) {
            Button("放弃更改", role: .destructive) { dismiss() }
            Button("继续编辑", role: .cancel) {}
        }
    }

    private var entryForm: some View {
        VStack(alignment: .leading, spacing: DS.s3) {
            if showsQuickText {
                quickTextCard
            }
            typePicker
            if isTransfer {
                transferAccountRows
            } else {
                categorySection
            }
            amountDisplay
            VStack(alignment: .leading, spacing: DS.s3) {
                quickActionsRow
                if showsBudgetToggle {
                    budgetToggleRow
                }
                if showsSafeToSpendToggle {
                    safeToSpendToggleRow
                }
            }
            .id("entryFormBottom")
        }
    }

    /// 大额不进预算开关只对「新建/编辑支出」出现：退款必为收入、转账不是消费。
    private var showsBudgetToggle: Bool {
        type == .expense && refundOf == nil
    }

    /// 大额不进预算（Stage 43）：一次性大额豁免预算考核，统计照常计入。
    private var budgetToggleRow: some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            Toggle("不计入预算", isOn: $excludeBudget)
                .font(.subheadline.weight(.medium))
                .accessibilityIdentifier("manual.budgetexempt")
            Text("装修、旅游等一次性大额：打开后不计入预算考核；统计、排行与日历仍如实计入。")
                .font(.caption)
                .foregroundStyle(theme.palette.secondaryText)
        }
        .padding(DS.s3)
        .themeCard()
    }

    /// 安全可花开关只对「新建/编辑收入」出现：退款走已花净额抵扣（另一条口径）、转账不是收入。
    private var showsSafeToSpendToggle: Bool {
        type == .income && refundOf == nil
    }

    /// 计入可花（Stage 44）：开关初值 = 分类默认推断（工资类开、其余关），
    /// 拨动即写手动标记（includeInSpendManual），保存后不再自动判断。
    private var safeToSpendToggleRow: some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            Toggle("计入可花", isOn: Binding(
                get: { includeInSpendManual ?? SafeToSpend.isPayrollCategory(category) },
                set: { includeInSpendManual = $0 }))
                .font(.subheadline.weight(.medium))
                .accessibilityIdentifier("manual.safeToSpend")
            Text("「安全可花」按发薪周期回答还能花多少。工资类收入默认计入；奖金、报销等默认不计入。手动拨动后记住你的选择，不再自动判断。")
                .font(.caption)
                .foregroundStyle(theme.palette.secondaryText)
        }
        .padding(DS.s3)
        .themeCard()
    }

    /// 快速文字只服务「新建支出/收入」：编辑/退款/转账有既有值，不该被一句话覆盖。
    private var showsQuickText: Bool {
        editing == nil && refundOf == nil && !isTransfer
    }

    /// 手改金额的 keypad binding：经此写入 = 用户改动（自动填充直写 moneyInput 不经此）。
    private var userMoneyInput: Binding<MoneyInputState> {
        Binding(get: { moneyInput },
                set: {
                    moneyInput = $0
                    fieldOverrides.insert(.amount)
                })
    }

    /// 手改类型的 segmented binding：同上。
    private var userTypeSelection: Binding<TxnType> {
        Binding(get: { type },
                set: { type = $0; fieldOverrides.insert(.type) })
    }

    private var quickTextCard: some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            HStack(spacing: DS.s2) {
                Image(systemName: "wand.and.stars")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.palette.brand)
                TextField("试试：奶茶 15 / 昨天霸王茶姬15", text: $quickText)
                    .textFieldStyle(.plain)
                    .submitLabel(.done)
                    .onSubmit { quickTextFocused = false }
                    .focused($quickTextFocused)
                    .accessibilityIdentifier("manual.quicktext")
                if !quickText.isEmpty {
                    Button {
                        quickText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清空快速文字")
                    .accessibilityIdentifier("manual.quicktext.clear")
                }
            }
            if let status = quickTextStatus {
                Text(status)
                    .font(.footnote)
                    .foregroundStyle(theme.palette.secondaryText)
                    .accessibilityIdentifier("manual.quicktext.status")
            } else {
                Text("写一句话，金额、分类、日期自动填好，都能改")
                    .font(.footnote)
                    .foregroundStyle(theme.palette.secondaryText.opacity(0.75))
            }
        }
        .padding(DS.s3)
        .themeCard()
    }

    // MARK: - 快速文字解析（纯本地，无网络；语义见 LedgerCore.QuickTextParser）

    /// 入口带 200ms 防抖：连续输入只在停顿后解析一次；清空立即重置（不防抖）。
    private func handleQuickTextChange(_ newText: String) {
        guard showsQuickText else { return }
        guard !newText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            quickTextDebounceTask?.cancel()
            quickTextDebounceTask = nil
            // 清空输入框 = 重新开始：覆盖标记清掉，表单已有值不动
            fieldOverrides = []
            quickTextStatus = nil
            quickCategoryHint = nil
            return
        }
        quickTextDebounceTask?.cancel()
        quickTextDebounceTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, quickText == newText else { return }   // 过期结果丢弃
            applyQuickText(newText)
        }
    }

    /// 实际解析+套用（防抖停顿后执行；SwiftData context 绑定主线程，故 Task 限定 @MainActor）。
    private func applyQuickText(_ newText: String) {
        let draft = QuickTextParser.parse(
            newText,
            // 精确商户规则（保存时学习）优先，未命中再看历史明细模糊学习（Stage 40）
            learnedLookup: {
                LedgerStore.learnedCategory(for: $0, context: context)
                    ?? LedgerStore.historyCategoryHint(for: $0, context: context)
            },
            expenseCategories: Set(expenseCategories.map(\.name)),
            incomeCategories: Set(incomeCategories.map(\.name)))
        applyDraft(draft)
        // A4（2026-12-11 交互审查补漏）：先套用再拼状态行——句子描述「已填入」的值，
        // 而非解析草稿的值（用户手改过的字段不会被草稿覆盖，按草稿拼会把旧值说回去）。
        quickTextStatus = makeStatusLine(for: draft)
    }

    /// 「识别不出的字段不动」：nil 字段保持现值；用户手改过的字段跳过。
    private func applyDraft(_ draft: QuickTextDraft) {
        if !fieldOverrides.contains(.amount), let cents = draft.amountCents, cents > 0 {
            moneyInput = MoneyInputState(nonNegativeCents: cents)
        }
        if !fieldOverrides.contains(.type) {
            type = draft.type
        }
        if !fieldOverrides.contains(.category), let name = draft.category,
           currentCategories.contains(where: { $0.name == name }) {
            category = name
            // 确认页同款提示：识别来源一目了然，点格子即视为手改（onSelect 清除）
            quickCategoryHint = "已自动识别分类「\(name)」，不对就点下面的格子改"
        } else if !fieldOverrides.contains(.category) {
            quickCategoryHint = nil
        }
        if !fieldOverrides.contains(.merchant), let merchantName = draft.merchant {
            merchant = merchantName
        }
        // 日期词只在明确提及时套用（draft.date 缺省即 now，不该平白改动）；onChange(of: date) 会重新推荐集合
        if !fieldOverrides.contains(.date), draft.dateWord != nil {
            date = draft.date
        }
    }

    private func makeStatusLine(for draft: QuickTextDraft) -> String? {
        // A4：全部按当前表单状态取（= 用户实际会保存的值）；日期词只有草稿里有，照抄。
        var parts: [String] = []
        if type == .income { parts.append("收入") }
        if let cents = moneyInput.cents, cents > 0 { parts.append(MoneyFormatter.string(cents: cents)) }
        if let category { parts.append(category) }
        if !merchant.isEmpty { parts.append(merchant) }
        if let word = draft.dateWord { parts.append(word) }
        if parts.isEmpty || (draft.amountCents == nil && moneyInput.cents == nil) {
            let summary = parts.joined(separator: " · ")
            return summary.isEmpty
                ? "没认出内容。试试「奶茶 15」「昨天霸王茶姬15」"
                : "\(summary)；金额没认出，用键盘输入"
        }
        let summary = parts.joined(separator: " · ")
        return "已填入 \(summary)，都能改"
    }

    private var typePicker: some View {
        ThemeSegmentedPicker(label: "类型", selection: userTypeSelection,
                             options: [
                                 .init(value: TxnType.expense, title: "支出"),
                                 .init(value: TxnType.income, title: "收入"),
                                 .init(value: TxnType.transfer, title: "转账"),
                             ])
        .onChange(of: type, handleTypeChange)
    }

    private func handleTypeChange(_ oldValue: TxnType, _ newType: TxnType) {
        if newType == .transfer, toAccount == nil, let first = account {
            toAccount = accounts.first(where: { $0.name != first })?.name
        }
        // A3 修复（2026-12-10 交互审查）：支出↔收入切换后，旧类型的已选分类不得残留——
        // 否则网格无选中态、保存却落成「收入·餐饮」错账（快速文字路径已有同款 contains 校验）。
        // 转账→切回时保留原分类是预期行为（用户此前挑选不算错账）。
        // 退款流程豁免：预填的「原支出分类」（居住等，支出侧分类）是退款挂原单的既定语义，
        // 不得按收入分类表清洗——首轮全量 UITest testRefundSwipeCreatesLinkedRefund 回归暴露。
        if refundOf == nil, newType != .transfer, let current = category,
           !currentCategories.contains(where: { $0.name == current }) {
            category = nil
        }
    }

    private var categorySection: some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            if let quickCategoryHint {
                Text(quickCategoryHint)
                    .font(.caption2)
                    .foregroundStyle(theme.palette.secondaryText)
                    .accessibilityIdentifier("manual.category.hint")
            }
            CategoryGridView(categories: currentCategories,
                         kind: type,
                         selectedName: category,
                         onSelect: { category = $0; fieldOverrides.insert(.category); quickCategoryHint = nil },
                         onCreate: { keyword in
                             newCategoryName = keyword
                             newCategorySymbol = "tag.fill"
                             activeSheet = .newCategory
                         },
                         searchText: $categorySearch,
                         searchFocused: $categorySearchFocused)
        }
    }

    private func merchantPicked(_ value: String) {
        merchant = value
        fieldOverrides.insert(.merchant)
        if let suggestion = recentMerchants.first(where: { $0.name == value })?.category,
           category == nil {
            category = suggestion
        }
    }

    private var quickActionsRow: some View {
        EntryQuickActionsView(
            dateTitle: date.formatted(.dateTime.month().day().hour().minute()),
            accountTitle: isTransfer ? "" : (account ?? "账户"),
            merchantTitle: isTransfer ? "" : (merchant.isEmpty ? "商户" : merchant),
            noteTitle: note.isEmpty ? "备注" : note,
            collectionTitle: isTransfer || refundOf != nil || type != .expense
                ? nil
                : CollectionDisplay.name(of: collectionID, in: collections),
            dateAttention: dateAttentionHint,
            onDate: { activeSheet = .date },
            onAccount: { activeSheet = .account },
            onMerchant: { activeSheet = .merchant },
            onNote: { activeSheet = .note },
            onCollection: { activeSheet = .collection })
    }

    /// A11（2026-12-11 交互审查）：日期不是今天时在 chip 上注明实际记账日。
    /// 「再记一笔」保留上一笔日期是批量补账的效率设计（arena R1 认可），但必须显眼。
    private var dateAttentionHint: String? {
        guard !Calendar.current.isDateInToday(date) else { return nil }
        return "记在" + TxnDisplay.dayTitle(for: date)
    }

    // MARK: - 金额显示

    private var amountDisplay: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.s1) {
            Text("¥")
                .font(theme.amountFont(.title2, weight: .semibold))
                .foregroundStyle(moneyInput.isPositive ? theme.palette.primaryText : theme.palette.secondaryText)
            Text(amountDisplayText)
                .font(.system(size: 40, weight: .bold, design: theme.heroDesign))
                .monospacedDigit()
                .foregroundStyle(theme.palette.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityLabel("金额 \(amountDisplayText) 元")
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, DS.s2)
        .accessibilityIdentifier("manual.amount")
    }

    // MARK: - 转账（转出 → 转入两行 chips，保留原有交互）

    private var transferAccountRows: some View {
        VStack(alignment: .leading, spacing: DS.s2) {
            transferRow(label: "从", selection: $account,
                        exclude: toAccount.map { [$0] } ?? [])
            HStack(spacing: DS.s2) {
                Image(systemName: "arrow.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 20)
                Spacer()
            }
            .frame(height: 2)
            transferRow(label: "到", selection: $toAccount,
                        exclude: account.map { [$0] } ?? [])
        }
        .padding(DS.s3)
        .themeCard()
    }

    private func transferRow(label: String, selection: Binding<String?>, exclude: [String]) -> some View {
        HStack(spacing: DS.s2) {
            Text(label)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.s2) {
                    ForEach(accounts.filter { !exclude.contains($0.name) }) { item in
                        let isSelected = selection.wrappedValue == item.name
                        Button {
                            selection.wrappedValue = item.name
                            UISelectionFeedbackGenerator().selectionChanged()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: item.symbol)
                                    .font(.system(size: 12, weight: .semibold))
                                Text(item.name)
                            }
                            .font(.footnote)
                            .padding(.horizontal, DS.s3)
                            .padding(.vertical, 7)
                            .background(
                                isSelected ? theme.palette.brand : theme.palette.cardBackground,
                                in: Capsule())
                            .foregroundStyle(isSelected ? theme.palette.onBrand : theme.palette.secondaryText)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(label)\(item.name)")
                        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                    }
                }
            }
        }
    }

    // MARK: - 快捷新建分类（与分类管理同规则：同名同类去重、sortOrder 接尾、isSystem=false）

    private var newCategorySheet: some View {
        NewCategorySheet(kind: type,
                         onCreate: { newName, newSymbol in
                             newCategoryName = newName
                             newCategorySymbol = newSymbol
                             createCategoryAndSelect()
                         },
                         onCancel: { activeSheet = nil })
    }

    private func createCategoryAndSelect() {
        let finalName = newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !finalName.isEmpty else { return }
        let duplicated = allCategories.contains {
            $0.kindRaw == type.rawValue && $0.name == finalName
        }
        guard !duplicated else {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }
        let maxOrder = allCategories
            .filter { $0.kindRaw == type.rawValue }
            .map(\.sortOrder)
            .max() ?? -1
        context.insert(Category(name: finalName, symbol: newCategorySymbol, kind: type,
                                sortOrder: maxOrder + 1, isSystem: false))
        // A6 修复：新建分类保存失败同样不吞错（否则用户以为建好了，保存时才发现没有）。
        do {
            try context.save()
        } catch {
            context.rollback()
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            saveErrorMessage = "分类无法写入本机（可能是存储空间已满）。请清理存储空间后重试。"
            return
        }
        category = finalName
        categorySearch = ""
        categorySearchFocused = false
        activeSheet = nil
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    // MARK: - 初始值

    private func setupInitialValues() {
        if let refund = refundOf {
            // 流水滑「退款」：钱退回原账户、金额默认原额（可改做部分退款），备注标注来源。
            type = .income
            moneyInput = MoneyInputState(nonNegativeCents: refund.amountCents)
            category = refund.categoryName
            merchant = refund.merchant ?? ""
            note = refund.merchant.map { "退款：\($0)" } ?? "退款"
            date = Date()
            account = refund.accountName
        } else if let editing {
            type = editing.type
            moneyInput = MoneyInputState(nonNegativeCents: editing.amountCents)
            category = editing.categoryName
            merchant = editing.merchant ?? ""
            note = editing.note ?? ""
            date = editing.transactionDate
            account = editing.accountName
            toAccount = editing.toAccountName
            excludeBudget = editing.isExcludedFromBudget
        } else {
            if let initialDate {
                date = initialDate
            } else if initialType != .expense {
                type = initialType
            }
        }
        if account == nil {
            // 默认账户 = 上次使用；不在可见账户列表里则取第一个。
            account = accounts.first(where: { $0.name == defaultAccountName })?.name
                ?? accounts.first?.name
        }
        if type == .transfer, toAccount == nil, let first = account {
            toAccount = accounts.first(where: { $0.name != first })?.name
        }
        // 集合默认值：编辑沿用原归属；退款/收入不参与（A10）；新建按记账日期落在唯一区间内推荐（Stage 30）。
        if let editing {
            collectionID = editing.collectionUUID
            // 安全可花手动标记：编辑收入时回填三态原值（nil = 推断态原样保留）
            includeInSpendManual = editing.includeInSafeToSpend
        } else if refundOf == nil, type == .expense {
            collectionID = CollectionMath.suggestedCollectionID(on: date, in: collections.map(\.record),
                                                                calendar: Calendar.current)
        }
        // A8：初始值全部就位后取基线快照（自动预填不算用户改动）
        openedType = type
        openedDate = date
        recentMerchants = LedgerStore.recentMerchants(context: context)
        // DEBUG 钩子：-quickText 预填快速文字并走同一条解析路径（无头截图 / UI 测试）。
        #if DEBUG
        if showsQuickText, let preset = DemoRoute.quickTextPreset {
            quickText = preset
            handleQuickTextChange(preset)
            // 视图布局完成后把自动填充结果滚入视口
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                scrollToFormTick += 1
            }
        }
        #endif
    }

    // MARK: - 保存

    /// 保存成功覆盖层：勾选 + 「再记一笔」；不动则自动收起。
    @ViewBuilder
    private var savedOverlay: some View {
        if showSavedOverlay {
            VStack(spacing: DS.s4) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(.green)
                    .background(Circle().fill(.background).padding(5))
                    .scaleEffect(showSavedOverlay ? 1 : 0.3)
                Text("已记账")
                    .font(.headline)
                Button {
                    resetForNextEntry()
                } label: {
                    Label("再记一笔", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                Button("完成") { dismiss() }
                    .font(.subheadline)
            }
            .padding(DS.s8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.ultraThinMaterial)
            .animation(.spring(duration: 0.4, bounce: 0.5), value: showSavedOverlay)
            .transition(.opacity)
        }
    }

    private func save() {
        // 状态机是权威来源；保存前用 MoneyParser 复核（两套解析一致才落账）。
        guard let cents = moneyInput.cents, cents > 0 else { return }
        if let parsed = MoneyParser.parse(moneyInput.parserReadyText), parsed != cents {
            return
        }
        // 退款预关联：sheet 打开期间原支出被删除则拒绝落账，避免悬空关联。
        if let refund = refundOf, refund.isDeleted {
            invalidRefundAlert = true
            return
        }
        let isRefundEntry = refundOf != nil
        let merchantValue = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let merchantFinal = merchantValue.isEmpty ? nil : merchantValue

        if let editing {
            editing.type = type
            editing.amountCents = cents
            editing.categoryName = isTransfer ? nil : category
            editing.merchant = isTransfer ? nil : merchantFinal
            editing.merchantKey = Dedupe.merchantKey(isTransfer ? nil : merchantFinal)
            editing.note = note.isEmpty ? nil : note
            editing.transactionDate = date
            editing.updatedAt = Date()
            editing.accountName = account
            editing.toAccountName = isTransfer ? toAccount : nil
            // 集合只在支出上有效；改成转账即回到日常（收入不带集合）
            editing.collectionUUID = (isTransfer || type == .income) ? nil : collectionID
            // 大额标记同理只在支出上有效；改类型即清除（Stage 43）
            editing.excludeFromBudget = (!isTransfer && type == .expense && excludeBudget) ? true : nil
            // 安全可花手动标记只在收入上有效（退款走净额抵扣）；三态直存，false 不得归一化成 nil（Stage 44）
            editing.includeInSafeToSpend = (!isTransfer && type == .income && refundOf == nil)
                ? includeInSpendManual : nil
        } else {
            let entry = Transaction(
                type: type,
                amountCents: cents,
                categoryName: isTransfer ? nil : category,
                merchant: isTransfer ? nil : merchantFinal,
                note: note.isEmpty ? nil : note,
                transactionDate: date,
                source: source,
                platform: .unknown,
                isRefund: isRefundEntry,
                excludeFromBudget: !isTransfer && type == .expense && excludeBudget,
                relatedTransactionId: refundOf?.uuid,
                accountName: account,
                toAccountName: isTransfer ? toAccount : nil,
                collectionUUID: (!isTransfer && !isRefundEntry && type == .expense) ? collectionID : nil,
                includeInSafeToSpend: (!isTransfer && type == .income && refundOf == nil)
                    ? includeInSpendManual : nil)
            context.insert(entry)
            if let merchantFinal, let category, !isTransfer, !isRefundEntry {
                // 退款不是消费行为，不参与商户→分类学习
                LedgerStore.learnMerchantRule(merchant: merchantFinal, category: category, context: context)
            }
        }
        if let account {
            defaultAccountName = account
        }
        // A6 修复（2026-12-10 交互审查）：save 失败回滚并如实报错，绝不显示「已记账」。
        do {
            try context.save()
        } catch {
            context.rollback()
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            saveErrorMessage = "本地数据无法写入（可能是手机存储空间已满）。请清理存储空间后重试，本页输入内容已保留。"
            return
        }
        savedTick += 1
        if editing != nil {
            dismiss()   // 编辑模式：保存即走
        } else {
            presentSavedOverlay()
        }
    }

    private func presentSavedOverlay() {
        withAnimation { showSavedOverlay = true }
        let work = DispatchWorkItem {
            guard showSavedOverlay else { return }
            dismiss()
        }
        autoCloseWork = work
        // 与确认页一致的自动收起节奏；「再记一笔」会取消它。
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }

    /// 「再记一笔」：清空金额/备注/商户（保留类型、账户——连续记同类高频）；集合按新的一笔重新推荐。
    /// 快速文字一并清空（含覆盖标记与状态行）。
    private func resetForNextEntry() {
        autoCloseWork?.cancel()
        withAnimation { showSavedOverlay = false }
        moneyInput.clear()
        note = ""
        merchant = ""
        if !isTransfer { category = nil }
        categorySearch = ""
        quickText = ""
        quickTextStatus = nil
        fieldOverrides = []
        excludeBudget = false
        includeInSpendManual = nil   // 「再记一笔」回到分类默认推断态
        collectionAdjusted = false
        collectionID = CollectionMath.suggestedCollectionID(on: date, in: collections.map(\.record),
                                                            calendar: Calendar.current)
    }
}

/// 快捷新建分类 sheet（自包含草稿值）。保存/取消语义由调用方决定：去重失败时调用方保持弹层
/// 并给错误触觉，成功时调用方关弹层并选中新分类——与提取前的内联实现行为一致。
/// 独立成 struct 是为了 DEBUG 无头路由可直接呈现（主题和谐度截图审查）。
struct NewCategorySheet: View {
    @Environment(\.appTheme) private var theme
    let kind: TxnType
    let onCreate: (String, String) -> Void
    let onCancel: () -> Void

    @State private var name = ""
    @State private var symbol = AccountStyle.iconChoices[0]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("分类名称", text: $name)
                        .accessibilityIdentifier("category.name")
                } footer: {
                    Text("颜色按名称自动分配。")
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
                                                ? theme.palette.brand.opacity(0.18)
                                                : theme.palette.cardBackground,
                                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .foregroundStyle(symbol == choice
                                                     ? theme.palette.brand
                                                     : theme.palette.secondaryText)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .themeListScrollBackground()
            .background { ThemePageBackground() }
            .navigationTitle("新建分类")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { onCancel() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        onCreate(name.trimmingCharacters(in: .whitespacesAndNewlines), symbol)
                    }
                    .fontWeight(.semibold)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
