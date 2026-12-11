import SwiftUI
import SwiftData
import LedgerCore

/// 流水拆分 sheet（T5 账单处理）：把一笔账拆成 2…10 笔，金额守恒校验。
/// 提交顺序 = 先插入 N 笔新账 + 删除原账 + 一次 save：SwiftData 主上下文的全部内存改动
/// 在 save 时才落库，store 层单事务；save 抛错时 rollback 只会回滚本次未保存改动
/// （本项目所有写路径都即时 save，不存在共享上下文里的无关未保存编辑），
/// 进程在任何一步前中断 → 磁盘上原账完好，不会出现半拆分状态。
struct TxnSplitSheetView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    let transaction: Transaction
    /// 拆分成功后的反馈（列表 toast / 触觉由调用方执行）。
    var onCompleted: (() -> Void)? = nil

    @State private var parts: [MoneyInputState] = []
    @State private var partCount = TxnSplit.minParts
    /// 当前用数字键盘编辑的份（nil = 键盘收起；点金额行弹出）。
    @State private var activePartIndex: Int?
    @State private var errorMessage: String?

    private var totalCents: Int64 { transaction.amountCents }

    /// 实时校验结果（nil = 合法）。
    private var validationError: TxnSplit.ValidationError? {
        let centsList: [Int64] = parts.map { $0.cents ?? 0 }
        return TxnSplit.validate(totalCents: totalCents, parts: centsList)
    }

    private var canSave: Bool {
        if transaction.isDeleted { return false }
        if parts.isEmpty { return false }
        return validationError == nil
    }

    var body: some View {
        NavigationStack { navContent }
            .presentationDetents([.large])
    }

    private var navContent: some View {
        editorStack
            .background { ThemePageBackground() }
            .navigationTitle("拆分这笔账")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarItems }
            .alert("无法拆分", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } })) {
                Button("好的", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
            .onAppear(perform: resetParts)
            .onChange(of: partCount) { _, _ in
                activePartIndex = nil
                resetParts()
            }
    }

    private var editorStack: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.s3) {
                    summaryHeader
                    partCountControl
                    partRows
                    validationFooter
                }
                .padding(DS.s4)
            }
            if let activePartIndex, parts.indices.contains(activePartIndex) {
                keypad(for: activePartIndex)
            }
        }
    }

    private func keypad(for index: Int) -> some View {
        VStack(spacing: DS.s1) {
            Text("正在编辑第 \(index + 1) 份")
                .font(.caption)
                .foregroundStyle(.secondary)
            MoneyKeypadView(input: $parts[index],
                            canComplete: true,
                            onComplete: { activePartIndex = nil },
                            // A12：这里只是收起键盘，不是保存——不再与手动页「完成=落账」同名同形不同义
                            completeTitle: "收起")
        }
        .transition(.move(edge: .bottom))
    }

    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("取消") { dismiss() }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button("保存拆分") {
                commit()
            }
            .fontWeight(.semibold)
            .disabled(!canSave)
            .accessibilityIdentifier("txn.split.save")
        }
    }

    // MARK: 票头摘要

    private var summaryHeader: some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            Text(transaction.merchant ?? transaction.categoryName ?? "未分类")
                .font(.headline)
            Text("\(MoneyFormatter.string(cents: totalCents)) · \(TxnDisplay.dayTitle(for: transaction.transactionDate))")
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }

    // MARK: 份数

    private var partCountControl: some View {
        HStack(spacing: DS.s3) {
            Text("拆成")
                .font(.subheadline)
            Stepper("\(partCount) 份", value: $partCount, in: TxnSplit.minParts...TxnSplit.maxParts)
                .font(.subheadline.weight(.medium).monospacedDigit())
                .accessibilityIdentifier("txn.split.count")
        }
        .padding(DS.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themeCard(radius: DS.cornerS)
    }

    // MARK: 每份金额

    private var partRows: some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            Text("点金额可改（合计需等于 \(MoneyFormatter.string(cents: totalCents))）")
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(parts.indices, id: \.self) { index in
                partRow(index: index)
            }
        }
        .padding(DS.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themeCard(radius: DS.cornerS)
    }

    private func partRow(index: Int) -> some View {
        let isActive = activePartIndex == index
        return HStack {
            Text("第 \(index + 1) 份")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .leading)
            Button {
                activePartIndex = isActive ? nil : index
                UISelectionFeedbackGenerator().selectionChanged()
            } label: {
                Text(parts[index].rawValue)
                    .font(.system(.body, design: theme.amountDesign, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(theme.palette.brand)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("第\(index + 1)份金额 \(parts[index].rawValue) 元，点击修改")
            .accessibilityIdentifier("txn.split.part\(index + 1).amount")
            Spacer()
            quickAdjust(index: index, delta: -100)
            quickAdjust(index: index, delta: 100)
        }
        .padding(.vertical, DS.s2)
        .overlay(alignment: .top) {
            if index > 0 {
                Divider()
            }
        }
        .contentShape(Rectangle())
    }

    /// ±1 元快调（精确输入走数字键盘）；钳制在正数且不超过原额。
    private func quickAdjust(index: Int, delta: Int64) -> some View {
        Button {
            let current = parts[index].cents ?? 0
            let (next, overflow) = current.addingReportingOverflow(delta)
            let candidate = overflow || next <= 0 || next > totalCents ? current : next
            guard candidate != current else { return }
            parts[index] = MoneyInputState(nonNegativeCents: candidate)
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            Image(systemName: delta < 0 ? "minus.circle" : "plus.circle")
                .font(.title3)
                .foregroundStyle(theme.palette.brand)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("第\(index + 1)份\(delta < 0 ? "减少" : "增加")一元")
        .accessibilityIdentifier("txn.split.part\(index + 1)\(delta < 0 ? ".minus" : ".plus")")
    }

    private var validationFooter: some View {
        Group {
            if let error = validationError {
                Label(
                    TxnSplit.mismatchMessage(error, money: { MoneyFormatter.string(cents: $0) })
                        ?? validationText(error),
                    systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(theme.palette.expense)
                    .accessibilityIdentifier("txn.split.mismatch")
            } else {
                Label("金额守恒，可以拆分", systemImage: "checkmark.circle.fill")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(theme.palette.income)
            }
        }
        .padding(.top, DS.s1)
    }

    private func validationText(_ error: TxnSplit.ValidationError) -> String {
        switch error {
        case .invalidTotal: return "原金额无效"
        case .invalidPartCount: return "份数需在 \(TxnSplit.minParts)…\(TxnSplit.maxParts) 之间"
        case .nonPositivePart(let index): return "第 \(index) 份金额需大于 0"
        case .overflow: return "合计超出可表示范围"
        case .mismatch: return "金额未守恒"
        }
    }

    // MARK: 逻辑

    /// 重置为均分预填（尾差进最后一份，由 TxnSplit.evenParts 保证守恒）。
    private func resetParts() {
        guard let even = TxnSplit.evenParts(totalCents: totalCents, parts: partCount) else {
            parts = []
            return
        }
        parts = even.map { MoneyInputState(nonNegativeCents: $0) }
    }

    /// 提交：先插新账（字段继承 + 防误查重置空）再删原账，最后一次 save。
    /// save 失败 → rollback（只含本次改动）+ 中文报错，原账保留在内存与磁盘。
    private func commit() {
        let centsList = parts.map { $0.cents ?? 0 }
        if let error = TxnSplit.validate(totalCents: totalCents, parts: centsList) {
            errorMessage = TxnSplit.mismatchMessage(error, money: { MoneyFormatter.string(cents: $0) })
                ?? "金额未守恒，无法拆分"
            return
        }
        guard !transaction.isDeleted else {
            errorMessage = "这笔账已被删除，请关闭本页。"
            return
        }
        let count = centsList.count
        for (index, cents) in centsList.enumerated() {
            context.insert(Transaction(
                type: transaction.type,
                amountCents: cents,
                categoryName: transaction.categoryName,
                merchant: transaction.merchant,
                note: splitNote(base: transaction.note, index: index + 1, count: count),
                transactionDate: transaction.transactionDate,
                source: transaction.source,
                platform: transaction.platform,
                // A1（2026-12-11 交互审查补漏）：统计/预算豁免随拆分继承——已标「不计入统计」
                // 的垫付拆成多期后若不继承，子账整体回流统计；已标大额豁免的拆分同理回流预算。
                excludeFromStats: transaction.excludeFromStats ?? false,
                excludeFromBudget: transaction.excludeFromBudget ?? false,
                accountName: transaction.accountName,
                toAccountName: transaction.toAccountName,
                // 事实标记继承：报销标注随拆分保留；退款关联/定期溯源不复制（禁止拆分的类型到不了这里）；
                // 专项归属随拆分继承（拆的是同一笔钱，仍属于同一次专项）；
                // 安全可花三态直存（只对收入有意义，随原值走）
                isReimbursable: transaction.isReimbursableFlag,
                collectionUUID: transaction.collectionUUID,
                includeInSafeToSpend: transaction.includeInSafeToSpend))
        }
        context.delete(transaction)
        do {
            try context.save()
        } catch {
            context.rollback()
            errorMessage = "保存失败，原账目未变动，请重试。"
            return
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onCompleted?()
        dismiss()
    }

    private func splitNote(base: String?, index: Int, count: Int) -> String? {
        let suffix = "（拆分 \(index)/\(count)）"
        if let base, !base.isEmpty {
            return base + suffix
        }
        return suffix
    }
}
