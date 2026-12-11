import SwiftUI
import LedgerCore

// MARK: - 随手记账快捷入口（日期 / 账户 / 商户 / 备注 chips + 各编辑 sheet）

/// 快捷 chips 行（T2 随手记账）。点击打开对应 sheet，编辑中即改即存原值语义由调用方决定。
struct EntryQuickActionsView: View {
    let dateTitle: String
    let accountTitle: String
    let merchantTitle: String
    let noteTitle: String
    /// 集合 chip（Stage 30）：转账 / 退款 / 收入不参与集合，调用方传 nil 即不显示。
    var collectionTitle: String? = nil
    /// 日期提示（2026-12-11 交互审查 A11）：「再记一笔」会保留上一笔日期（批量补账的效率设计），
    /// 但必须显眼——非今天时调用方传「记在昨天」等文字，chip 变橙注明实际记账日。
    var dateAttention: String? = nil

    let onDate: () -> Void
    let onAccount: () -> Void
    let onMerchant: () -> Void
    let onNote: () -> Void
    var onCollection: (() -> Void)? = nil

    @Environment(\.appTheme) private var theme

    var body: some View {
        FlowLayout(spacing: DS.s2) {
            chip(title: dateTitle, symbol: "calendar", identifier: "manual.date",
                 attention: dateAttention, action: onDate)
            if !accountTitle.isEmpty {
                chip(title: accountTitle, symbol: "wallet.pass", identifier: "manual.account", action: onAccount)
            }
            if let collectionTitle, let onCollection {
                chip(title: collectionTitle, symbol: "sparkles", identifier: "manual.collection",
                     action: onCollection)
            }
            chip(title: merchantTitle, symbol: "storefront", identifier: "manual.merchant.chip", action: onMerchant)
            chip(title: noteTitle, symbol: "text.bubble", identifier: "manual.note", action: onNote)
        }
    }

    private func chip(title: String, symbol: String, identifier: String,
                      attention: String? = nil,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            // 非今天日期（A11）：不只靠颜色——chip 文字直接注明「记在昨天/记在X月X日」
            let label = attention.map { "\(title) · \($0)" } ?? title
            Label(label, systemImage: symbol)
                .font(.footnote)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(attention == nil ? theme.palette.primaryText : .orange)
                .padding(.horizontal, DS.s3)
                .frame(minHeight: 40)
                .background(theme.palette.cardBackground, in: Capsule())
                .overlay {
                    Capsule().stroke(
                        attention == nil ? theme.palette.border.opacity(0.6) : Color.orange.opacity(0.7),
                        lineWidth: attention == nil ? 1 : 1.5)
                }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityLabel(attention.map { "\(title)，\($0)" } ?? title)
    }
}

/// 简单流式布局：chips 一行放不下自动换行（单行横向滚动会把尾部 chip 裁出可点区）。
struct FlowLayout: Layout {
    var spacing: CGFloat = DS.s2

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth == .infinity ? x : maxWidth,
                      height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            sub.place(at: CGPoint(x: x, y: y),
                      anchor: .topLeading, proposal: .unspecified)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// 日期选择 sheet：草稿值语义，取消不动原值。
struct EntryDateSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme

    @State private var draftDate: Date
    let onConfirm: (Date) -> Void

    init(date: Date, onConfirm: @escaping (Date) -> Void) {
        _draftDate = State(initialValue: date)
        self.onConfirm = onConfirm
    }

    var body: some View {
        NavigationStack {
            DatePicker("日期", selection: $draftDate, displayedComponents: [.date, .hourAndMinute])
                .datePickerStyle(.graphical)
                .padding()
                .background { ThemePageBackground() }
                .navigationTitle("选择日期")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("确定") {
                            onConfirm(draftDate)
                            dismiss()
                        }
                        .fontWeight(.semibold)
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }
}

/// 备注编辑 sheet。
struct EntryNoteSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme

    @State private var draft: String
    let onConfirm: (String) -> Void

    init(note: String, onConfirm: @escaping (String) -> Void) {
        _draft = State(initialValue: note)
        self.onConfirm = onConfirm
    }

    var body: some View {
        NavigationStack {
            TextEditor(text: $draft)
                .frame(minHeight: 140)
                .padding(.horizontal, DS.s4)
                .scrollContentBackground(.hidden)
                .background { ThemePageBackground() }
                .accessibilityLabel("备注")
                .accessibilityIdentifier("manual.note.editor")
                .navigationTitle("备注")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("确定") {
                            onConfirm(draft)
                            dismiss()
                        }
                        .fontWeight(.semibold)
                    }
                }
        }
        .presentationDetents([.medium])
    }
}

/// 账户选择 sheet（支出/收入单账户；转账场景由页面内的双行 chips 承担，不走本 sheet）。
struct EntryAccountSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme

    let accounts: [Account]
    let selectedName: String?
    let onConfirm: (String) -> Void

    var body: some View {
        NavigationStack {
            List(accounts) { account in
                Button {
                    onConfirm(account.name)
                    dismiss()
                } label: {
                    HStack(spacing: DS.s3) {
                        Image(systemName: account.symbol)
                            .foregroundStyle(AccountStyle.color(named: account.name))
                        Text(account.name)
                            .foregroundStyle(theme.palette.primaryText)
                        Spacer()
                        if selectedName == account.name {
                            Image(systemName: "checkmark")
                                .foregroundStyle(theme.palette.brand)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selectedName == account.name ? [.isSelected] : [])
                .themeListRow()
            }
            .themeListScrollBackground()
            .background { ThemePageBackground() }
            .navigationTitle("选择账户")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// 商户编辑 sheet：自由输入 + 最近商户 chips（点选即填并带出建议分类）。
struct EntryMerchantSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme

    @State private var draft: String
    let recentMerchants: [(name: String, category: String?)]
    let onConfirm: (String) -> Void

    init(merchant: String, recentMerchants: [(name: String, category: String?)],
         onConfirm: @escaping (String) -> Void) {
        _draft = State(initialValue: merchant)
        self.recentMerchants = recentMerchants
        self.onConfirm = onConfirm
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: DS.s4) {
                TextField("商户（可选）", text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("manual.merchant")

                if !recentMerchants.isEmpty {
                    Text("最近")
                        .font(.caption)
                        .foregroundStyle(theme.palette.secondaryText)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: DS.s2) {
                            ForEach(recentMerchants, id: \.name) { recent in
                                Button {
                                    draft = recent.name
                                } label: {
                                    HStack(spacing: 4) {
                                        if let suggestion = recent.category {
                                            Circle()
                                                .fill(CategoryStyle.color(named: suggestion, kind: .expense))
                                                .frame(width: 6, height: 6)
                                        }
                                        Text(recent.name)
                                    }
                                    .font(.footnote)
                                    .padding(.horizontal, DS.s3)
                                    .padding(.vertical, DS.s1)
                                    .background(.fill.quaternary, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                Spacer()
            }
            .padding(DS.s4)
            .background { ThemePageBackground() }
            .navigationTitle("商户")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确定") {
                        onConfirm(draft.trimmingCharacters(in: .whitespacesAndNewlines))
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
