import SwiftUI
import SwiftData
import UIKit
import LedgerCore

/// 账单详情。清爽白/暗夜棕 = 系统分组列表；复古牛皮纸 = 小票样式（图 2 视觉，
/// 仅换容器外观，数据流、编辑/删除/统计开关全部不变）。
struct TransactionDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme
    let transaction: Transaction

    @Query private var allTransactions: [Transaction]
    @Query private var collections: [SpendingCollection]
    @State private var showEdit = false
    @State private var confirmDelete = false
    @State private var showCollectionPicker = false

    /// 账户展示：优先账户名，旧数据回落到支付平台文案。
    private var accountText: String {
        transaction.accountName ?? TxnDisplay.platform(transaction.platform)
    }

    /// 关联的原支出（仅退款）。
    private var relatedOriginal: Transaction? {
        guard transaction.isRefund, let relatedID = transaction.relatedTransactionId else { return nil }
        return allTransactions.first { $0.uuid == relatedID }
    }

    /// 关联到本笔支出的退款合计。
    private var refundsOfThis: [Transaction] {
        guard transaction.type == .expense else { return [] }
        return allTransactions.filter { $0.isRefund && $0.relatedTransactionId == transaction.uuid }
    }

    var body: some View {
        if theme.selection == .parchment {
            receiptBody
        } else {
            listBody
        }
    }

    // MARK: - 小票样式（仅复古牛皮纸）

    private var receiptBody: some View {
        ScrollView {
            VStack(spacing: DS.s5) {
                ReceiptSurface {
                    VStack(spacing: DS.s3) {
                        // 票头 = 商户（无则分类），避免与导航栏标题重复
                        Text(transaction.merchant ?? transaction.categoryName ?? "账单详情")
                            .font(theme.amountFont(.headline, weight: .bold))
                            .tracking(2)
                            .lineLimit(1)
                        ReceiptDivider(color: theme.palette.receiptRule)

                        Text(MoneyFormatter.transaction(cents: transaction.amountCents,
                                                        type: transaction.type))
                            .font(.system(size: 36, weight: .bold, design: .serif))
                            .monospacedDigit()
                            .foregroundStyle(transaction.type == .income
                                             ? theme.palette.income
                                             : theme.palette.receiptInk)
                            .accessibilityLabel("\(TxnDisplay.type(transaction.type))，\(MoneyFormatter.digits(cents: transaction.amountCents)) 元")

                        Text(transaction.transactionDate,
                             format: .dateTime.year().month().day().hour().minute())
                            .font(.footnote)
                            .foregroundStyle(theme.palette.receiptInk.opacity(0.7))

                        ReceiptDivider(color: theme.palette.receiptRule)

                        if transaction.type == .expense, !refundsOfThis.isEmpty {
                            let refunded = refundsOfThis.reduce(Int64(0)) { $0 + $1.amountCents }
                            receiptRow(label: "已退 / 净支出",
                                       value: "\(MoneyFormatter.string(cents: refunded)) / \(MoneyFormatter.string(cents: max(0, transaction.amountCents - refunded)))")
                        }

                        if transaction.type == .transfer {
                            receiptRow(label: "转出账户", value: transaction.accountName ?? "—")
                            receiptRow(label: "转入账户", value: transaction.toAccountName ?? "—")
                        } else {
                            receiptRow(label: "分类", value: transaction.categoryName ?? "未分类")
                            if let merchant = transaction.merchant {
                                receiptRow(label: "商户", value: merchant)
                            }
                            receiptRow(label: "账户", value: accountText)
                            if transaction.type == .expense, !transaction.isRefund {
                                Button {
                                    showCollectionPicker = true
                                } label: {
                                    receiptLinkRow("集合",
                                                   value: CollectionDisplay.name(of: transaction.collectionUUID,
                                                                                in: collections))
                                }
                                .buttonStyle(.plain)
                            }
                            if transaction.source == .recurring, let billName = transaction.recurringBillName {
                                receiptRow(label: "定期账单", value: billName)
                            }
                        }
                        if let note = transaction.note, !note.isEmpty {
                            receiptRow(label: "备注", value: note)
                        }
                        receiptRow(label: "来源", value: TxnDisplay.source(transaction.source))
                        if transaction.source != .manual {
                            receiptRow(label: "支付平台", value: TxnDisplay.platform(transaction.platform))
                        }
                        if let confidence = transaction.ocrAmountConfidence {
                            receiptRow(label: "识别置信度",
                                       value: String(format: "%.0f%%", confidence * 100))
                        }

                        // 关联账目跳转（小票布局下补 chevron 提示可点）
                        if let original = relatedOriginal {
                            NavigationLink {
                                TransactionDetailView(transaction: original)
                            } label: {
                                receiptLinkRow("关联的原支出",
                                               value: "\(original.merchant ?? original.categoryName ?? "支出") \(MoneyFormatter.string(cents: original.amountCents))")
                            }
                            .buttonStyle(.plain)
                        }
                        ForEach(refundsOfThis) { refund in
                            NavigationLink {
                                TransactionDetailView(transaction: refund)
                            } label: {
                                receiptLinkRow("关联退款",
                                               value: MoneyFormatter.string(cents: refund.amountCents))
                            }
                            .buttonStyle(.plain)
                        }

                        ReceiptDivider(color: theme.palette.receiptRule)
                        ReceiptBarcodeDecoration(color: theme.palette.receiptInk)
                            .frame(maxWidth: .infinity)
                        Text("金额以分为单位存储，统计不会有小数误差。")
                            .font(.caption2)
                            .foregroundStyle(theme.palette.receiptInk.opacity(0.55))
                    }
                }

                excludeToggleCard
                if transaction.type == .expense {
                    budgetToggleCard
                }
                if showsSafeToSpendToggle {
                    safeToSpendToggleCard
                }
            }
            .padding(.horizontal, DS.s4)
            .padding(.vertical, DS.s5)
        }
        .background { ThemePageBackground() }
        .navigationTitle("账单详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("编辑") { showEdit = true }
                    Button("删除", role: .destructive) { confirmDelete = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $showEdit) {
            NavigationStack { ManualEntryView(editing: transaction) }
        }
        .sheet(isPresented: $showCollectionPicker) {
            CollectionRadioSheet(selection: Binding(
                get: { transaction.collectionUUID },
                set: { newValue in
                    // 写入校验（Arena 复审 P1-5）：目标专项必须真实存在（sheet 打开期间可能被删）
                    guard transaction.collectionUUID != newValue,
                          newValue == nil || collections.contains(where: { $0.uuid == newValue }) else { return }
                    transaction.collectionUUID = newValue
                    transaction.updatedAt = Date()
                    try? context.save()
                    UISelectionFeedbackGenerator().selectionChanged()
                }))
        }
        // C11（2026-12-11 交互审查）：定期账单自动入账的删除 = 该期被永久标记跳过、
        // 之后补账不再重生，必须如实披露，不能用与普通账目相同的通用确认。
        .confirmationDialog(recurringDelete ? "删除这条自动入账？" : "删除这笔账目？",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            deleteButtons
        } message: {
            if recurringDelete {
                Text("这是定期账单「\(transaction.recurringBillName ?? "")」的自动入账。删除后这一期会被永久跳过，之后不会再自动补记，也无法恢复。")
            } else {
                Text("删除后无法恢复。")
            }
        }
    }

    /// 是否为定期账单自动入账（C11 披露口径）。
    private var recurringDelete: Bool { transaction.source == .recurring }

    /// 小票字段行：左标签、右值（值右对齐、长文本换行）。
    private func receiptRow(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(theme.palette.receiptInk.opacity(0.7))
            Spacer(minLength: DS.s3)
            Text(value)
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(theme.palette.receiptInk)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }

    private func receiptLinkRow(_ label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(theme.palette.receiptInk.opacity(0.7))
            Spacer(minLength: DS.s3)
            Text(value)
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(theme.palette.receiptInk)
                .lineLimit(1)
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(theme.palette.receiptInk.opacity(0.45))
        }
    }

    /// 「不计入统计」开关卡（小票布局下放票面外）。
    private var excludeToggleCard: some View {
        VStack(alignment: .leading, spacing: DS.s2) {
            Toggle("不计入统计", isOn: Binding(
                get: { transaction.isExcludedFromStats },
                set: { newValue in
                    transaction.excludeFromStats = newValue ? true : nil
                    transaction.updatedAt = Date()
                    try? context.save()
                    UISelectionFeedbackGenerator().selectionChanged()
                }))
                .font(.subheadline.weight(.medium))
            Text("垫付、自己转自己、还款误记等不该算进收支的账目，打开后从统计、预算与日历中整体排除。")
                .font(.caption)
                .foregroundStyle(theme.palette.secondaryText)
        }
        .padding(DS.s4)
        .themeCard()
    }

    /// 「不计入预算」开关卡（小票布局，Stage 43）：大额不参与预算考核，仍如实进统计。
    private var budgetToggleCard: some View {
        VStack(alignment: .leading, spacing: DS.s2) {
            Toggle("不计入预算", isOn: Binding(
                get: { transaction.isExcludedFromBudget },
                set: { newValue in
                    transaction.excludeFromBudget = newValue ? true : nil
                    transaction.updatedAt = Date()
                    try? context.save()
                    UISelectionFeedbackGenerator().selectionChanged()
                }))
                .font(.subheadline.weight(.medium))
            Text("装修、旅游等一次性大额：打开后不计入预算考核，不让它把本月预算打爆；统计、排行与日历仍如实计入。")
                .font(.caption)
                .foregroundStyle(theme.palette.secondaryText)
        }
        .padding(DS.s4)
        .themeCard()
    }

    /// 「计入可花」开关卡（Stage 44）：只对非关联退款的收入出现。
    /// 关联退款走「已花」净额抵扣，不参与安全可花收入侧，无从开关。
    private var showsSafeToSpendToggle: Bool {
        transaction.type == .income
            && !(transaction.isRefund && transaction.relatedTransactionId != nil)
    }

    private var safeToSpendToggleCard: some View {
        VStack(alignment: .leading, spacing: DS.s2) {
            Toggle("计入可花", isOn: Binding(
                get: { transaction.includeInSafeToSpend ?? SafeToSpend.isPayrollCategory(transaction.categoryName) },
                set: { newValue in
                    // 拨动 = 写手动标记（true/false），覆盖分类默认推断；三态直存。
                    transaction.includeInSafeToSpend = newValue
                    transaction.updatedAt = Date()
                    try? context.save()
                    UISelectionFeedbackGenerator().selectionChanged()
                }))
                .font(.subheadline.weight(.medium))
                .accessibilityIdentifier("detail.safeToSpend")
            Text("「安全可花」按发薪周期回答还能花多少：工资类收入默认计入；奖金、报销等默认不计入。手动拨动后记住你的选择，不再自动判断。")
                .font(.caption)
                .foregroundStyle(theme.palette.secondaryText)
        }
        .padding(DS.s4)
        .themeCard()
    }

    // MARK: - 系统列表样式（清爽白 / 暗夜棕，原布局不变）

    private var listBody: some View {
        List {
            Section {
                VStack(spacing: DS.s1) {
                    Text(MoneyFormatter.transaction(cents: transaction.amountCents, type: transaction.type))
                        .font(.system(size: 34, weight: .bold, design: theme.heroDesign))
                        .monospacedDigit()
                        .foregroundStyle(transaction.type == .income ? theme.palette.income : theme.palette.primaryText)
                        .accessibilityLabel("\(TxnDisplay.type(transaction.type))，\(MoneyFormatter.digits(cents: transaction.amountCents)) 元")
                    if transaction.type == .expense, !refundsOfThis.isEmpty {
                        let refunded = refundsOfThis.reduce(Int64(0)) { $0 + $1.amountCents }
                        Text("已退 \(MoneyFormatter.string(cents: refunded)) · 净支出 \(MoneyFormatter.string(cents: max(0, transaction.amountCents - refunded)))")
                            .font(.footnote.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(theme.palette.income)
                    }
                    Text(transaction.transactionDate,
                         format: .dateTime.year().month().day().hour().minute())
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, DS.s4)
                .listRowBackground(Color.clear)
            }
            Section {
                if transaction.type == .transfer {
                    LabeledContent("转出账户", value: transaction.accountName ?? "—")
                        .themeListRow()
                    LabeledContent("转入账户", value: transaction.toAccountName ?? "—")
                        .themeListRow()
                } else {
                    LabeledContent("分类") {
                        Label(transaction.categoryName ?? "未分类",
                              systemImage: TxnDisplay.categorySymbol(named: transaction.categoryName,
                                                                    kind: transaction.type))
                            .foregroundStyle(CategoryStyle.color(named: transaction.categoryName,
                                                                 kind: transaction.type))
                    }
                    .themeListRow()
                    if let merchant = transaction.merchant {
                        LabeledContent("商户", value: merchant)
                            .themeListRow()
                    }
                    LabeledContent("账户", value: accountText)
                        .themeListRow()
                    if transaction.type == .expense, !transaction.isRefund {
                        Button {
                            showCollectionPicker = true
                        } label: {
                            LabeledContent("集合",
                                           value: CollectionDisplay.name(of: transaction.collectionUUID,
                                                                        in: collections))
                                .themeListRow()
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("txn.detail.collection")
                    }
                    if transaction.source == .recurring, let billName = transaction.recurringBillName {
                        LabeledContent("定期账单", value: billName)
                            .themeListRow()
                    }
                }
                if let note = transaction.note, !note.isEmpty {
                    LabeledContent("备注", value: note)
                        .themeListRow()
                }
                LabeledContent("来源", value: TxnDisplay.source(transaction.source))
                    .themeListRow()
                if transaction.source != .manual {
                    LabeledContent("支付平台", value: TxnDisplay.platform(transaction.platform))
                        .themeListRow()
                }
                if let confidence = transaction.ocrAmountConfidence {
                    LabeledContent("识别置信度", value: String(format: "%.0f%%", confidence * 100))
                        .themeListRow()
                }
                if let original = relatedOriginal {
                    NavigationLink {
                        TransactionDetailView(transaction: original)
                    } label: {
                        LabeledContent("关联的原支出",
                                       value: "\(original.merchant ?? original.categoryName ?? "支出") \(MoneyFormatter.string(cents: original.amountCents))")
                    }
                    .themeListRow()
                }
                if !refundsOfThis.isEmpty {
                    ForEach(refundsOfThis) { refund in
                        NavigationLink {
                            TransactionDetailView(transaction: refund)
                        } label: {
                            LabeledContent("关联退款",
                                           value: MoneyFormatter.string(cents: refund.amountCents))
                        }
                        .themeListRow()
                    }
                }
            } footer: {
                Text("金额以分为单位存储，统计不会有小数误差。")
            }
            Section {
                excludeToggle
                    .themeListRow()
                if transaction.type == .expense {
                    budgetToggle
                        .themeListRow()
                }
            } footer: {
                Text("垫付、自己转自己、还款误记等不该算进收支的账目，打开后从统计、预算与日历中整体排除。「不计入预算」只豁免预算考核，统计照常计入。")
            }
        }
        // 纸底：清爽白主题 pageBackground = 系统灰底，观感不变；暗夜棕换暖棕底更协调。
        .themeListScrollBackground()
        .background { ThemePageBackground() }
        .navigationTitle("账目详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("编辑") { showEdit = true }
                    Button("删除", role: .destructive) { confirmDelete = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $showEdit) {
            NavigationStack { ManualEntryView(editing: transaction) }
        }
        .sheet(isPresented: $showCollectionPicker) {
            CollectionRadioSheet(selection: Binding(
                get: { transaction.collectionUUID },
                set: { newValue in
                    guard transaction.collectionUUID != newValue else { return }
                    transaction.collectionUUID = newValue
                    transaction.updatedAt = Date()
                    try? context.save()
                    UISelectionFeedbackGenerator().selectionChanged()
                }))
        }
        .confirmationDialog("删除这笔账目？", isPresented: $confirmDelete, titleVisibility: .visible) {
            deleteButtons
        }
    }

    private var excludeToggle: some View {
        Toggle("不计入统计", isOn: Binding(
            get: { transaction.isExcludedFromStats },
            set: { newValue in
                transaction.excludeFromStats = newValue ? true : nil
                transaction.updatedAt = Date()
                try? context.save()
                UISelectionFeedbackGenerator().selectionChanged()
            }))
    }

    /// 大额不进预算（Stage 43）：只豁免预算考核，统计口径不动。
    private var budgetToggle: some View {
        Toggle("不计入预算", isOn: Binding(
            get: { transaction.isExcludedFromBudget },
            set: { newValue in
                transaction.excludeFromBudget = newValue ? true : nil
                transaction.updatedAt = Date()
                try? context.save()
                UISelectionFeedbackGenerator().selectionChanged()
            }))
    }

    @ViewBuilder
    private var deleteButtons: some View {
        Button(recurringDelete ? "删除并跳过这一期" : "删除", role: .destructive) {
            // 定期账单自动入账的删除会记录跳过标记，避免下次补账悄悄重生。
            LedgerStore.RecurringBills.deleteTransaction(transaction, context: context)
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            dismiss()
        }
        Button("取消", role: .cancel) {}
    }
}
