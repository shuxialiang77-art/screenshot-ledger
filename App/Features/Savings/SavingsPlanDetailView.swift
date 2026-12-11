import SwiftUI
import SwiftData
import Charts
import LedgerCore

/// 储蓄计划详情（主计划轮）：
/// - 主计划模式（isRoot = true 时作为 Tab 根视图）：储蓄池（初始本金 + 全部存入）→ 执行进度 →
///   增长曲线（实际 vs 计划 vs 预测）→ 到期节奏 → 策略对比 → 备用方案 → 旧资金并入 → 存入记录 → 测算口径。
/// - 备用方案模式：纯情景（初始本金 = 主计划储蓄池实时值），不记录存入、没有执行进度。
/// 分区顺序遵循「先看实际、再看预测」（Arena 10.2）；所有利息为「持有到期」模拟口径，页脚统一注明。
struct SavingsPlanDetailView: View {
    @Environment(\.appTheme) private var theme
    let plan: SavingsPlan
    /// Tab 根视图：追加备用方案区、旧资金并入入口与「新建备用方案 / 删除主计划」菜单。
    var isRoot: Bool = false

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allContributions: [SavingsContribution]
    @Query private var allPlans: [SavingsPlan]

    @State private var rangeMonths: Int = 0     // 0 = 全部
    @State private var editingContribution: SavingsContribution?
    @State private var newContribution = false
    @State private var pendingDeleteContribution: SavingsContribution?
    @State private var pendingDeleteBackup: SavingsPlan?
    @State private var promoteTarget: SavingsPlan?
    @State private var mergeTarget: SavingsPlan?
    @State private var deletePrimaryConfirm = false
    @State private var showNewBackup = false
    /// C4（2026-12-11 交互审查）：详情页原来没有编辑入口，口径说明却写着「编辑计划可改为具体银行」。
    @State private var showEditPlan = false

    private var calendar: Calendar { RecurringCalendar.current }
    private var isPrimaryPlan: Bool { plan.isPrimaryPlan }

    /// 该计划的主计划（备用方案时用于取储蓄池；主计划 = 自身）。
    private var primaryPlan: SavingsPlan? {
        isPrimaryPlan ? plan : allPlans.first { $0.isPrimaryPlan }
    }

    /// 储蓄池：主计划 = 自身初始本金 + 全部存入；备用方案 = 主计划储蓄池实时值。
    private var poolCents: Int64 {
        guard let primary = primaryPlan else { return plan.initialCents }
        return LedgerStore.SavingsPlans.poolCents(of: primary, context: context)
    }

    /// 投影：主计划用自己的利率快照与本金；备用方案把本金换成储蓄池（同一笔钱不重复计算）。
    private var projection: SavingsProjection {
        isPrimaryPlan
            ? SavingsProjector.project(plan.input)
            : SavingsProjector.project(plan.scenarioInput(poolCents: poolCents))
    }

    private var contributions: [SavingsContribution] {
        allContributions
            .filter { $0.planUUID == plan.uuid }
            .sorted { $0.contributionDate > $1.contributionDate }
    }

    /// 执行进度（实际存入 vs 每月计划；月额修改过的计划按冻结基数计算）。仅主计划有意义。
    private var progress: SavingsProgress {
        SavingsProgressCalculator.calculate(
            anchor: plan.startDate, totalMonths: plan.totalMonths,
            monthlyCents: plan.monthlyCents,
            contributions: contributions.map { SavingsContributionEntry(date: $0.contributionDate,
                                                                        amountCents: $0.amountCents) },
            asOf: Date(), calendar: calendar,
            baseline: plan.progressBaseline)
    }

    /// 曲线的实际累计线（仅主计划；备用方案是纯情景，没有实际线）。
    private var actualSeries: [SavingsActualPoint] {
        guard isPrimaryPlan else { return [] }
        return SavingsActualSeries.cumulative(anchor: plan.startDate, totalMonths: plan.totalMonths,
                                              initialCents: plan.initialCents,
                                              contributions: contributions.map {
                                                  SavingsContributionEntry(date: $0.contributionDate,
                                                                           amountCents: $0.amountCents)
                                              },
                                              asOf: Date(), calendar: calendar)
    }

    private var currentMonthIndex: Int {
        SavingsMilestones.monthIndex(of: Date(), anchor: plan.startDate, calendar: calendar)
    }

    /// 策略对比：同一现金流同一规划期，按所选银行（旧档计划按档位），期末资产降序。
    /// 备用方案按储蓄池本金对比（与其曲线口径一致）。
    private var comparison: [StrategyComparisonEntry] {
        let initial = isPrimaryPlan ? plan.initialCents : poolCents
        if let bank = plan.bank {
            return SavingsStrategyComparison.run(initialCents: initial,
                                                 monthlyCents: plan.monthlyCents,
                                                 totalMonths: plan.totalMonths, bank: bank)
        }
        return SavingsStrategyComparison.run(initialCents: initial,
                                             monthlyCents: plan.monthlyCents,
                                             totalMonths: plan.totalMonths, tier: plan.tier)
    }

    /// 图表时间范围选项：只保留不超过规划期的档位 + 全部。
    private var ranges: [(months: Int, label: String)] {
        var options: [(months: Int, label: String)] = []
        if plan.totalMonths >= 12 { options.append((12, "1年")) }
        if plan.totalMonths >= 36 { options.append((36, "3年")) }
        if plan.totalMonths >= 60 { options.append((60, "5年")) }
        if plan.totalMonths > 120 { options.append((120, "10年")) }
        options.append((0, "全部"))
        return options
    }

    private var backups: [SavingsPlan] {
        allPlans.filter { !$0.isPrimaryPlan }
    }

    var body: some View {
        List {
            heroSection
            if isPrimaryPlan {
                progressSection
            } else {
                scenarioSection
            }
            chartSection
            maturitySection
            comparisonSection
            if isRoot {
                backupsSection
                mergeBanners
            }
            if isPrimaryPlan {
                recordsSection
            }
            assumptionSection
        }
        .themeListScrollBackground()
        .background { ThemePageBackground() }
        .navigationTitle(plan.name)
        .navigationBarTitleDisplayMode(isRoot ? .large : .inline)
        .toolbar {
            if isRoot {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { showEditPlan = true } label: {
                            Label("编辑计划", systemImage: "pencil")
                        }
                        Button { showNewBackup = true } label: {
                            Label("新建备用方案", systemImage: "plus")
                        }
                        if backups.count == 1 {
                            switchPrimaryMenuButton
                        }
                        deletePrimaryMenuButton
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityIdentifier("savings.menu")
                    .accessibilityLabel("储蓄计划菜单")
                }
            }
        }
        .sheet(isPresented: $newContribution) {
            NavigationStack { ContributionEditSheet(plan: plan, existing: nil) }
                .presentationDetents([.medium, .large])
        }
        .sheet(item: $editingContribution) { contribution in
            NavigationStack { ContributionEditSheet(plan: plan, existing: contribution) }
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showNewBackup) {
            NavigationStack { SavingsPlanEditSheet(existing: nil) }
                .presentationDetents([.large])
        }
        // C4：编辑本计划（SavingsPlanEditSheet 自带 existing != nil 的更新路径与放弃确认）
        .sheet(isPresented: $showEditPlan) {
            NavigationStack { SavingsPlanEditSheet(existing: plan) }
                .presentationDetents([.large])
        }
        .confirmationDialog("删除这笔存入记录？",
                            isPresented: Binding(get: { pendingDeleteContribution != nil },
                                                 set: { if !$0 { pendingDeleteContribution = nil } }),
                            titleVisibility: .visible) {
            Button("删除记录", role: .destructive) {
                if let contribution = pendingDeleteContribution {
                    context.delete(contribution)
                    try? context.save()
                    UINotificationFeedbackGenerator().notificationOccurred(.warning)
                }
                pendingDeleteContribution = nil
            }
            Button("取消", role: .cancel) { pendingDeleteContribution = nil }
        } message: {
            Text("只删除这条存入记录，不影响任何账目。")
        }
        .confirmationDialog("删除备用方案「\(pendingDeleteBackup?.name ?? "")」？",
                            isPresented: Binding(get: { pendingDeleteBackup != nil },
                                                 set: { if !$0 { pendingDeleteBackup = nil } }),
                            titleVisibility: .visible) {
            // Arena 实施复审建议：按钮文案点名「及记录」，防止用户误以为只删计划不删存入记录。
            Button("删除方案及记录", role: .destructive) {
                if let backup = pendingDeleteBackup, backup.uuid != plan.uuid {
                    LedgerStore.SavingsPlans.delete(backup, context: context)
                    UINotificationFeedbackGenerator().notificationOccurred(.warning)
                }
                pendingDeleteBackup = nil
            }
            Button("取消", role: .cancel) { pendingDeleteBackup = nil }
        } message: {
            // C2 修复（2026-12-10 交互审查）：原文案「不影响储蓄池与存入记录」与实际行为相反——
            // delete 会级联删除该方案名下全部存入记录（旧版独立资金方案真实存在这种记录）。
            Text("删除将连同该方案名下的存入记录（若有）一并删除，无法恢复；主计划与储蓄池不受影响。")
        }
        .confirmationDialog("把「\(promoteTarget?.name ?? "")」设为主计划？",
                            isPresented: Binding(get: { promoteTarget != nil },
                                                 set: { if !$0 { promoteTarget = nil } }),
                            titleVisibility: .visible) {
            Button("设为主计划") {
                if let target = promoteTarget {
                    let saved = LedgerStore.SavingsPlans.makePrimary(target, context: context)
                    UINotificationFeedbackGenerator().notificationOccurred(saved ? .success : .error)
                }
                promoteTarget = nil
            }
            Button("取消", role: .cancel) { promoteTarget = nil }
        } message: {
            Text(promoteMessage)
        }
        .confirmationDialog("并入主计划？",
                            isPresented: Binding(get: { mergeTarget != nil },
                                                 set: { if !$0 { mergeTarget = nil } }),
                            titleVisibility: .visible) {
            Button("并入主计划") {
                if let backup = mergeTarget {
                    let saved = LedgerStore.SavingsPlans.mergeLegacyFunds(of: backup, context: context)
                    UINotificationFeedbackGenerator().notificationOccurred(saved ? .success : .error)
                }
                mergeTarget = nil
            }
            Button("取消", role: .cancel) { mergeTarget = nil }
        } message: {
            Text(mergeMessage)
        }
        .confirmationDialog("删除主计划「\(plan.name)」？",
                            isPresented: $deletePrimaryConfirm,
                            titleVisibility: .visible) {
            Button("删除主计划（连同储蓄池记录）", role: .destructive) {
                // C1 修复（2026-12-10 交互审查）：此前按钮只触觉+关页、从未真正删除（空操作）。
                LedgerStore.SavingsPlans.delete(plan, context: context)
                // 直删主计划后若还有备用方案，「有计划必有主」不变量被打破——就地修复
                // （只提升主标记，绝不移动资金或记录），避免落回「无主标记」异常兜底页。
                LedgerStore.SavingsPlans.ensurePrimary(context: context)
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                dismiss()
            }
            Button("取消", role: .cancel) { deletePrimaryConfirm = false }
        } message: {
            Text(deletePrimaryMessage)
        }
    }

    @ViewBuilder
    private var switchPrimaryMenuButton: some View {
        if let only = backups.first {
            Button(role: .destructive) { promoteTarget = only } label: {
                Label("切换主计划（备用：\(only.name)）", systemImage: "star")
            }
        }
    }

    private var deletePrimaryMenuButton: some View {
        Button(role: .destructive) { deletePrimaryConfirm = true } label: {
            Label("删除主计划", systemImage: "trash")
        }
    }

    private var deletePrimaryMessage: String {
        if backups.isEmpty {
            return "主计划承载储蓄池与全部存入记录，删除后不可恢复。确认没有需要保留的记录再操作。"
        }
        return "先把某个备用方案设为主计划（菜单里的「切换主计划」），存入记录会随储蓄池转移、一笔不丢；直接删除则连同记录一起删除。"
    }

    private var mergeMessage: String {
        let targetName = mergeTarget?.name ?? ""
        return "「" + targetName + "」的存入记录将改挂主计划，初始本金转为一条可见的存入记录（备注注明来源）。这是手动整理，不可自动撤销。"
    }

    private var promoteMessage: String {
        let targetName = promoteTarget?.name ?? ""
        var text = "储蓄池（累计投入本金 + 全部存入记录）将随主计划转移到「" + targetName + "」；当前主计划变成备用方案。存入记录一笔不丢。"
        if let target = promoteTarget {
            let recordCount = LedgerStore.SavingsPlans.contributions(of: target.uuid, context: context).count
            if target.initialCents > 0 || recordCount > 0 {
                text += "该方案自带的旧版资金（初始本金 " + MoneyFormatter.string(cents: target.initialCents)
                    + "、存入记录 " + String(recordCount) + " 笔）将一并计入储蓄池。"
            }
        }
        return text
    }

    // MARK: 头部：期末预估 + 储蓄池

    private var heroSection: some View {
        let projection = projection
        return Section {
            VStack(alignment: .leading, spacing: DS.s3) {
                Text("\(SavingsMath.horizonText(months: plan.totalMonths))规划期期末预计")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(MoneyFormatter.string(cents: projection.finalTotalCents))
                    .font(.system(size: DS.heroAmountBase, weight: .bold, design: theme.heroDesign))
                    .monospacedDigit()
                    .foregroundStyle(theme.palette.brand)
                HStack(spacing: DS.s6) {
                    heroCell("累计计划投入", projection.totalPrincipalCents)
                    heroCell("预计利息", projection.totalInterestCents)
                }
                // 储蓄池 = 真实拥有的投入（「我实际拥有多少钱」口径），与上面的预测分开
                if isPrimaryPlan {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("累计投入（储蓄池）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(MoneyFormatter.string(cents: poolCents))
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(theme.palette.income)
                        Text("初始本金 + 全部存入记录 = 累计投入口径：不含任何利息，也未记录取出与实际到账利息；与上面的预测分开。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("备用方案：基于主计划储蓄池（已实际投入 \(MoneyFormatter.string(cents: poolCents))）测算，不单独记录存入。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let yieldBp = SavingsMath.yieldBp(interestCents: projection.totalInterestCents,
                                                     principalCents: projection.totalPrincipalCents) {
                    Text("预计收益率 \(SavingsMath.rateText(bp: yieldBp))（利息 ÷ 本金）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("按计划持有的模拟估值，含尚未到账的应计利息；提前支取按活期计息。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, DS.s2)
            .listRowBackground(Color.clear)
        }
    }

    private func heroCell(_ title: String, _ cents: Int64) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(MoneyFormatter.string(cents: cents))
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
    }

    // MARK: 备用方案说明（替代执行进度区）

    private var scenarioSection: some View {
        Section {
            VStack(alignment: .leading, spacing: DS.s2) {
                Label("这是备用方案（情景测算）", systemImage: "rectangle.stack.badge.plus")
                    .font(.subheadline.weight(.medium))
                Text("备用方案不记录实际存入——储蓄与执行进度都在主计划页。它回答的是「如果换成这种存法，同一笔钱会怎样」。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, DS.s1)
            .themeListRow()
        }
    }

    // MARK: 执行进度（实际存入，主计划）

    private var progressSection: some View {
        let progress = progress
        return Section {
            VStack(alignment: .leading, spacing: DS.s2) {
                if progress.plannedThisMonthCents > 0 {
                    HStack(spacing: DS.s6) {
                        progressCell("本月计划", progress.plannedThisMonthCents)
                        progressCell("本月已存", progress.actualThisMonthCents)
                        Spacer()
                    }
                    // 「还差」用橙色提示而非红色——红色在国内金融语境偏"警告/亏损"，
                    // 与"不说失败"的原则冲突（Arena R1 P1-4）；不只靠颜色（文字已说明）。
                    HStack(spacing: DS.s1) {
                        Image(systemName: progress.monthDeltaCents > 0 ? "minus.circle" : "plus.circle")
                            .font(.caption)
                        Text(monthStatusText(progress))
                            .font(.subheadline)
                    }
                    .foregroundStyle(progress.monthDeltaCents > 0 ? Color(.systemOrange) : theme.palette.income)
                    .accessibilityElement(children: .combine)
                } else if progress.monthsElapsed == 0 {
                    Text("计划还没开始，从 \(monthText(plan.startDate)) 起算第 1 个月。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Text("规划期已结束（\(SavingsMath.horizonText(months: plan.totalMonths))）。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Divider()

                HStack(spacing: DS.s6) {
                    progressCell("累计计划", progress.plannedToDateCents)
                    progressCell("累计已存", progress.actualToDateCents)
                    if let completionBp = progress.completionBp {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("完成率")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(completionText(completionBp))
                                .font(.system(size: 17, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                        }
                    }
                }
                if plan.baselinePlannedCents != nil {
                    Text("修改过每月金额：本月及之前仍按原月额计算，新月额从下个月开始生效。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if progress.recentWindowMonths > 0 {
                    Text("最近 \(progress.recentWindowMonths) 个完整月中，\(progress.recentCompletedMonths) 个月完成了计划。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if progress.outOfRangeCents > 0 {
                    Text("另有计划开始前/结束后的存入 \(MoneyFormatter.string(cents: progress.outOfRangeCents))，不计入进度。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                if let target = plan.targetCents, target > 0 {
                    let invested = plan.initialCents + progress.actualToDateCents
                    VStack(alignment: .leading, spacing: 2) {
                        Text("目标 \(MoneyFormatter.string(cents: target)) · 已投入 \(MoneyFormatter.string(cents: min(invested, target)))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ProgressView(value: min(1, Double(invested) / Double(max(target, 1))))
                            .accessibilityLabel(targetAccessibilityLabel(target: target, invested: invested))
                    }
                    if let hint = dynamicTargetHint(progress: progress) {
                        Text(hint)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Button {
                    newContribution = true
                } label: {
                    Label("记一笔存入", systemImage: "plus.circle.fill")
                        .font(.subheadline.weight(.medium))
                }
            }
            .padding(.vertical, DS.s1)
            .themeListRow()
        } header: {
            Text("执行进度（实际存入）")
        } footer: {
            Text("实际存入是你手动记的账：存多存少都如实记录，它反映投入纪律，不等于银行账户余额。")
        }
    }

    private func progressCell(_ title: String, _ cents: Int64) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(MoneyFormatter.string(cents: cents))
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
    }

    private func monthStatusText(_ progress: SavingsProgress) -> String {
        if progress.monthDeltaCents > 0 {
            return "本月还差 \(MoneyFormatter.digits(cents: progress.monthDeltaCents)) 元。"
        }
        if progress.monthDeltaCents < 0 {
            return "本月已超额存入 \(MoneyFormatter.digits(cents: -progress.monthDeltaCents)) 元。"
        }
        return "本月刚好达成计划。"
    }

    private func targetAccessibilityLabel(target: Int64, invested: Int64) -> String {
        let percent = Int(Double(min(invested, target)) / Double(max(target, 1)) * 100)
        return "目标进度：已投入 \(MoneyFormatter.string(cents: invested))，目标 \(MoneyFormatter.string(cents: target))，完成 \(percent)%"
    }

    private func dynamicTargetHint(progress: SavingsProgress) -> String? {
        guard let target = plan.targetCents, target > 0 else { return nil }
        let invested = plan.initialCents + progress.actualToDateCents
        guard invested < target else { return nil }
        let remainingMonths = plan.totalMonths - progress.monthsElapsed
        guard remainingMonths >= 1,
              let monthly = SavingsTargetMath.monthlyRequiredCents(targetCents: target,
                                                                   initialCents: invested,
                                                                   months: remainingMonths) else { return nil }
        if monthly == 0 { return nil }
        return "距目标还差 \(MoneyFormatter.digits(cents: target - invested)) 元；此后 \(remainingMonths) 个月平均每月需存 \(MoneyFormatter.digits(cents: monthly)) 元（不计利息）。"
    }

    private func completionText(_ bp: Int) -> String {
        let whole = bp / 100
        let frac = bp % 100
        if frac == 0 { return "\(whole)%" }
        if frac % 10 == 0 { return "\(whole).\(frac / 10)%" }
        return String(format: "%d.%02d%%", whole, frac)
    }

    private func monthText(_ date: Date) -> String {
        let components = calendar.dateComponents([.year, .month], from: date)
        return "\(components.year ?? 0) 年 \(components.month ?? 0) 月"
    }

    // MARK: 增长曲线（实际 vs 计划 vs 预测）

    private var chartSection: some View {
        Section {
            ThemeSegmentedPicker(label: "时间范围", selection: $rangeMonths,
                                 options: ranges.map { .init(value: $0.months, title: $0.label) })
            .listRowBackground(Color.clear)

            SavingsGrowthChart(points: projection.points,
                               actual: actualSeries,
                               startDate: plan.startDate,
                               totalMonths: plan.totalMonths,
                               currentMonthIndex: currentMonthIndex,
                               firstMaturityIndex: projection.firstMaturityMonthIndex,
                               targetCents: plan.targetCents,
                               calendar: calendar,
                               rangeMonths: $rangeMonths)
                .listRowBackground(Color.clear)
        } header: {
            Text("增长曲线（实际与模拟预测）")
        } footer: {
            Text("实线 = 已发生或真实记录，虚线 = 计划或预测（不只靠颜色区分）。绿线是实际累计投入（仅主计划），请与灰虚线（计划累计本金）对比看执行差距——不要与蓝线（含预计利息）直接比高低。蓝线是预计总资产，今天之后为预测；预测按原计划金额与利率快照推算，不含实际存入偏差。下方橙色小图是利息（纵轴量纲不同）。点按或横滑曲线可读出任一月的数字。若出现「存款保险 50 万」参考线：指同一存款人在同一家投保机构的本息合计偿付上限，你在这家银行的全部存款（含 App 外）都计入，曲线仅为本计划模拟值。预测不构成收益承诺。")
        }
    }

    // MARK: 到期节奏（流动性）

    private var maturitySection: some View {
        let projection = projection
        return Section {
            VStack(alignment: .leading, spacing: DS.s2) {
                if plan.strategy == .demand {
                    Text("活期随存随取，没有到期日。")
                        .font(.subheadline)
                } else if let first = projection.firstMaturityMonthIndex {
                    Text(first < plan.totalMonths
                         ? "第 \(first + 1) 个月起开始有存单到期。"
                         : "规划期内没有存单到期，首笔在第 \(first + 1) 个月（开始后第 \(first / 12 + 1) 年）。")
                        .font(.subheadline)
                }
                Text("规划期结束后 1 年内预计到期本息约 \(MoneyFormatter.string(cents: projection.nextYearAvailableCents))（含活期余额，按各存单到期日计息；到期后按当前方案继续滚存）。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, DS.s1)
            .themeListRow()
        } header: {
            Text("到期节奏")
        } footer: {
            Text("未到期的定期提前支取按活期计息，会损失大部分利息——到期日前用钱请优先取已到期或活期的部分。")
        }
    }

    // MARK: 策略对比

    private var comparisonSection: some View {
        let entries = comparison
        let demandInterest = entries.last?.projection.totalInterestCents ?? 0
        return Section {
            if let conclusion = SavingsStrategyComparison.conclusionText(entries: entries) {
                Text(conclusion)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .themeListRow()
            }
            ForEach(entries, id: \.strategy) { entry in
                comparisonRow(entry: entry,
                              isCurrent: entry.strategy == plan.strategy,
                              demandInterest: demandInterest)
            }
        } header: {
            Text("哪种存法利息多（4 种常见方案同口径对比）")
        } footer: {
            Text("同样每月存 \(MoneyFormatter.digits(cents: plan.monthlyCents)) 元、存同样久，按当前参考利率测算——历史计划的主数字用保存时的利率快照，与本表可能略有差异。右列是「持有到期」口径的期末资产，含未到期存单的应计利息；如果计划结束时就要用钱，实际提前支取按活期计息，拿不到这么多（见各行括注）。这只是这 4 种常见存法的对比，不是所有可能方案中的最优解。")
        }
    }

    private func comparisonRow(entry: StrategyComparisonEntry, isCurrent: Bool, demandInterest: Int64) -> some View {
        let projection = entry.projection
        return HStack(spacing: DS.s3) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: DS.s1) {
                    Text(entry.strategy.displayName)
                        .font(.subheadline.weight(.semibold))
                    if isCurrent {
                        Text("当前方案")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(theme.palette.brand)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(theme.palette.brand.opacity(0.12), in: Capsule())
                    }
                }
                Text(deltaText(entry: entry, demandInterest: demandInterest))
                    .font(.caption)
                    .foregroundStyle(projection.totalInterestCents > demandInterest ? theme.palette.income : .secondary)
                Text(entry.strategy.summary)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if projection.unmaturedPrincipalCents > 0 {
                    let shrink = projection.finalTotalCents - projection.earlyWithdrawalValueCents
                    Text("若计划结束时全部取出：按模拟活期利率估算约 \(MoneyFormatter.digits(cents: projection.earlyWithdrawalValueCents)) 元（未到期 \(MoneyFormatter.digits(cents: projection.unmaturedPrincipalCents)) 元按活期计息，比持有到期少约 \(MoneyFormatter.digits(cents: max(0, shrink))) 元）")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: DS.s2)
            VStack(alignment: .trailing, spacing: 2) {
                Text(MoneyFormatter.string(cents: projection.finalTotalCents))
                    .font(theme.amountFont())
                    .monospacedDigit()
                Text("预计利息 \(MoneyFormatter.digits(cents: projection.totalInterestCents))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .themeListRow()
        .accessibilityElement(children: .combine)
    }

    private func deltaText(entry: StrategyComparisonEntry, demandInterest: Int64) -> String {
        let delta = entry.projection.totalInterestCents - demandInterest
        guard delta > 0 else { return "基准口径" }
        return "比活期多约 \(MoneyFormatter.digits(cents: delta)) 元"
    }

    // MARK: 备用方案（仅根视图）

    private var backupsSection: some View {
        Section {
            if backups.isEmpty {
                VStack(alignment: .leading, spacing: DS.s2) {
                    Text("还没有备用方案。")
                        .font(.subheadline)
                    Text("点右上角菜单「新建备用方案」，比如换一种存法或换一家银行，同一笔钱对比着看。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .themeListRow()
            } else {
                ForEach(backups) { backup in
                    NavigationLink {
                        SavingsPlanDetailView(plan: backup)
                    } label: {
                        backupRow(backup)
                    }
                    .swipeActions(edge: .leading, allowsFullSwipe: false) {
                        Button { promoteTarget = backup } label: {
                            Label("设为主计划", systemImage: "star")
                        }
                        .tint(theme.palette.brand)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) { pendingDeleteBackup = backup } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                    .themeListRow()
                }
            }
        } header: {
            Text("备用方案（\(backups.count)）")
        } footer: {
            Text("备用方案是「换一种存法会怎样」的情景：与主计划共用同一储蓄池测算，不单独记录存入，所以不会把同一笔钱算两遍。左滑可设为主计划（储蓄池与存入记录随之转移）或删除。")
        }
    }

    private func backupRow(_ backup: SavingsPlan) -> some View {
        let projection = SavingsProjector.project(backup.scenarioInput(poolCents: poolCents))
        return HStack(spacing: DS.s3) {
            Image(systemName: "rectangle.stack.badge.plus")
                .font(.body.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: DS.categoryIconSize, height: DS.categoryIconSize)
                .background(Color(.tertiarySystemFill),
                            in: RoundedRectangle(cornerRadius: DS.cornerS, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(backup.name)
                    .font(.body)
                    .lineLimit(1)
                Text("\(backup.strategy.displayName) · \(SavingsMath.horizonText(months: backup.totalMonths))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: DS.s2)
            VStack(alignment: .trailing, spacing: 2) {
                Text(MoneyFormatter.string(cents: projection.finalTotalCents))
                    .font(theme.amountFont())
                    .monospacedDigit()
                Text("期末预计")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: 旧版独立资金并入（仅根视图，用户确认后才动）

    @ViewBuilder
    private var mergeBanners: some View {
        ForEach(backups) { backup in
            let snapshot = SavingsPlanSnapshot(id: backup.uuid, name: backup.name,
                                               createdAt: backup.createdAt, startDate: backup.startDate,
                                               isPrimary: false, initialCents: backup.initialCents,
                                               contributionCount: LedgerStore.SavingsPlans.contributions(of: backup.uuid, context: context).count)
            if SavingsPoolMigration.hasLegacyFunds(snapshot) {
                Section {
                    VStack(alignment: .leading, spacing: DS.s2) {
                        Label("「\(backup.name)」带有旧版独立资金", systemImage: "exclamationmark.triangle")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color(.systemOrange))
                        Text("本金 \(MoneyFormatter.string(cents: backup.initialCents))、存入记录 \(snapshot.contributionCount) 笔。备用方案本应与主计划共用储蓄池——确认这是同一笔钱后，可以并入主计划：记录改挂主计划，本金转为一条可见的存入记录（备注注明来源）。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button("并入主计划") { mergeTarget = backup }
                            .font(.subheadline.weight(.medium))
                            .accessibilityIdentifier("savings.merge.\(backup.uuid.uuidString)")
                    }
                    .padding(.vertical, DS.s1)
                    .themeListRow()
                }
            }
        }
    }

    // MARK: 存入记录（主计划）

    private var recordsSection: some View {
        let records = contributions
        return Section {
            if records.isEmpty {
                Text("还没有存入记录。点上方「记一笔存入」，每月实际存了多少记多少。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .themeListRow()
            } else {
                ForEach(records) { record in
                    Button {
                        editingContribution = record
                    } label: {
                        recordRow(record)
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) { pendingDeleteContribution = record } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                    .themeListRow()
                }
            }
        } header: {
            Text("存入记录（\(records.count) 笔）")
        } footer: {
            Text("点记录可修改；同一个月可以有多笔。备用方案的记录在这里统一管理。")
        }
    }

    private func recordRow(_ record: SavingsContribution) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(recordDateText(record.contributionDate))
                    .font(.subheadline)
                if let note = record.note, !note.isEmpty {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            Text("+\(MoneyFormatter.string(cents: record.amountCents))")
                .font(theme.amountFont())
                .monospacedDigit()
                .foregroundStyle(theme.palette.income)
        }
        .padding(.vertical, 2)
    }

    private func recordDateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日"
        return formatter.string(from: date)
    }

    // MARK: 口径说明

    private var assumptionSection: some View {
        let projection = projection
        return Section {
            VStack(alignment: .leading, spacing: DS.s2) {
                if let bank = plan.bank {
                    assumptionRow("利率", "\(bank.displayName)挂牌参考利率（\(bank.rateSummary)），\(bank.effectiveDateText) 起 · 数据截至 2026-10 · 来源：\(bank.sourceKind.displayName)。实际以银行执行为准")
                    assumptionRow("数据", bank.sourceNote)
                } else {
                    assumptionRow("利率", "\(plan.rateSourceName)参考利率（\(plan.tier.rateSummary)），数据截至 2026-10。编辑计划可改为具体银行（官网调研利率）")
                }
                if isPrimaryPlan {
                    assumptionRow("转存", "到期本息按所选方式继续滚存，转存利率沿用创建/编辑时的快照值")
                } else {
                    assumptionRow("本金", "备用方案的初始本金 = 主计划储蓄池实时值（已实际投入的钱）；每月计划金额按本方案设定模拟，不代表实际投入")
                }
                assumptionRow("计息", "整存整取到期一次还本付息、单利；活期按季结息近似（真实按日计息，以银行条款为准）；曲线中未到期部分按单利应计；提前支取估值按整月与模拟活期利率估算，实际以银行计息规则为准")
                if isPrimaryPlan {
                    assumptionRow("进度", "执行进度只统计计划区间内的存入记录（初始本金是计划的一部分，不用记存入）；它反映投入纪律，不代表银行账户资产或已获利息")
                }
                if projection.finalTotalCents > 5_000_000_00 {
                    assumptionRow("存款保险", "期末模拟资产已超过 50 万元：存款保险对同一存款人在同一家投保机构的被保险存款，本息合计最高偿付 50 万元；超出部分不等于必然损失，大额资金可考虑分散银行")
                }
                if plan.totalMonths > 120 {
                    assumptionRow("长期假设", "规划期超过 10 年，按当前参考利率长期不变测算；近年存款利率多次下调，且金额为名义值（未扣除通货膨胀，实际购买力可能下降），仅供量级参考")
                }
                Text("本功能仅用于个人储蓄规划与收益模拟，不构成收益承诺或任何金融产品推荐。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, DS.s1)
            .themeListRow()
        } header: {
            Text("测算口径")
        }
    }

    private func assumptionRow(_ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: DS.s3) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 30, alignment: .leading)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - 记一笔存入（新增 / 编辑，主计划）

/// 实际存入记录表单：金额（必填 > 0）、日期、备注（可选）。一个月可多笔。
struct ContributionEditSheet: View {
    @Environment(\.appTheme) private var theme
    let plan: SavingsPlan
    let existing: SavingsContribution?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var amountText = ""
    @State private var date = Date()
    @State private var note = ""
    @State private var inputError: String?

    var body: some View {
        Form {
            Section {
                TextField("存入金额（元）", text: $amountText)
                    .keyboardType(.decimalPad)
                    .monospacedDigit()
                DatePicker("存入日期", selection: $date, displayedComponents: .date)
                    .environment(\.locale, Locale(identifier: "zh_CN"))
                TextField("备注（可选，如：工资日定存）", text: $note)
                if plan.monthlyCents > 0 {
                    Text("本月计划存 \(MoneyFormatter.digits(cents: plan.monthlyCents)) 元；实际存多存少都可以，如实记录就好。初始本金是计划的一部分，不用在这里记。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text(existing == nil ? "记一笔存入" : "修改存入记录")
            }
            if let inputError {
                Text(inputError)
                    .font(.footnote)
                    .foregroundStyle(theme.palette.overspend)
            }
        }
        .navigationTitle(existing == nil ? "记一笔存入" : "修改存入")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("取消") { dismiss() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("保存") { save() }
                    .fontWeight(.semibold)
            }
            // decimalPad 没有收起键：键盘会挡住 medium sheet 的工具栏，用户点不到保存。
            // 键盘工具条「完成」既收键盘也是表单完成信号（Arena 复审 R1 发现）。
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                                    to: nil, from: nil, for: nil)
                }
            }
        }
        .onAppear {
            if let record = existing {
                amountText = MoneyFormatter.digits(cents: record.amountCents)
                date = record.contributionDate
                note = record.note ?? ""
            } else {
                date = Date()
            }
        }
    }

    private func save() {
        let input = amountText.trimmingCharacters(in: .whitespaces)
        guard !input.isEmpty else {
            inputError = "请填写存入金额。"
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }
        guard let amount = MoneyParser.parse(input), amount > 0 else {
            inputError = "金额格式不对，请输入大于 0 的金额。"
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }
        // 日期规范到当天 12:00：避免零点时刻在跨时区/夏令时下落错月份（Arena R1 P1-8）。
        let calendar = RecurringCalendar.current
        let dayComponents = calendar.dateComponents([.year, .month, .day], from: date)
        let normalized = calendar.date(from: DateComponents(year: dayComponents.year,
                                                            month: dayComponents.month,
                                                            day: dayComponents.day, hour: 12)) ?? date
        // 未来校验按自然日比（12:00 在凌晨会早于"现在"，按时刻比会把当天误判为未来）
        guard calendar.compare(normalized, to: Date(), toGranularity: .day) != .orderedDescending else {
            inputError = "存入日期不能是未来。"
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }
        inputError = nil
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if let record = existing {
            record.amountCents = amount
            record.contributionDate = normalized
            record.note = trimmedNote
        } else {
            context.insert(SavingsContribution(planUUID: plan.uuid, amountCents: amount,
                                               contributionDate: normalized,
                                               note: trimmedNote))
        }
        try? context.save()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        dismiss()
    }
}
