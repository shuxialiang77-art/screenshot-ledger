import SwiftUI
import SwiftData
import LedgerCore

/// 创建/编辑愿望：名称 + 图标 + 目标金额（自定义键盘，不弹系统键盘）+ 可选期限与备注。
/// 校验走 WishMath.validate，错误以可读中文显示在金额下方。
struct WishCreateSheet: View {
    /// 传入 = 编辑该愿望；nil = 创建。
    var editing: Wish? = nil
    var onFinished: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.appTheme) private var theme

    @State private var name = ""
    @State private var targetInput = MoneyInputState()
    @State private var symbol: String? = nil
    @State private var hasDeadline = false
    @State private var deadline = Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date()
    @State private var note = ""
    @State private var issue: WishMath.InputIssue?
    @State private var didPrefill = false
    /// 已保存：收起动画期间再点「完成」不会重复建愿望。
    @State private var isSaved = false
    /// 取消时若有改动先确认放弃（Arena UX 复审 2026-11-27）。
    @State private var showDiscardConfirm = false

    /// 相对打开时有改动：编辑模式 = 与原值有差异；新建模式 = 填过任何内容。
    private var hasUnsavedInput: Bool {
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        let trimmedNote = note.trimmingCharacters(in: .whitespaces)
        if let wish = editing {
            return trimmedName != wish.name
                || (targetInput.cents ?? 0) != wish.targetCents
                || (symbol ?? "star.fill") != wish.symbol
                || trimmedNote != (wish.note ?? "")
                || (hasDeadline ? Calendar.current.startOfDay(for: deadline) : nil)
                    != (wish.deadline.map { Calendar.current.startOfDay(for: $0) })
        }
        return !trimmedName.isEmpty || targetInput.isPositive
            || !trimmedNote.isEmpty || hasDeadline
    }
    /// 名称/备注聚焦（系统键盘）时隐藏自定义数字键盘：两块键盘同屏互压（用户反馈 Stage 28）。
    @FocusState private var nameFocused: Bool
    @FocusState private var noteFocused: Bool

    /// 图标候选（全部 SF Symbol；AppTests 有存在性验证）。
    static let symbolChoices = [
        "star.fill", "smartphone", "laptopcomputer", "headphones", "airplane",
        "gift.fill", "bag.fill", "camera.fill", "gamecontroller.fill", "book.fill",
        "figure.run", "heart.fill",
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: DS.s4) {
                        nameField
                        symbolPicker
                        targetAmountSection
                        deadlineField
                        noteField
                        if let issue {
                            Label(Self.message(for: issue), systemImage: "exclamationmark.circle")
                                .font(.footnote)
                                .foregroundStyle(theme.palette.overspend)
                                .accessibilityIdentifier("wish.create.issue")
                        }
                    }
                    .padding(DS.s4)
                }
                .scrollDismissesKeyboard(.immediately)

                if !nameFocused && !noteFocused {
                    MoneyKeypadView(input: $targetInput,
                                    canComplete: name.trimmingCharacters(in: .whitespaces).isEmpty == false,
                                    onComplete: save,
                                    completeIdentifier: "wish.create.complete")
                }
            }
            .background { ThemePageBackground() }
            .navigationTitle(editing == nil ? "许个愿望" : "编辑愿望")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") {
                        if hasUnsavedInput {
                            showDiscardConfirm = true
                        } else {
                            onFinished()
                        }
                    }
                    .accessibilityIdentifier("wish.create.cancel")
                }
            }
            .onAppear(perform: prefillIfNeeded)
        }
        .themeTabBar()
        .interactiveDismissDisabled(hasUnsavedInput && !isSaved)
        .confirmationDialog(editing == nil ? "要放弃这个愿望吗？" : "要放弃修改吗？",
                            isPresented: $showDiscardConfirm, titleVisibility: .visible) {
            Button("放弃更改", role: .destructive) { onFinished() }
            Button("继续编辑", role: .cancel) {}
        }
    }

    private var nameField: some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            Text("愿望").font(.subheadline).foregroundStyle(.secondary)
            TextField("想买什么 / 想做什么（20 字内）", text: $name)
                .font(.body)
                .padding(DS.s2)
                .themeCard(radius: DS.cornerS)
                .focused($nameFocused)
                .submitLabel(.done)
                .onSubmit { nameFocused = false }
                .accessibilityIdentifier("wish.create.name")
        }
    }

    private var symbolPicker: some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            Text("图标").font(.subheadline).foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.s2) {
                    ForEach(Self.symbolChoices, id: \.self) { choice in
                        let isSelected = (symbol ?? "star.fill") == choice
                        Button {
                            symbol = choice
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
                        .accessibilityLabel(Self.symbolName(choice))
                        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                        .accessibilityIdentifier("wish.create.symbol.\(choice)")
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: 目标金额显示

    /// 金额显示：编辑中保留原始形态（"12." / "12.0"），初始 "0" 显示为 "0.00"（与随手记账一致）。
    private var amountDisplayText: String {
        targetInput.rawValue == "0" ? "0.00" : targetInput.rawValue
    }

    /// 目标金额 hero（与 ManualEntryView / WishDepositSheet 同款）：此前金额只进不出，
    /// 键盘输入完全不可见（用户反馈 Stage 28）。
    private var targetAmountSection: some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            Text("目标金额").font(.subheadline).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: DS.s1) {
                Text("¥")
                    .font(theme.amountFont(.title2, weight: .semibold))
                    .foregroundStyle(targetInput.isPositive ? theme.palette.primaryText
                                                            : theme.palette.secondaryText)
                Text(amountDisplayText)
                    .font(.system(size: 40, weight: .bold, design: theme.heroDesign))
                    .monospacedDigit()
                    .foregroundStyle(theme.palette.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .accessibilityLabel("目标金额 \(amountDisplayText) 元")
                Spacer()
            }
            .padding(.vertical, DS.s2)
            .accessibilityIdentifier("wish.create.amount")
        }
    }

    private var deadlineField: some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            Toggle(isOn: $hasDeadline) {
                Text("设个期限").font(.subheadline)
            }
            .accessibilityIdentifier("wish.create.deadline.toggle")
            if hasDeadline {
                DatePicker("目标日期", selection: $deadline,
                           in: Calendar.current.startOfDay(for: Date())...,
                           displayedComponents: .date)
                    .font(.subheadline)
                    .padding(DS.s2)
                    .themeCard(radius: DS.cornerS)
                    .accessibilityIdentifier("wish.create.deadline.picker")
            }
        }
    }

    private var noteField: some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            Text("备注（可选）").font(.subheadline).foregroundStyle(.secondary)
            TextField("比如：旧机抵扣一部分", text: $note)
                .font(.body)
                .padding(DS.s2)
                .themeCard(radius: DS.cornerS)
                .focused($noteFocused)
                .submitLabel(.done)
                .onSubmit { noteFocused = false }
                .accessibilityIdentifier("wish.create.note")
        }
    }

    // MARK: 逻辑

    private var targetCents: Int64? {
        targetInput.cents
    }

    private func prefillIfNeeded() {
        guard !didPrefill, let wish = editing else { return }
        didPrefill = true
        name = wish.name
        targetInput = MoneyInputState(nonNegativeCents: wish.targetCents)
        symbol = wish.symbol
        note = wish.note ?? ""
        if let date = wish.deadline {
            hasDeadline = true
            deadline = date
        }
    }

    private func save() {
        guard !isSaved else { return }
        let target = targetCents ?? 0
        let wishCount: Int
        if editing != nil {
            // 编辑不改变数量，只校验内容本身。
            wishCount = 0
        } else {
            wishCount = WishStore.nonArchivedCount(context: context)
        }
        if let issue = WishMath.validate(name: name, targetCents: target,
                                         note: note.isEmpty ? nil : note, wishCount: wishCount) {
            self.issue = issue
            return
        }
        issue = nil
        if let wish = editing {
            wish.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            wish.targetCents = target
            wish.symbol = symbol ?? "star.fill"
            wish.note = note.isEmpty ? nil : note
            wish.deadline = hasDeadline ? deadline : nil
            wish.updatedAt = Date()
        } else {
            context.insert(Wish(name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                targetCents: target,
                                symbol: symbol ?? "star.fill",
                                note: note.isEmpty ? nil : note,
                                deadline: hasDeadline ? deadline : nil))
        }
        try? context.save()
        isSaved = true
        onFinished()
    }

    // MARK: 文案

    static func message(for issue: WishMath.InputIssue) -> String {
        switch issue {
        case .emptyName: return "先给愿望起个名字"
        case .nameTooLong: return "名字最多 \(WishMath.maxNameLength) 个字"
        case .noteTooLong: return "备注最多 \(WishMath.maxNoteLength) 个字"
        case .invalidAmount: return "目标金额要在 ¥0.01 – ¥999,999.99 之间"
        case .tooManyWishes: return "最多同时进行 \(WishMath.maxWishes) 个愿望，先完成或归档一个"
        }
    }

    /// 图标的 VoiceOver 名称（与 SF Symbol 名解耦）。
    static func symbolName(_ symbol: String) -> String {
        switch symbol {
        case "star.fill": return "星星"
        case "smartphone": return "手机"
        case "laptopcomputer": return "电脑"
        case "headphones": return "耳机"
        case "airplane": return "旅行"
        case "gift.fill": return "礼物"
        case "bag.fill": return "购物袋"
        case "camera.fill": return "相机"
        case "gamecontroller.fill": return "游戏"
        case "book.fill": return "书"
        case "figure.run": return "运动"
        case "heart.fill": return "心愿"
        default: return "图标"
        }
    }
}
