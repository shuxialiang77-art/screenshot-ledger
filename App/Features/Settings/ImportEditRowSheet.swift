import SwiftUI
import SwiftData
import LedgerCore

/// 账单导入预览行的编辑 sheet（Stage 28）：金额（自定义键盘）/收/支/日期/分类/商户/备注。
/// 新建模式复用同一表单——解析漏行时的兜底入口（用户手动补一笔进本次导入批次）。
/// 分类点选 = 覆盖自动映射；再点取消恢复「自动映射」（落库走 resolvedCategory()）。
struct ImportEditRowSheet: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Query private var expenseCategories: [Category]
    @Query private var incomeCategories: [Category]

    let isNewRow: Bool
    let onSave: (ImportService.EditableRow) -> Void

    @State private var draft: ImportService.EditableRow
    @State private var moneyInput: MoneyInputState
    /// 文本框（备注/商户）聚焦（系统键盘弹出）时隐藏自定义键盘：两块键盘同屏互压
    /// （WishDepositSheet 同规则）。C9：商户输入框原来没接 focus，系统键盘与数字键盘互压。
    @FocusState private var textFocused: Bool

    init(initialRow: ImportService.EditableRow, isNewRow: Bool,
         onSave: @escaping (ImportService.EditableRow) -> Void) {
        self.isNewRow = isNewRow
        self.onSave = onSave
        _draft = State(initialValue: initialRow)
        _moneyInput = State(initialValue: MoneyInputState(nonNegativeCents: initialRow.amountCents))
        _expenseCategories = Query(LedgerStore.categories(kind: .expense))
        _incomeCategories = Query(LedgerStore.categories(kind: .income))
    }

    private var txnType: TxnType {
        switch draft.kind {
        case .income: return .income
        case .transfer: return .transfer
        case .expense, .ignored: return .expense
        }
    }

    private var currentCategories: [Category] { txnType == .income ? incomeCategories : expenseCategories }

    /// 自动映射结果（未手选分类时的落库分类，展示给用户作确认基准）
    private var autoCategory: String? { ImportCategoryMapper.map(draft.sourceCategoryName, kind: draft.kind) }
    private var selectedCategory: String? { draft.categoryOverride ?? autoCategory }
    private var isTransferRow: Bool { draft.kind == .transfer }
    private var canSave: Bool { moneyInput.isPositive }

    var body: some View {
        NavigationStack {
            List {
                amountSection
                infoSection
                if !isTransferRow {
                    categorySection
                }
            }
            .themeListScrollBackground()
            .background { ThemePageBackground() }
            .navigationTitle(isNewRow ? "添加一笔" : "编辑这笔")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") { save() }
                        .disabled(!canSave)
                        .accessibilityIdentifier("import.edit.save")
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !textFocused {
                    MoneyKeypadView(input: $moneyInput, canComplete: canSave,
                                    onComplete: save, completeIdentifier: "import.edit.complete")
                }
            }
        }
    }

    // MARK: 分区

    private var amountSection: some View {
        Section {
            VStack(alignment: .leading, spacing: DS.s1) {
                Text("金额").font(.footnote).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: DS.s1) {
                    Text("¥")
                        .font(theme.amountFont(.title, weight: .semibold))
                        .foregroundStyle(moneyInput.isPositive ? theme.palette.primaryText : theme.palette.secondaryText)
                    Text(moneyInput.rawValue)
                        .font(theme.amountFont(.largeTitle, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(moneyInput.isPositive ? theme.palette.primaryText : theme.palette.secondaryText)
                    Spacer()
                }
            }
            .padding(.vertical, DS.s2)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("import.edit.amount")
            .accessibilityLabel("金额 \(moneyInput.rawValue) 元")
        }
        .themeListRow()
    }

    private var infoSection: some View {
        Section {
            if isTransferRow {
                // 转账行（钱迹来源）保持语义不变，不提供收/支切换（改账户对语义风险大于收益）
                HStack {
                    Label("收/支", systemImage: "arrow.left.arrow.right")
                    Spacer()
                    Text("转账").foregroundStyle(.secondary)
                }
            } else {
                ThemeSegmentedPicker(label: "收/支", selection: $draft.kind, options: [
                    .init(value: BillImporter.ImportedKind.expense, title: "支出"),
                    .init(value: BillImporter.ImportedKind.income, title: "收入"),
                    .init(value: BillImporter.ImportedKind.ignored, title: "不计收支"),
                ], containerIdentifier: "import.edit.kind")
                // C7（2026-12-11 交互审查）：切换收/支后，不属于新类型的分类覆盖必须清掉
                // （与手动记账 A3 同规则）——否则「改成收入的账单还挂着支出分类」落库。
                .onChange(of: draft.kind) { _, newKind in
                    guard let override = draft.categoryOverride else { return }
                    let kindCategories: [Category] = newKind == .income ? incomeCategories : expenseCategories
                    if !kindCategories.contains(where: { $0.name == override }) {
                        draft.categoryOverride = nil
                    }
                }
            }
            DatePicker(selection: $draft.date, displayedComponents: [.date, .hourAndMinute]) {
                Label("日期", systemImage: "calendar")
            }
            .accessibilityIdentifier("import.edit.date")
            if draft.kind == .expense {
                // 大额不进预算（Stage 43）：只对支出行出现；豁免预算考核，统计照常。
                VStack(alignment: .leading, spacing: DS.s1) {
                    Toggle("不计入预算", isOn: $draft.excludeFromBudget)
                        .accessibilityIdentifier("import.edit.budgetexempt")
                    Text("装修等一次性大额可勾选：不计入预算考核，统计照常计入。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            HStack {
                Label("商户", systemImage: "storefront")
                TextField(text: Binding(
                    get: { draft.merchant ?? "" },
                    set: { draft.merchant = $0.isEmpty ? nil : $0 })) {
                    Text("（无）")
                }
                .focused($textFocused)
                .accessibilityIdentifier("import.edit.merchant")
            }
            HStack(alignment: .top) {
                Label("备注", systemImage: "square.and.pencil")
                TextField(text: Binding(
                    get: { draft.note ?? "" },
                    set: { draft.note = $0.isEmpty ? nil : $0 })) {
                    Text("（无）")
                }
                .focused($textFocused)
                .accessibilityIdentifier("import.edit.note")
            }
        } header: {
            Text("信息")
        }
        .themeListRow()
    }

    private var categorySection: some View {
        Section {
            VStack(alignment: .leading, spacing: DS.s2) {
                if let autoCategory, draft.categoryOverride == nil {
                    Text("自动映射：\(autoCategory)（点选可覆盖，再点取消恢复自动）")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 68), spacing: DS.s1)], spacing: DS.s1) {
                    ForEach(currentCategories, id: \.persistentModelID) { category in
                        let isSelected = selectedCategory == category.name
                        Button {
                            draft.categoryOverride = isSelected ? nil : category.name
                        } label: {
                            Text(category.name)
                                .font(.footnote)
                                .lineLimit(1)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity)
                                .background(
                                    isSelected ? theme.palette.brand.opacity(0.22) : theme.palette.elevatedBackground,
                                    in: Capsule())
                                .overlay(
                                    Capsule().strokeBorder(
                                        isSelected ? theme.palette.brand : theme.palette.border,
                                        lineWidth: isSelected ? 1.5 : 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("分类 \(category.name)\(isSelected ? "，已选中" : "")")
                    }
                }
            }
            .padding(.vertical, DS.s1)
        } header: {
            Text("分类")
        }
        .themeListRow()
    }

    // MARK: 保存

    private func save() {
        guard let cents = moneyInput.cents, cents > 0 else { return }
        draft.amountCents = cents
        onSave(draft)
        dismiss()
    }
}
