import SwiftUI
import SwiftData
import UIKit
import LedgerCore

/// OCR 确认页（spec §26 + UI 方案 §4.4，全 App 最重要的交互）：
/// 大金额 + 置信徽章 + 彩色分类网格 + 平台·时间 + [确认记账]。
/// 状态机（discovery §6.11）：highConfidence / mediumConfidence / lowConfidence /
/// multiAmount / statusFailed / statusProcessing / noAmount。
struct ConfirmationView: View {
    @Environment(\.appTheme) private var theme
    let result: PaymentResult
    let imageData: Data?
    var onFinished: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allTransactions: [Transaction]
    @Query private var gridCategories: [Category]
    @Query private var accounts: [Account]
    @Query private var collections: [SpendingCollection]

    @State private var amountCents: Int64?
    @State private var merchant: String
    @State private var category: String
    @State private var account: String
    @State private var date: Date
    @State private var amountEditText = ""
    @State private var showAmountEditor = false
    /// A9（2026-12-11 交互审查）：无效金额不得静默关 sheet——报错并留在原处。
    @State private var amountEditError: String?
    @State private var showMerchantEditor = false
    @State private var showImageZoom = false
    @State private var duplicateExisting: Transaction?
    @State private var showDuplicate = false
    @State private var showExistingRecord = false
    @State private var learnedApplied = false
    @State private var learnedFromHistory = false
    /// 退款关联的原支出（仅退款态出现）。
    @State private var relatedOriginal: Transaction?
    /// 用户改过金额（候选 chips 或手动输入）后，「请核对」提示恢复中性。
    @State private var amountAdjusted = false
    /// 所属专项（nil = 日常开销）。用户手动选过后，改日期不再自动改写（collectionAdjusted）。
    @State private var collectionID: UUID?
    @State private var collectionAdjusted = false
    @State private var showCollectionPicker = false
    /// 保存成功动画。
    @State private var saved = false
    /// A6 修复（2026-12-10 交互审查）：保存失败不再吞错——不播成功动画、不关页，如实报错。
    @State private var saveErrorMessage: String?
    /// A7 修复：取消/下滑放弃前先确认（与手动记账页同规则）。快照在 onAppear 学习套用之后取。
    @State private var showDiscardConfirm = false
    @State private var initialSnapshot: ConfirmationSnapshot?

    private struct ConfirmationSnapshot: Equatable {
        var amount: Int64?
        var merchant: String
        var category: String
        var account: String
        var date: Date
        var collection: UUID?
        var related: UUID?
    }

    private var hasUnsavedChanges: Bool {
        guard let s = initialSnapshot else { return false }
        return amountCents != s.amount || merchant != s.merchant || category != s.category
            || account != s.account || date != s.date || collectionID != s.collection
            || relatedOriginal?.uuid != s.related
    }

    init(result: PaymentResult, imageData: Data?, onFinished: @escaping () -> Void) {
        self.result = result
        self.imageData = imageData
        self.onFinished = onFinished
        _amountCents = State(initialValue: result.amountCents)
        _merchant = State(initialValue: result.merchant ?? "")
        _category = State(initialValue: result.suggestedCategory)
        _account = State(initialValue: SystemAccounts.name(for: result.platform))
        // 时间取截图里的支付时间（spec §6 扩展）；没识别到才回退当前时间
        _date = State(initialValue: result.paymentDate ?? Date())
        _allTransactions = Query(sort: \Transaction.transactionDate, order: .reverse)
        _gridCategories = Query(LedgerStore.categories(kind: result.suggestedType))
        _accounts = Query(LedgerStore.accounts())
    }

    private var txnType: TxnType { result.suggestedType }

    var body: some View {
        Group {
            switch result.status {
            case .failed, .processing:
                blockedPage
            default:
                confirmationPage
            }
        }
        // 纸底覆盖全部 8 态（失败/处理中/正常确认）；不改动状态机与可访问性标识。
        .background { ThemePageBackground() }
        .presentationDetents([.large])
    }

    // MARK: - 失败 / 处理中：绝不记成功支出（spec §23）

    private var blockedPage: some View {
        VStack(spacing: DS.s5) {
            Spacer()
            Image(systemName: result.status == .failed ? "xmark.octagon" : "clock.badge.exclamationmark")
                .font(.system(size: 48))
                .foregroundStyle(.tertiary)
            Text(result.status == .failed ? "这是一张支付失败页面" : "支付还在处理中")
                .font(.title3.weight(.semibold))
            Text("不会记录为支出，请等支付成功后再截图记账。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("好的") { onFinished(); dismiss() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            Spacer()
        }
        .padding(DS.s6)
    }

    // MARK: - 正常确认页

    private var confirmationPage: some View {
        ScrollView {
            VStack(spacing: DS.s5) {
                headerRow
                amountSection
                if !result.amountCandidates.isEmpty && amountIsUncertain {
                    candidateChips
                }
                merchantSection
                categoryGrid
                accountSection
                // A10（2026-12-11 交互审查）：集合只在支出上有效（保存路径会丢弃收入的集合归属），
                // 收入/退款页干脆不给出可点控件，杜绝「可选了却不生效」的行为脱节。
                if txnType == .expense {
                    collectionSection
                }
                if result.status == .refund {
                    refundLinkSection
                }
                platformDateRow
                if result.status == .unknown {
                    Label("未能确认支付状态，保存前请自行核对。", systemImage: "questionmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                saveButton
            }
            .padding(DS.s6)
            .overlay {
                // 保存成功：勾选弹跳（UI 方案 §4.4 的品牌时刻）
                if saved {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 72))
                        .foregroundStyle(.green)
                        .background(Circle().fill(.background).padding(6))
                        .scaleEffect(saved ? 1 : 0.3)
                        .animation(.spring(duration: 0.4, bounce: 0.5), value: saved)
                        .accessibilityLabel("已保存")
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("取消") {
                    // A7 修复：有改动先确认放弃，与手动记账页同一交互规则。
                    if hasUnsavedChanges {
                        showDiscardConfirm = true
                    } else {
                        onFinished(); dismiss()
                    }
                }
            }
        }
        .onAppear(perform: applyLearning)
        .onChange(of: amountCents) { _, _ in
            // A2 修复：金额变化后原自动关联可能已不在候选里（如改大退款额）——失效即清，
            // 杜绝页面说「可以不关联直接保存」却仍把旧关联写库的「隐形关联」。
            validateRelatedOriginal()
        }
        .onChange(of: date) { _, newDate in
            // 还没手动选过集合时，日期改动重新推荐（手动选过 = 用户意图，不覆盖）；只对支出（A10）
            if !collectionAdjusted, txnType == .expense { collectionID = suggestedCollection(on: newDate) }
            validateRelatedOriginal()
        }
        .interactiveDismissDisabled(hasUnsavedChanges)
        .confirmationDialog("要放弃这笔账吗？", isPresented: $showDiscardConfirm, titleVisibility: .visible) {
            Button("放弃更改", role: .destructive) {
                onFinished(); dismiss()
            }
            Button("继续编辑", role: .cancel) {}
        }
        .sheet(isPresented: $showCollectionPicker) {
            CollectionRadioSheet(selection: $collectionID)
        }
        // 金额编辑
        .sheet(isPresented: $showAmountEditor) {
            NavigationStack {
                VStack(spacing: DS.s4) {
                    TextField("金额", text: $amountEditText)
                        .font(.system(size: 40, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.center)
                        .padding(.top, DS.s6)
                        .accessibilityIdentifier("confirm.amount.field")
                    Text("元")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    // A9：无效输入（空 / 0 / 12.345 这类）不再静默关 sheet，红色原因留在本页
                    if let amountEditError {
                        Text(amountEditError)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, DS.s4)
                            .accessibilityIdentifier("confirm.amount.error")
                    }
                    Spacer()
                }
                .background { ThemePageBackground() }
                .navigationTitle("修改金额")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("确定") {
                            if let cents = MoneyParser.parse(amountEditText), cents > 0 {
                                amountCents = cents
                                amountAdjusted = true
                                amountEditError = nil
                                showAmountEditor = false
                            } else {
                                amountEditError = amountEditText.trimmingCharacters(in: .whitespaces).isEmpty
                                    ? "请输入金额"
                                    : "没认出这个金额：请输入正数，最多两位小数"
                            }
                        }
                        .fontWeight(.semibold)
                        .accessibilityIdentifier("confirm.amount.confirm")
                    }
                }
                .onChange(of: amountEditText) { _, _ in amountEditError = nil }
            }
            .presentationDetents([.height(260)])
            .onAppear { amountEditError = nil }
        }
        // 商户编辑
        .alert("商户", isPresented: $showMerchantEditor) {
            TextField("商户（可留空）", text: $merchant)
            Button("确定") {}
            Button("清空", role: .destructive) { merchant = "" }
        } message: {
            Text("商户名会用于以后的分类推荐。")
        }
        // 截图放大
        .fullScreenCover(isPresented: $showImageZoom) {
            if let imageData, let image = UIImage(data: imageData) {
                ZoomableImageView(image: image)
                    .ignoresSafeArea()
                    .onTapGesture { showImageZoom = false }
            }
        }
        // 重复检测警告（PRD 验收 #4：同一张截图/同笔交易不重复入账）
        .alert("可能已经记过了", isPresented: $showDuplicate) {
            Button("查看已有记录") {
                // alert 收起与 sheet 呈现同帧会冲突，延后一拍再弹（SwiftUI 已知时序行为）
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { showExistingRecord = true }
            }
            Button("仍然添加") { forceSave() }
            Button("取消", role: .cancel) {}
        } message: {
            if let existing = duplicateExisting {
                Text("这笔 \(MoneyFormatter.string(cents: existing.amountCents))（\(TxnDisplay.dayTitle(for: existing.transactionDate))）可能已经记录过。")
            }
        }
        .sheet(isPresented: $showExistingRecord) {
            if let existing = duplicateExisting {
                NavigationStack { TransactionDetailView(transaction: existing) }
            }
        }
        .alert("记账未成功", isPresented: Binding(
            get: { saveErrorMessage != nil },
            set: { if !$0 { saveErrorMessage = nil } })) {
            Button("我知道了", role: .cancel) {}
        } message: {
            Text(saveErrorMessage ?? "")
        }
        .sensoryFeedback(.success, trigger: saved)
    }

    // MARK: 头部（截图缩略图 + 平台/状态）

    private var headerRow: some View {
        HStack(spacing: DS.s4) {
            if let imageData, let image = UIImage(data: imageData) {
                Button { showImageZoom = true } label: {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 64, height: 64)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "plus.magnifyingglass")
                                .font(.caption2)
                                .foregroundStyle(.white)
                                .padding(4)
                                .background(.black.opacity(0.45), in: Circle())
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("查看截图大图")
            }
            VStack(alignment: .leading, spacing: DS.s1) {
                Label(TxnDisplay.platform(result.platform), systemImage: platformSymbol)
                    .font(.subheadline.weight(.medium))
                confidenceBadge
            }
            Spacer()
        }
    }

    /// 置信徽章（UI 方案 §4.4）：高=绿「置信」、中=橙「请核对」、低=红「手动确认」。
    private var confidenceBadge: some View {
        let level = confidenceLevel
        let (text, symbol, color): (String, String, Color) = switch level {
        case .high: ("置信", "checkmark.seal.fill", .green)
        case .medium: ("请核对", "exclamationmark.triangle.fill", .orange)
        case .low: ("手动确认", "hand.raised.fill", .red)
        }
        return Label(text, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, DS.s2)
            .padding(.vertical, 3)
            .background(color.opacity(0.12), in: Capsule())
            .accessibilityLabel("识别置信度：\(text)")
    }

    private enum ConfidenceLevel { case high, medium, low }

    private var confidenceLevel: ConfidenceLevel {
        if result.status == .unknown { return result.amountConfidence >= 0.7 ? .medium : .low }
        if result.amountConfidence >= 0.95 && !result.warnings.contains(.multipleStrongAmounts) { return .high }
        if result.amountConfidence >= 0.70 { return .medium }
        return .low
    }

    // MARK: 金额

    private var amountIsUncertain: Bool {
        result.amountConfidence < 0.95 || result.warnings.contains(.multipleStrongAmounts)
    }

    /// OCR 置信不足或存在多个强候选时提示核对；用户手动改过即恢复中性。
    private var amountNeedsAttention: Bool {
        !amountAdjusted && amountIsUncertain
    }

    private var hintText: String {
        amountNeedsAttention ? "请核对金额 · 点击修改" : "点击修改"
    }

    private var amountSection: some View {
        Button {
            amountEditText = amountCents.map { MoneyFormatter.digits(cents: $0) } ?? ""
            showAmountEditor = true
        } label: {
            VStack(spacing: DS.s1) {
                if let cents = amountCents {
                    Text(MoneyFormatter.string(cents: cents))
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(hintText)
                        .font(.caption)
                        .foregroundStyle(amountNeedsAttention ? Color.orange : Color.secondary)
                } else {
                    Text("没有找到足够可信的支付金额")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Text("点击手动输入")
                        .font(.caption)
                        .foregroundStyle(.tint)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private var candidateChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DS.s2) {
                ForEach(result.amountCandidates.prefix(4), id: \.self) { candidate in
                    if candidate.amountCents != amountCents {
                        Button {
                            amountCents = candidate.amountCents
                            amountAdjusted = true
                            UISelectionFeedbackGenerator().selectionChanged()
                        } label: {
                            Text(MoneyFormatter.string(cents: candidate.amountCents))
                                .font(.footnote)
                                .monospacedDigit()
                                .padding(.horizontal, DS.s3)
                                .padding(.vertical, DS.s1)
                                .background(.fill.quaternary, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: 商户

    private var merchantSection: some View {
        Button {
            showMerchantEditor = true
        } label: {
            HStack(spacing: DS.s2) {
                Image(systemName: "storefront")
                    .foregroundStyle(.secondary)
                Text(merchant.isEmpty ? "填写商户（可选）" : merchant)
                    .foregroundStyle(merchant.isEmpty ? .tertiary : .primary)
                Spacer()
            }
            .padding(DS.s3)
            .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: 分类网格（彩色 chip，4 列）

    private var categoryGrid: some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            if learnedFromHistory {
                Text("已按「\(merchant)」历史推荐")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: DS.s2), count: 4),
                      spacing: DS.s2) {
                ForEach(gridCategories) { item in
                    let isSelected = item.name == category
                    let color = CategoryStyle.color(named: item.name, kind: txnType)
                    Button {
                        category = item.name
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 17, weight: .semibold))
                            Text(item.name)
                                .font(.caption2)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, DS.s2)
                        .background(
                            isSelected ? color : color.opacity(0.14),
                            in: RoundedRectangle(cornerRadius: DS.cornerS, style: .continuous))
                        .foregroundStyle(isSelected ? Color.white : color)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                }
            }
        }
    }

    // MARK: 账户（钱迹对标：每笔必挂账户，OCR 按平台预选）

    private var accountSection: some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            Text("账户")
                .font(.caption2)
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.s2) {
                    ForEach(accounts) { item in
                        let isSelected = account == item.name
                        Button {
                            account = item.name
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
                                isSelected ? theme.palette.brand.opacity(0.14) : Color(.tertiarySystemFill),
                                in: Capsule())
                            .foregroundStyle(isSelected ? theme.palette.brand : Color.secondary)
                            .overlay {
                                if isSelected {
                                    Capsule().strokeBorder(theme.palette.brand, lineWidth: 1)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.name)
                        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                    }
                }
            }
        }
    }

    // MARK: 退款关联（优化点 #3）

    /// 同商户 / 近期支出里的候选原单。
    private var refundCandidates: [RefundMatcher.Candidate] {
        guard result.status == .refund, let cents = amountCents else { return [] }
        return RefundMatcher.candidates(refundAmountCents: cents,
                                        refundDate: date,
                                        merchantKey: Dedupe.merchantKey(merchant.isEmpty ? nil : merchant),
                                        entries: allTransactions.map(\.ledgerEntry))
    }

    private var refundLinkSection: some View {
        let candidates = refundCandidates
        return VStack(alignment: .leading, spacing: DS.s2) {
            Text("关联原支出（统计按净支出抵扣）")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
            if candidates.isEmpty {
                Text("近 90 天没有找到可能对应的支出，可以不关联直接保存。")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } else {
                ForEach(candidates, id: \.entry.id) { candidate in
                    let isSelected = relatedOriginal?.uuid == candidate.entry.id
                    Button {
                        relatedOriginal = isSelected ? nil : allTransactions.first { $0.uuid == candidate.entry.id }
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        HStack(spacing: DS.s2) {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(isSelected ? theme.palette.brand : Color(.tertiarySystemFill))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(candidate.entry.merchantName ?? candidate.entry.categoryName ?? "支出")
                                    .font(.subheadline)
                                Text(TxnDisplay.dayTitle(for: candidate.entry.transactionDate))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(MoneyFormatter.string(cents: candidate.entry.amountCents))
                                .font(.subheadline.monospacedDigit())
                        }
                        .padding(DS.s3)
                        .background(isSelected ? theme.palette.brand.opacity(0.08) : Color(.tertiarySystemFill),
                                    in: RoundedRectangle(cornerRadius: DS.cornerS, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: 平台 / 时间

    private var platformDateRow: some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            DatePicker("", selection: $date, displayedComponents: [.date, .hourAndMinute])
                .labelsHidden()
                .font(.subheadline)
                .environment(\.locale, Locale(identifier: "zh_CN"))
            if result.paymentDate != nil {
                Text("支付时间识别自截图，可修改")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var platformSymbol: String {
        switch result.platform {
        case .wechat: "message.circle"
        case .alipay: "a.circle"
        case .other: "creditcard"
        case .unknown: "questionmark.circle"
        }
    }

    private var saveButton: some View {
        Button {
            attemptSave()
        } label: {
            Text(amountCents == nil ? "手动输入金额" : "确认记账")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(saved)
    }

    // MARK: - 逻辑

    /// 历史学习优先于关键词推荐（spec §28），90 天内有效；
    /// Stage 40：精确商户规则未命中时，接历史明细模糊学习（商户互含评分，仅作推荐、可改）。
    private func applyLearning() {
        guard !learnedApplied else { return }
        learnedApplied = true
        let learned = LedgerStore.learnedCategory(for: result.merchant, context: context)
            ?? LedgerStore.historyCategoryHint(for: result.merchant ?? "", context: context)
        if let learned {
            if learned != category { learnedFromHistory = true }
            category = learned
        }
        if result.status == .refund {
            relatedOriginal = allTransactions.first { $0.uuid == refundCandidates.first?.entry.id }
        }
        // 集合推荐只对支出做（收入/退款保存时会丢弃，A10——别给无效归属埋点）
        if txnType == .expense {
            collectionID = suggestedCollection(on: date)
        }
        // A7：学习/自动推荐套用完成后再取快照——自动改动不算「用户改动」。
        initialSnapshot = ConfirmationSnapshot(amount: amountCents, merchant: merchant, category: category,
                                               account: account, date: date, collection: collectionID,
                                               related: relatedOriginal?.uuid)
    }

    /// A2 修复：退款关联的候选随金额/日期实时重算，但旧关联不会自己消失——
    /// 用户改大退款额后候选区显示「可以不关联直接保存」，旧关联却仍随保存生效。
    /// 此处在金额/日期变化后校验：已选关联不在当前候选里 → 清空（只清不重选，选不选交还用户）。
    private func validateRelatedOriginal() {
        guard result.status == .refund, let related = relatedOriginal,
              !refundCandidates.contains(where: { $0.entry.id == related.uuid }) else { return }
        relatedOriginal = nil
    }

    /// 记账日期恰好落在唯一一个「起止都填了」的专项内 → 默认归入它；否则日常（不猜）。
    private func suggestedCollection(on date: Date) -> UUID? {
        CollectionMath.suggestedCollectionID(on: date, in: collections.map(\.record), calendar: Calendar.current)
    }

    // MARK: 集合（Stage 30）

    /// 确认页可挑的专项最多 4 个（按 `ordered` 状态排序）；其余走「全部…」。
    /// 显示规则与首页一致：只手动「从首页收起」的隐藏（2026-11-27 起无日期自动收起）。
    private var visibleCollections: [SpendingCollection] {
        let now = Date()
        let calendar = Calendar.current
        return CollectionMath.ordered(collections.map(\.record), now: now, calendar: calendar)
            .filter { CollectionMath.isHomeVisible($0) }
            .compactMap { record in collections.first { $0.uuid == record.id } }
    }

    private var collectionSection: some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            Text("集合")
                .font(.caption2)
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.s2) {
                    chip(id: nil as UUID?, name: LedgerStore.Collections.dailyName, symbol: "sun.max.fill")
                    ForEach(Array(visibleCollections.prefix(4).enumerated()), id: \.element.uuid) { _, item in
                        chip(id: item.uuid, name: item.name, symbol: item.displaySymbol)
                    }
                    Button {
                        showCollectionPicker = true
                    } label: {
                        Label("全部…", systemImage: "ellipsis.circle")
                            .font(.footnote)
                            .padding(.horizontal, DS.s3)
                            .padding(.vertical, 7)
                            .background(Color(.tertiarySystemFill), in: Capsule())
                            .foregroundStyle(Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("confirm.collection.more")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("集合")
    }

    private func chip(id: UUID?, name: String, symbol: String) -> some View {
        let isSelected = collectionID == id
        return Button {
            collectionID = id
            collectionAdjusted = true
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                Text(name)
                    .lineLimit(1)
            }
            .font(.footnote)
            .padding(.horizontal, DS.s3)
            .padding(.vertical, 7)
            .background(
                isSelected ? theme.palette.brand.opacity(0.14) : Color(.tertiarySystemFill),
                in: Capsule())
            .foregroundStyle(isSelected ? theme.palette.brand : Color.secondary)
            .overlay {
                if isSelected {
                    Capsule().strokeBorder(theme.palette.brand, lineWidth: 1)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier(id.map { "confirm.collection.chip.\($0.uuidString)" }
                                 ?? "confirm.collection.chip.daily")
    }

    private func attemptSave() {
        guard let cents = amountCents, cents > 0 else {
            amountEditText = ""
            showAmountEditor = true
            return
        }
        let merchantFinal = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = Dedupe.merchantKey(merchantFinal.isEmpty ? nil : merchantFinal)
        let fingerprint = Dedupe.fingerprint(platform: result.platform,
                                             amountCents: cents,
                                             merchantKey: key,
                                             date: date)
        let hash = imageData.map(Hashing.sha256Hex)
        if let existing = LedgerStore.findDuplicate(fingerprint: fingerprint,
                                                    contentHash: hash,
                                                    context: context) {
            duplicateExisting = existing
            showDuplicate = true
            return
        }
        save(contentHash: hash, fingerprint: fingerprint)
    }

    /// 用户在重复警告里选择「仍然添加」：按当前内容直接落账（指纹照存，下次同图仍会警告）。
    private func forceSave() {
        guard let cents = amountCents, cents > 0 else { return }
        let merchantFinal = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = Dedupe.merchantKey(merchantFinal.isEmpty ? nil : merchantFinal)
        let fingerprint = Dedupe.fingerprint(platform: result.platform,
                                             amountCents: cents,
                                             merchantKey: key,
                                             date: date)
        save(contentHash: imageData.map(Hashing.sha256Hex), fingerprint: fingerprint)
    }

    private func save(contentHash: String?, fingerprint: String?) {
        guard let cents = amountCents else { return }
        let merchantFinal = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        context.insert(Transaction(
            type: txnType,
            amountCents: cents,
            categoryName: category,
            merchant: merchantFinal.isEmpty ? nil : merchantFinal,
            transactionDate: date,
            source: .screenshotPicker,
            platform: result.platform,
            ocrAmountConfidence: result.amountConfidence,
            contentHash: contentHash,
            fingerprint: fingerprint,
            isRefund: result.status == .refund,
            relatedTransactionId: relatedOriginal?.uuid,
            accountName: account,
            collectionUUID: txnType == .expense ? collectionID : nil))
        if !merchantFinal.isEmpty {
            LedgerStore.learnMerchantRule(merchant: merchantFinal, category: category, context: context)
        }
        UserDefaults.standard.set(account, forKey: "defaultAccountName")
        // A6 修复（2026-12-10 交互审查）：save 失败回滚并如实报错，绝不播「已保存」成功动画。
        do {
            try context.save()
        } catch {
            context.rollback()
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            saveErrorMessage = "本地数据无法写入（可能是手机存储空间已满）。请清理存储空间后重试，本页内容已保留。"
            return
        }
        saved = true
        // 勾选弹跳后自动收起（UI 方案 §4.4）
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            onFinished()
            dismiss()
        }
    }
}

/// 截图放大查看（即用即弃：只在内存）。
struct ZoomableImageView: View {
    let image: UIImage

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFit()
    }
}
