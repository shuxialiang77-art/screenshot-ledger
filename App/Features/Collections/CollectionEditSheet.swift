import SwiftUI
import SwiftData
import LedgerCore

/// 新建 / 编辑专项（Stage 30）：名称 + 图标 + 可选起止日期 + 可选预算（自定义键盘）+ 备注。
/// 校验走 CollectionMath.validate，错误以可读中文显示；编辑不改任何账目的归属。
/// 取消与保存成功都由本页自行关闭；`onSaved` 只负责把新建的专项带回给调用方衔接后续流程
/// （编辑成功 / 取消传 nil，页面同样关闭）。
struct CollectionEditSheet: View {
    /// 传入 = 编辑该专项；nil = 创建。
    var editing: SpendingCollection?
    var onSaved: (SpendingCollection?) -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var draft = CollectionDraft()
    @State private var issue: CollectionMath.InputIssue?
    @State private var didPrefill = false
    @State private var saveFailed = false
    /// 已保存 / 已取消：防止收起动画期间再点一次「完成」重复建专项（2026-11-27 用户反馈）。
    @State private var isFinished = false
    /// 打开时的草稿快照：取消时若有改动先确认放弃（Arena UX 复审 2026-11-27，HIG 惯例）。
    @State private var initialDraft: CollectionDraft?
    @State private var showDiscardConfirm = false

    /// 相对打开时有改动（编辑模式 = 改过任何字段；新建模式 = 填过任何内容）。
    private var hasUnsavedInput: Bool {
        guard let initialDraft else { return false }
        return draft != initialDraft
    }
    /// 名称 / 备注聚焦（系统键盘）时隐藏自定义数字键盘：两块键盘同屏互压（Stage 28 同款）。
    @FocusState private var nameFocused: Bool
    @FocusState private var noteFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: DS.s4) {
                        nameField
                        symbolPicker
                        dateFields
                        budgetField
                        noteField
                        if let issue {
                            Label(CollectionDisplay.message(for: issue), systemImage: "exclamationmark.circle")
                                .font(.footnote)
                                .foregroundStyle(theme.palette.overspend)
                                .accessibilityIdentifier("col.create.issue")
                        }
                        if saveFailed {
                            Label("保存失败，请重试", systemImage: "exclamationmark.circle")
                                .font(.footnote)
                                .foregroundStyle(theme.palette.overspend)
                        }
                    }
                    .padding(DS.s4)
                }
                .scrollDismissesKeyboard(.immediately)

                if !nameFocused && !noteFocused {
                    MoneyKeypadView(input: $draft.budgetInput,
                                    canComplete: !draft.trimmedName.isEmpty,
                                    onComplete: save,
                                    completeIdentifier: "col.create.complete")
                }
            }
            .background { ThemePageBackground() }
            .navigationTitle(editing == nil ? "新建专项" : "编辑专项")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") {
                        if hasUnsavedInput {
                            showDiscardConfirm = true
                        } else {
                            finish(nil)
                        }
                    }
                    .accessibilityIdentifier("col.create.cancel")
                }
            }
            .onAppear(perform: prefillIfNeeded)
        }
        .themeTabBar()
        .interactiveDismissDisabled(hasUnsavedInput && !isFinished)
        .confirmationDialog(discardTitle, isPresented: $showDiscardConfirm, titleVisibility: .visible) {
            Button("放弃更改", role: .destructive) { finish(nil) }
            Button("继续编辑", role: .cancel) {}
        }
    }

    private var discardTitle: String {
        editing == nil ? "要放弃新建专项吗？" : "要放弃修改吗？"
    }

    private func prefillIfNeeded() {
        guard !didPrefill else { return }
        didPrefill = true
        if let editing {
            draft = CollectionDraft(editing: editing)
        } else {
            draft = CollectionDraft()
        }
        initialDraft = draft
    }

    private var nameField: some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            Text("名称").font(.subheadline).foregroundStyle(.secondary)
            TextField("比如：五一青岛旅行（20 字内）", text: $draft.name)
                .font(.body)
                .padding(DS.s2)
                .themeCard(radius: DS.cornerS)
                .focused($nameFocused)
                .submitLabel(.done)
                .onSubmit { nameFocused = false }
                .accessibilityIdentifier("col.create.name")
        }
    }

    private var symbolPicker: some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            Text("图标").font(.subheadline).foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.s2) {
                    ForEach(SpendingCollection.symbolChoices, id: \.self) { choice in
                        let isSelected = draft.symbol == choice
                        Button {
                            draft.symbol = choice
                            UISelectionFeedbackGenerator().selectionChanged()
                        } label: {
                            Image(systemName: choice)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(isSelected ? theme.palette.onBrand
                                                            : theme.palette.primaryText)
                                .frame(width: 36, height: 36)
                                .background(isSelected ? theme.palette.brand
                                                       : theme.palette.border.opacity(0.14),
                                            in: RoundedRectangle(cornerRadius: DS.cornerS,
                                                                 style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(SpendingCollection.symbolName(choice))
                        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                        .accessibilityIdentifier("col.create.symbol.\(choice)")
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var dateFields: some View {
        VStack(alignment: .leading, spacing: DS.s2) {
            Toggle(isOn: $draft.hasStartDate) {
                Text("开始日期（可选）").font(.subheadline)
            }
            .accessibilityIdentifier("col.create.start.toggle")
            if draft.hasStartDate {
                DatePicker("开始日期", selection: $draft.startDate, displayedComponents: .date)
                    .font(.subheadline)
                    .padding(DS.s2)
                    .themeCard(radius: DS.cornerS)
                    .environment(\.locale, Locale(identifier: "zh_CN"))
                    .accessibilityIdentifier("col.create.start.picker")
            }
            Toggle(isOn: $draft.hasEndDate) {
                Text("结束日期（可选）").font(.subheadline)
            }
            .accessibilityIdentifier("col.create.end.toggle")
            if draft.hasEndDate {
                // 已设开始日期时约束结束日期不早于它（草稿态的原始值非可选）
                Group {
                    if draft.hasStartDate {
                        DatePicker("结束日期", selection: $draft.endDate,
                                   in: Calendar.current.startOfDay(for: draft.startDate)...,
                                   displayedComponents: .date)
                    } else {
                        DatePicker("结束日期", selection: $draft.endDate, displayedComponents: .date)
                    }
                }
                .font(.subheadline)
                .padding(DS.s2)
                .themeCard(radius: DS.cornerS)
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .accessibilityIdentifier("col.create.end.picker")
            }
            Text("日期只用来展示和推荐账目，不限制记账；专项不会自动收起。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    /// 金额显示：编辑中保留原始形态（"12." / "12.0"），初始 "0" 显示为 "0.00"（与随手记账一致）。
    private var budgetDisplayText: String {
        draft.budgetInput.rawValue == "0" ? "0.00" : draft.budgetInput.rawValue
    }

    private var budgetField: some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            Toggle(isOn: $draft.hasBudget) {
                Text("预算（可选）").font(.subheadline)
            }
            .accessibilityIdentifier("col.create.budget.toggle")
            if draft.hasBudget {
                HStack(alignment: .firstTextBaseline, spacing: DS.s1) {
                    Text("¥")
                        .font(theme.amountFont(.title2, weight: .semibold))
                        .foregroundStyle(draft.budgetInput.isPositive ? theme.palette.primaryText
                                                                      : theme.palette.secondaryText)
                    Text(budgetDisplayText)
                        .font(.system(size: 40, weight: .bold, design: theme.heroDesign))
                        .monospacedDigit()
                        .foregroundStyle(theme.palette.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .accessibilityLabel("预算 \(budgetDisplayText) 元")
                    Spacer()
                }
                .padding(.vertical, DS.s2)
                .accessibilityIdentifier("col.create.budget.amount")
            }
        }
    }

    private var noteField: some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            Text("备注（可选）").font(.subheadline).foregroundStyle(.secondary)
            TextField("比如：机票已买、和同学拼房", text: $draft.note)
                .font(.body)
                .padding(DS.s2)
                .themeCard(radius: DS.cornerS)
                .focused($noteFocused)
                .submitLabel(.done)
                .onSubmit { noteFocused = false }
                .accessibilityIdentifier("col.create.note")
        }
    }

    // MARK: 保存

    /// 关闭本页并通知调用方（只生效一次：收起动画期间再点「完成」/「取消」不会重复落库）。
    private func finish(_ created: SpendingCollection?) {
        guard !isFinished else { return }
        isFinished = true
        dismiss()
        onSaved(created)
    }

    private func save() {
        if let issue = draft.issue() {
            self.issue = issue
            return
        }
        issue = nil
        if let editing {
            guard LedgerStore.Collections.update(editing, with: draft, context: context) else {
                saveFailed = true
                return
            }
            finish(nil)
        } else {
            guard let created = LedgerStore.Collections.create(draft, context: context) else {
                saveFailed = true
                return
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            finish(created)
        }
    }
}
