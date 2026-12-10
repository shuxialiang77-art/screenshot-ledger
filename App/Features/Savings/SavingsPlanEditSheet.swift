import SwiftUI
import SwiftData
import LedgerCore

// MARK: - 储蓄计划表单（新建/编辑）
//
// 主计划轮增强：
// - 参考方案卡：LedgerCore 规则引擎按当前表单（金额/期限/已选银行）输出最多 2 个「存法 + 银行」，
//   采用只写存法与银行，不覆盖金额/期限/目标；不构成收益承诺、不构成金融产品推荐。
// - 参考利率：选中银行后可见完整六档 + 活期利率（BankRateDetailView），支持与另一家银行逐档对比。
// - 储蓄能力参考：用最近 3 个完整记账月的收支估算月均结余，中性提示计划金额与结余的关系
//   （记账可能不完整，仅供参考；不说「存不起」）。
// - 新建定位：已有主计划时新计划自动成为备用方案（共用储蓄池测算）。

struct SavingsPlanEditSheet: View {
    @Environment(\.appTheme) private var theme
    let existing: SavingsPlan?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allPlans: [SavingsPlan]
    @Query(sort: \Transaction.transactionDate, order: .reverse) private var transactions: [Transaction]

    @State private var name = ""
    @State private var monthlyText = ""
    @State private var initialText = ""
    @State private var targetText = ""
    @State private var startDate = Date()
    @State private var totalMonthsText = "36"
    @State private var strategy: SavingsStrategyKind = .monthlySlip1Y
    /// 具体银行；nil 仅出现在「编辑旧版计划」时 = 保留旧档位，不静默换银行。
    @State private var bank: SavingsBank?
    /// 用户是否主动改过银行：未改时推荐引擎自由选行，改过则尊重用户选择。
    @State private var bankTouched = false
    /// 旧版计划的档位（bank 为 nil 时作为利率回退）。
    @State private var legacyTier: BankTier = .stateOwned
    @State private var inputError: String?
    @State private var showGuide = false
    @State private var showRateDetail = false
    /// 已保存：收起动画期间再点「完成」不会重复建计划。
    @State private var isSaved = false
    /// 打开时的表单快照 + 放弃确认（Arena UX 复审 2026-11-27）。
    @State private var initialForm: FormSnapshot?
    @State private var showDiscardConfirm = false

    private let quickHorizons = [12, 36, 60, 120]
    private let maxMonths = 600

    /// 编辑旧版（未选具体银行）计划 = true：银行选择里多一个「保留旧版档」选项。
    private var isLegacyEdit: Bool { existing != nil && existing?.bank == nil }

    /// 已有主计划（新建计划将作为备用方案）。
    private var hasPrimary: Bool { allPlans.contains { $0.isPrimaryPlan } }

    var body: some View {
        Form {
            Section {
                TextField("名称（如：每月存 5000）", text: $name)
                TextField("每月存入（元）", text: $monthlyText)
                    .keyboardType(.decimalPad)
                    .monospacedDigit()
                TextField("初始本金（元，没有可不填）", text: $initialText)
                    .keyboardType(.decimalPad)
                    .monospacedDigit()
                TextField("目标金额（元，可选）", text: $targetText)
                    .keyboardType(.decimalPad)
                    .monospacedDigit()
                if let hint = targetHint {
                    Text(hint)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if let capacity = capacityText {
                    Label { Text(capacity) } icon: { Image(systemName: "chart.bar.doc.horizontal") }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                DatePicker("开始月份", selection: $startDate, displayedComponents: .date)
                    .environment(\.locale, Locale(identifier: "zh_CN"))
            } header: {
                Text("存钱计划")
            } footer: {
                if existing == nil, hasPrimary {
                    Text("每月存入是计划基准，实际每月存多存少都没关系——主计划建好后可在详情页逐笔记账。已有主计划：这次新建的会作为备用方案，与主计划共用储蓄池测算。")
                } else {
                    Text("每月存入是计划基准，实际每月存多存少都没关系——建好计划后可以在详情页逐笔记账。")
                }
            }
            .themeListRow()

            Section {
                HStack(alignment: .firstTextBaseline) {
                    TextField("存多久", text: $totalMonthsText)
                        .keyboardType(.numberPad)
                        .monospacedDigit()
                    Text("个月")
                        .foregroundStyle(.secondary)
                }
                if let conversion = monthsConversion {
                    Text(conversion)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: DS.s2) {
                    ForEach(quickHorizons, id: \.self) { months in
                        Button("\(months) 个月") { totalMonthsText = "\(months)" }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
            } header: {
                Text("存多久")
            } footer: {
                if let months = parsedMonths, months >= 1, months <= maxMonths, months > 120 {
                    Text("1–600 个月随便填；曲线与策略对比都画到规划期为止。超过 10 年的规划按当前参考利率长期不变测算——近年存款利率已多次下调，长期结果仅供量级参考。编辑已有计划时：缩短规划期或改动开始月份后，落在计划区间外的存入记录不再计入进度（记录本身保留，详情页会如实显示）。")
                } else {
                    Text("1–600 个月随便填；曲线与策略对比都画到规划期为止，到期后继续滚存的收益不在图内。编辑已有计划时：缩短规划期或改动开始月份后，落在计划区间外的存入记录不再计入进度（记录本身保留）。")
                }
            }
            .themeListRow()

            Section {
                Picker("存款方式", selection: $strategy) {
                    ForEach(SavingsStrategyKind.allCases, id: \.self) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                Text(strategy.summary)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button {
                    showGuide = true
                } label: {
                    Label("每种存法什么差别、适合谁？", systemImage: "book")
                        .font(.subheadline)
                }
            } header: {
                Text("怎么存")
            } footer: {
                Text("如果这笔钱可能用于近期生活支出，建议先留出必要的应急资金再锁定定期。")
            }
            .themeListRow()

            if !recommendations.isEmpty {
                Section {
                    SavingsRecommendationCard(recommendations: recommendations,
                                              currentStrategy: strategy,
                                              currentBank: bank) { rec in
                        adopt(rec)
                    }
                } header: {
                    Text("参考方案（按当前表单测算）")
                } footer: {
                    Text("由本机规则从安装包内的静态参考利率中筛选：先按「存单期能否放进规划期」硬筛，再按同口径预计利息与流动性排序，最多两个。采用只改「存款方式」与「参考银行」，不改动金额、期限与目标。参考方案不构成收益承诺、不构成金融产品推荐。")
                }
                .themeListRow()
            }

            Section {
                Picker("参考银行", selection: bankBinding) {
                    if isLegacyEdit {
                        Text("保留旧版档（\(legacyTier.displayName)）").tag(SavingsBank?.none)
                    }
                    ForEach(SavingsBank.allCases, id: \.self) { bank in
                        Text(bank.displayName).tag(SavingsBank?.some(bank))
                    }
                }
                if let rates = bankRatesFooter {
                    Text(rates)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if bank != nil {
                    Button {
                        showRateDetail = true
                    } label: {
                        Label("查看完整利率表与银行对比", systemImage: "tablecells")
                            .font(.subheadline)
                    }
                }
            } header: {
                Text("参考利率")
            } footer: {
                Text("利率为 2026-10 按各行官网调研的挂牌参考值（数据截至 2026-10，不代表实时数据）；不同银行差异真实存在，实际以银行执行为准。保存时锁定当前利率快照。")
            }
            .themeListRow()

            if let preview = previewProjection {
                Section {
                    HStack {
                        previewCell("预计累计投入", preview.totalPrincipalCents)
                        Spacer()
                        previewCell("预计利息", preview.totalInterestCents)
                        Spacer()
                        previewCell("期末预计", preview.finalTotalCents)
                    }
                } header: {
                    Text("测算预览")
                } footer: {
                    Text("按当前表单的金额、期限与利率即时模拟；利息为持有到期口径，提前支取按活期计息。")
                }
                .themeListRow()
            }

            if let inputError {
                Text(inputError)
                    .font(.footnote)
                    .foregroundStyle(theme.palette.overspend)
                    .themeListRow()
            }
        }
        .themeListScrollBackground()
        .background { ThemePageBackground() }
        .navigationTitle(existing == nil ? "新建储蓄计划" : "编辑储蓄计划")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("取消") {
                    if hasUnsavedInput {
                        showDiscardConfirm = true
                    } else {
                        dismiss()
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("保存") { save() }
                    .fontWeight(.semibold)
            }
        }
        .sheet(isPresented: $showGuide) {
            NavigationStack { SavingsStrategyGuideView() }
                .presentationDetents([.large])
        }
        .sheet(isPresented: $showRateDetail) {
            NavigationStack {
                if let bank {
                    BankRateDetailView(bank: bank)
                }
            }
            .presentationDetents([.large])
        }
        .interactiveDismissDisabled(hasUnsavedInput && !isSaved)
        .confirmationDialog(existing == nil ? "要放弃新建储蓄计划吗？" : "要放弃修改吗？",
                            isPresented: $showDiscardConfirm, titleVisibility: .visible) {
            Button("放弃更改", role: .destructive) { dismiss() }
            Button("继续编辑", role: .cancel) {}
        }
        .onAppear {
            if let plan = existing {
                name = plan.name
                monthlyText = MoneyFormatter.digits(cents: plan.monthlyCents)
                initialText = plan.initialCents > 0 ? MoneyFormatter.digits(cents: plan.initialCents) : ""
                targetText = plan.targetCents.map { MoneyFormatter.digits(cents: $0) } ?? ""
                startDate = plan.startDate
                totalMonthsText = "\(plan.totalMonths)"
                strategy = plan.strategy
                bank = plan.bank
                bankTouched = plan.bank != nil
                legacyTier = plan.tier
            } else if bank == nil {
                bank = .icbc
            }
            initialForm = FormSnapshot(name: name, monthlyText: monthlyText, initialText: initialText,
                                       targetText: targetText, startDate: startDate,
                                       totalMonthsText: totalMonthsText, strategy: strategy, bank: bank)
        }
    }

    /// 打开时的表单快照：取消时若有改动先确认放弃（Arena UX 复审 2026-11-27）。
    private struct FormSnapshot: Equatable {
        let name: String
        let monthlyText: String
        let initialText: String
        let targetText: String
        let startDate: Date
        let totalMonthsText: String
        let strategy: SavingsStrategyKind
        let bank: SavingsBank?
    }

    private var hasUnsavedInput: Bool {
        guard let snapshot = initialForm else { return false }
        return FormSnapshot(name: name, monthlyText: monthlyText, initialText: initialText,
                            targetText: targetText, startDate: startDate,
                            totalMonthsText: totalMonthsText, strategy: strategy, bank: bank) != snapshot
    }

    // MARK: 表单派生值

    private var bankBinding: Binding<SavingsBank?> {
        Binding(get: { bank }, set: { bank = $0; bankTouched = true })
    }

    private var parsedMonthly: Int64? {
        let text = monthlyText.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? 0 : MoneyParser.parse(text)
    }

    private var parsedInitial: Int64? {
        let text = initialText.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? 0 : MoneyParser.parse(text)
    }

    private var parsedTarget: Int64? {
        let text = targetText.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : MoneyParser.parse(text)
    }

    private var parsedMonths: Int? {
        Int(totalMonthsText.trimmingCharacters(in: .whitespaces))
    }

    /// 「约 2 年」「约 2 年 6 个月」——不换算成小数年（Arena 方案 5.2）。
    private var monthsConversion: String? {
        guard let months = parsedMonths, months >= 1, months <= maxMonths else { return nil }
        return "约 \(SavingsMath.horizonText(months: months))"
    }

    private var bankRatesFooter: String? {
        if let bank {
            var line = "\(bank.rateSummary) · 活期 \(SavingsMath.rateText(bp: bank.demandRateBp))"
            line += " · 生效 \(bank.effectiveDateText) · 来源：\(bank.sourceKind.displayName)"
            if !bank.isSpecificBank {
                line += "（不代表任何一家银行）"
            }
            return line
        }
        let tier = legacyTier
        return "\(tier.rateSummary) · 活期 \(SavingsMath.rateText(bp: tier.demandRateBp))（旧版参考档，建议选择具体银行）"
    }

    /// 目标反推提示（不计利息的保守口径）。
    private var targetHint: String? {
        guard let target = parsedTarget, target > 0, let months = parsedMonths,
              months >= 1, months <= maxMonths,
              let monthly = parsedMonthly, let initial = parsedInitial else { return nil }
        guard let required = SavingsTargetMath.monthlyRequiredCents(targetCents: target,
                                                                    initialCents: initial,
                                                                    months: months) else { return nil }
        if required == 0 {
            return "按当前数字，初始本金已覆盖目标本金。"
        }
        return "要攒到目标，平均每月需投入约 \(MoneyFormatter.digits(cents: required)) 元（不计利息的保守估算）。"
    }

    // MARK: 储蓄能力参考（收支 ↔ 储蓄联动）

    /// 最近 3 个完整自然月（不含当月）的月均结余，与每月存入对比。中性文案；数据不足不显示。
    private var capacityText: String? {
        let calendar = RecurringCalendar.current
        var months: [SavingsCapacityMonth] = []
        let now = Date()
        for offset in 1...3 {
            guard let target = calendar.date(byAdding: .month, value: -offset, to: now) else { continue }
            let comps = calendar.dateComponents([.year, .month], from: target)
            guard let year = comps.year, let month = comps.month,
                  let range = LedgerAggregator.monthRange(year: year, month: month, calendar: calendar) else { continue }
            let inMonth = transactions.filter { $0.transactionDate >= range.start && $0.transactionDate < range.end }
            months.append(SavingsCapacityMonth(
                incomeCents: inMonth.filter { $0.type == .income && !$0.isExcludedFromStats }
                    .reduce(Int64(0)) { $0 + $1.amountCents },
                expenseCents: inMonth.filter { $0.type == .expense && !$0.isExcludedFromStats }
                    .reduce(Int64(0)) { $0 + $1.amountCents }))
        }
        let monthly = parsedMonthly ?? 0
        let reference = SavingsCapacity.evaluate(months: months, monthlyCents: monthly)
        return SavingsCapacity.summaryText(reference, monthlyCents: monthly)
    }

    // MARK: 参考方案（LedgerCore 规则引擎）

    private var recommendations: [SavingsRecommendation] {
        guard let months = parsedMonths, months >= 1, months <= maxMonths,
              let monthly = parsedMonthly, let initial = parsedInitial,
              monthly + initial > 0 else { return [] }
        // 用户改过银行 → 引擎尊重该银行并给换行差额；没改过 → 引擎自由选行
        return SavingsRecommender.recommend(SavingsRecommendationInput(
            initialCents: initial, monthlyCents: monthly, totalMonths: months,
            preferredBank: bankTouched ? bank : nil))
    }

    private func adopt(_ rec: SavingsRecommendation) {
        strategy = rec.strategy
        bank = rec.bank
        bankTouched = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    /// 实时测算预览（金额/期限合法才显示）。
    private var previewProjection: SavingsProjection? {
        guard let monthly = parsedMonthly, let initial = parsedInitial,
              monthly + initial > 0,
              let months = parsedMonths, months >= 1, months <= maxMonths else { return nil }
        let input: SavingsInput
        if let bank {
            input = SavingsInput.make(strategy: strategy, bank: bank,
                                      initialCents: initial, monthlyCents: monthly, totalMonths: months)
        } else {
            input = SavingsInput.make(strategy: strategy, tier: legacyTier,
                                      initialCents: initial, monthlyCents: monthly, totalMonths: months)
        }
        return SavingsProjector.project(input)
    }

    private func previewCell(_ title: String, _ cents: Int64) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(MoneyFormatter.string(cents: cents))
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
    }

    // MARK: 保存

    private func save() {
        guard !isSaved else { return }
        let finalName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let monthlyInput = monthlyText.trimmingCharacters(in: .whitespaces)
        let initialInput = initialText.trimmingCharacters(in: .whitespaces)
        let targetInput = targetText.trimmingCharacters(in: .whitespaces)
        // 先查格式（非空但解析失败），再查数值（至少一项大于 0）。
        if !monthlyInput.isEmpty && MoneyParser.parse(monthlyInput) == nil {
            inputError = "每月存入金额格式不对，请重新输入。"
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }
        if !initialInput.isEmpty && MoneyParser.parse(initialInput) == nil {
            inputError = "初始本金格式不对，请重新输入。"
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }
        if !targetInput.isEmpty && MoneyParser.parse(targetInput) == nil {
            inputError = "目标金额格式不对，请重新输入。"
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }
        guard let months = parsedMonths else {
            inputError = "请填写规划期（1–600 的整数月）。"
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }
        guard months >= 1 && months <= maxMonths else {
            inputError = "规划期请填 1–600 个月。"
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }
        let monthly = parsedMonthly ?? 0
        let initial = parsedInitial ?? 0
        let target = parsedTarget
        guard monthly + initial > 0 || (target ?? 0) > 0 else {
            inputError = "请填写每月存入金额或初始本金（至少一项大于 0）。"
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }
        inputError = nil
        let anchor = LedgerStore.SavingsPlans.monthAnchor(startDate)
        if let plan = existing {
            // 月额变更冻结历史基准（Arena R1 P1-1）：已开始的月份按旧月额计入累计计划，
            // 新月额只对之后月份生效——改数字不改写历史。
            let calendar = RecurringCalendar.current
            func monthIndexSince(_ from: Date) -> Int {
                let nowComponents = calendar.dateComponents([.year, .month], from: Date())
                let fromComponents = calendar.dateComponents([.year, .month], from: from)
                let now = (nowComponents.year ?? 0) * 12 + (nowComponents.month ?? 0)
                let start = (fromComponents.year ?? 0) * 12 + (fromComponents.month ?? 0)
                return now - start
            }
            let elapsed = max(0, min(monthIndexSince(plan.startDate) + 1, plan.totalMonths))
            let previousMonthly = plan.monthlyCents
            plan.name = finalName.isEmpty ? "储蓄计划" : finalName
            plan.monthlyCents = monthly
            plan.initialCents = initial
            plan.startDate = anchor
            plan.totalMonths = months
            plan.strategy = strategy
            plan.tier = legacyTier
            plan.bank = bank
            plan.targetCents = target
            plan.freezeBaselineIfNeeded(previousMonthlyCents: previousMonthly, monthsElapsed: elapsed)
            // 用户主动保存 = 确认按当前参考利率重算（利率快照语义，Arena R2 P1-6）
            plan.refreshRateSnapshot()
            plan.updatedAt = Date()
        } else {
            let plan = SavingsPlan(name: finalName.isEmpty ? "储蓄计划" : finalName,
                                   monthlyCents: monthly, initialCents: initial,
                                   startDate: anchor, totalMonths: months,
                                   strategy: strategy, tier: legacyTier,
                                   bank: bank, targetCents: target)
            // 已有主计划 → 新建的是备用方案；一个计划都没有 → 第一个即主计划
            plan.isPrimary = !hasPrimary
            context.insert(plan)
        }
        try? context.save()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        isSaved = true
        dismiss()
    }
}

// MARK: - 存款方式说明（Arena 方案六：差异解释与知识提示）

/// 四种存法的说明卡（对齐 App 真实模拟口径）+ 央行科普系的存钱小知识。
/// 大额存单/国债/通知存款只作知识提示，不做模拟器（范围控制，Arena 6.8）。
struct SavingsStrategyGuideView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                ForEach(SavingsStrategyKind.allCases, id: \.self) { kind in
                    strategyCard(kind)
                }
            } header: {
                Text("四种存法怎么选")
            } footer: {
                Text("收益排序没有绝对答案：期限越长通常利息越高，代价是急用钱时只能按活期提前支取。同一计划下哪个利息最高，以计划详情页的「同口径对比」为准。右上角的 ★ 星级是本 App 的流动性通俗评分（按最长锁定期划分），不是银行评级。")
            }
            .themeListRow()

            Section {
                knowledgeRow("通知存款", "需提前 1 天/7 天通知银行约定支取，利率约为活期数倍（如 7 天 0.30%）；多数银行 5 万元起存，具体以银行规则为准。适合 3 个月内确定要用的较大额闲钱。")
                knowledgeRow("大额存单", "个人一般 20 万元起，利率高于同期限普通定存（如部分银行 3 年 1.75%），额度有限常需抢购，转让与提前支取规则各银行不同。")
                knowledgeRow("储蓄国债", "3/5 年期，利率通常高于同期限定存挂牌，国家级信用；每期额度有限，发行日抢购，提前兑取会按持有时间扣息。")
                knowledgeRow("四分储蓄法", "一笔钱拆成金额递增的几张存单，急用时只动需要的那张，其余继续吃利息。")
                knowledgeRow("72 定律", "复利下本金翻倍约需「72 ÷ 年利率」年——利率 1% 时要 72 年。注意它以利滚利为前提：单张定期是单利，只有到期本息续存才近似复利。低利率时代攒本金才是主力。")
                knowledgeRow("存款保险", "同一存款人在同一家投保机构的被保险存款，本息合计最高偿付 50 万元；超出部分不等于必然损失。大额资金可分散到不同银行。")
            } header: {
                Text("存钱小知识")
            } footer: {
                Text("资料来源：中国人民银行官网储蓄科普与各银行官网产品说明（2026-10 整理）；各产品起存金额与规则以银行/财政部当期公告为准。")
            }
            .themeListRow()
        }
        .themeListScrollBackground()
        .background { ThemePageBackground() }
        .navigationTitle("存款方式说明")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("完成") { dismiss() }
            }
        }
    }

    private func strategyCard(_ kind: SavingsStrategyKind) -> some View {
        let guide = kind.guide
        return VStack(alignment: .leading, spacing: DS.s2) {
            HStack {
                Text(kind.displayName)
                    .font(.headline)
                Spacer()
                Text(guide.liquidity)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(theme.palette.brand)
            }
            Text(guide.oneLiner)
                .font(.subheadline)
            guideRow("适合", guide.fitFor)
            guideRow("优点", guide.pros)
            guideRow("缺点", guide.cons)
        }
        .padding(.vertical, DS.s1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(kind.displayName)。\(guide.oneLiner)适合：\(guide.fitFor)。优点：\(guide.pros)。缺点：\(guide.cons)。流动性星级为本 App 通俗评分，按最长锁定期划分，非银行评级。")
    }

    private func guideRow(_ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: DS.s2) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 30, alignment: .leading)
            Text(detail)
                .font(.caption)
        }
    }

    private func knowledgeRow(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.subheadline.weight(.medium))
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}
