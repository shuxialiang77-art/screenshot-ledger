import SwiftUI
import Charts
import LedgerCore

/// 增长曲线（模拟预测）升级版（主计划轮，Arena 方案第七节）：
/// 从"两条线的装饰图"升级为可读、可解释的规划工具——
/// - 实际累计投入（绿色实线，真实记录）vs 计划本金（灰色虚线）vs 预计总资产（蓝色；今天之前实线、之后虚线）；
/// - 「今天」竖线分割已发生 / 预测；首笔到期、预计达标里程碑；期末 > 50 万时的存款保险参考线；
/// - 点按 / 横滑读数（Swift Charts 原生 chartXSelection），读出该月本金 / 利息 / 总资产 / 实际累计；
/// - 实线 = 已发生或真实记录、虚线 = 计划或预测——不只靠颜色区分。
/// 所有金额只在渲染时转 Double；里程碑与序列由 LedgerCore 纯函数计算。
struct SavingsGrowthChart: View {
    @Environment(\.appTheme) private var theme
    let points: [SavingsProjectionPoint]
    /// 实际累计（主计划才有；备用方案 / 未开始 → 空）。
    let actual: [SavingsActualPoint]
    let startDate: Date
    let totalMonths: Int
    /// 今天相对开始月的索引（可能 < 0 未开始，≥ totalMonths 已结束）。
    let currentMonthIndex: Int
    let firstMaturityIndex: Int?
    let targetCents: Int64?
    let calendar: Calendar
    @Binding var rangeMonths: Int

    @State private var selectedDate: Date?

    // MARK: 派生数据

    private var visiblePoints: [SavingsProjectionPoint] {
        rangeMonths > 0 ? Array(points.prefix(rangeMonths)) : points
    }

    private var visibleCount: Int { visiblePoints.count }

    private var visibleActual: [SavingsActualPoint] {
        actual.filter { $0.monthIndex < visibleCount }
    }

    /// 已发生段 [0, current]；预测段 [current, end]。共享边界点使两段连续。
    private var pastTotal: [SavingsProjectionPoint] {
        guard currentMonthIndex >= 0 else { return [] }
        return Array(visiblePoints.prefix(min(currentMonthIndex + 1, visibleCount)))
    }

    private var futureTotal: [SavingsProjectionPoint] {
        guard currentMonthIndex < visibleCount - 1 else { return [] }
        let from = max(0, currentMonthIndex)
        return Array(visiblePoints[from...])
    }

    private var targetReachIndex: Int? {
        guard let target = targetCents else { return nil }
        return SavingsMilestones.targetReachMonthIndex(points: points, targetCents: target)
    }

    private var showsInsuranceLine: Bool {
        (visiblePoints.last?.totalCents ?? 0) > SavingsMilestones.depositInsuranceLimitCents
    }

    private var selectedIndex: Int? {
        guard let selectedDate, visibleCount > 0 else { return nil }
        let index = SavingsMilestones.monthIndex(of: selectedDate, anchor: startDate, calendar: calendar)
        return min(max(0, index), visibleCount - 1)
    }

    private var actualAtSelection: Int64? {
        guard let index = selectedIndex else { return nil }
        return visibleActual.first { $0.monthIndex == index }?.cumulativeCents
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.s2) {
            readout
            mainChart
            interestChart
            legend
        }
    }

    // MARK: 读数卡

    @ViewBuilder
    private var readout: some View {
        if let index = selectedIndex, index < visibleCount {
            let point = visiblePoints[index]
            VStack(alignment: .leading, spacing: DS.s1) {
                Text("第 \(index + 1) 个月 · \(monthTitle(index))\(index <= currentMonthIndex ? "" : " · 预测")")
                    .font(.caption.weight(.medium))
                HStack(spacing: DS.s4) {
                    readoutCell("计划本金", point.principalCents)
                    readoutCell("预计利息", point.totalCents - point.principalCents)
                    readoutCell("预计总资产", point.totalCents)
                }
                if let actualCents = actualAtSelection {
                    HStack(spacing: DS.s4) {
                        readoutCell("实际累计", actualCents, color: theme.palette.income)
                        readoutCell(actualCents >= point.principalCents ? "比计划多" : "比计划少",
                                    abs(actualCents - point.principalCents))
                    }
                }
            }
            .padding(DS.s3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .themeCard(radius: DS.cornerS)
            .accessibilityElement(children: .combine)
        } else {
            Text("点按或横滑曲线，查看任一月的本金、利息、总资产与实际累计。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func readoutCell(_ title: String, _ cents: Int64, color: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(MoneyFormatter.string(cents: cents))
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }

    // MARK: 主图

    private var mainChart: some View {
        Chart {
            // 计划累计本金：灰色虚线（计划值，不是真实资产）
            ForEach(visiblePoints, id: \.monthIndex) { point in
                LineMark(x: .value("月份", monthDate(point.monthIndex)),
                         y: .value("金额", yuan(point.principalCents)),
                         series: .value("系列", "计划本金"))
                    .foregroundStyle(Color(.systemGray))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .interpolationMethod(.monotone)
            }
            // 预计总资产：今天之前实线（计划口径的"已发生"段）、之后虚线（预测）
            ForEach(pastTotal, id: \.monthIndex) { point in
                LineMark(x: .value("月份", monthDate(point.monthIndex)),
                         y: .value("金额", yuan(point.totalCents)),
                         series: .value("系列", "预计总资产·已发生"))
                    .foregroundStyle(theme.palette.brand)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    .interpolationMethod(.monotone)
            }
            ForEach(futureTotal, id: \.monthIndex) { point in
                LineMark(x: .value("月份", monthDate(point.monthIndex)),
                         y: .value("金额", yuan(point.totalCents)),
                         series: .value("系列", "预计总资产·预测"))
                    .foregroundStyle(theme.palette.brand)
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 3]))
                    .interpolationMethod(.monotone)
            }
            // 实际累计投入：绿色实线 + 终点圆点（真实记录）
            ForEach(visibleActual, id: \.monthIndex) { point in
                LineMark(x: .value("月份", monthDate(point.monthIndex)),
                         y: .value("金额", yuan(point.cumulativeCents)),
                         series: .value("系列", "实际累计"))
                    .foregroundStyle(theme.palette.income)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))
                    .interpolationMethod(.monotone)
            }
            if let last = visibleActual.last {
                PointMark(x: .value("月份", monthDate(last.monthIndex)),
                          y: .value("金额", yuan(last.cumulativeCents)))
                    .foregroundStyle(theme.palette.income)
                    .symbolSize(36)
            }
            // 规划期只有 1 个月时 LineMark 画不出：补点
            if visibleCount == 1, let only = visiblePoints.first {
                PointMark(x: .value("月份", monthDate(only.monthIndex)), y: .value("金额", yuan(only.totalCents)))
                    .foregroundStyle(theme.palette.brand)
                PointMark(x: .value("月份", monthDate(only.monthIndex)), y: .value("金额", yuan(only.principalCents)))
                    .foregroundStyle(Color(.systemGray))
            }
            // 今天：分割已发生 / 预测
            if currentMonthIndex >= 0, currentMonthIndex < visibleCount {
                RuleMark(x: .value("今天", monthDate(currentMonthIndex)))
                    .foregroundStyle(Color.secondary.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 2]))
                    .annotation(position: .top, alignment: .leading, spacing: 2) {
                        Text("今天").font(.caption2).foregroundStyle(.secondary)
                    }
            }
            // 里程碑：首笔到期（菱形）/ 预计达标（三角）
            if let first = firstMaturityIndex, first >= 0, first < visibleCount {
                let point = visiblePoints[first]
                PointMark(x: .value("月份", monthDate(point.monthIndex)), y: .value("金额", yuan(point.totalCents)))
                    .symbol(.diamond)
                    .symbolSize(60)
                    .foregroundStyle(theme.palette.expense)
                    .annotation(position: .bottom, spacing: 2) {
                        Text("首笔到期").font(.caption2).foregroundStyle(theme.palette.expense)
                    }
            }
            if let reach = targetReachIndex, reach < visibleCount, reach != firstMaturityIndex {
                let point = visiblePoints[reach]
                PointMark(x: .value("月份", monthDate(point.monthIndex)), y: .value("金额", yuan(point.totalCents)))
                    .symbol(.triangle)
                    .symbolSize(60)
                    .foregroundStyle(theme.palette.brand)
                    .annotation(position: .top, spacing: 2) {
                        Text("预计达标").font(.caption2).foregroundStyle(theme.palette.brand)
                    }
            }
            // 存款保险参考线：仅当期末模拟资产超过 50 万才画（同一存款人在同一家投保机构本息合计上限）
            if showsInsuranceLine {
                RuleMark(y: .value("存款保险", yuan(SavingsMilestones.depositInsuranceLimitCents)))
                    .foregroundStyle(theme.palette.expense.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .annotation(position: .top, alignment: .trailing, spacing: 2) {
                        Text("存款保险 50 万（同一银行）").font(.caption2).foregroundStyle(theme.palette.expense)
                    }
            }
            // 选中月竖线
            if let index = selectedIndex {
                RuleMark(x: .value("选中", monthDate(index)))
                    .foregroundStyle(Color.primary.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 1))
            }
        }
        .chartXSelection(value: $selectedDate)
        .chartXAxis {
            if visibleCount <= 24 {
                AxisMarks(values: .stride(by: .month, count: visibleCount <= 12 ? 2 : 4)) { _ in
                    AxisValueLabel(format: .dateTime.month(.defaultDigits))
                    AxisGridLine()
                }
            } else {
                AxisMarks(values: .stride(by: .year)) { _ in
                    AxisValueLabel(format: .dateTime.year())
                    AxisGridLine()
                }
            }
        }
        .chartYAxis {
            AxisMarks { value in
                AxisValueLabel {
                    if let double = value.as(Double.self) {
                        Text(wanText(yuan: double))
                    }
                }
                AxisGridLine()
            }
        }
        .chartLegend(.hidden)
        .frame(height: 240)
        .accessibilityLabel(chartAccessibilityLabel)
    }

    // MARK: 利息小图（独立量纲：低利率下利息与本金不在一个数量级）

    private var interestChart: some View {
        Chart {
            ForEach(visiblePoints, id: \.monthIndex) { point in
                AreaMark(x: .value("月份", monthDate(point.monthIndex)),
                         y: .value("金额", yuan(point.totalCents - point.principalCents)))
                    .foregroundStyle(theme.palette.expense.opacity(0.25))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("月份", monthDate(point.monthIndex)),
                         y: .value("金额", yuan(point.totalCents - point.principalCents)))
                    .foregroundStyle(theme.palette.expense)
                    .interpolationMethod(.monotone)
            }
            if let index = selectedIndex {
                RuleMark(x: .value("选中", monthDate(index)))
                    .foregroundStyle(Color.primary.opacity(0.35))
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { value in
                AxisValueLabel {
                    if let double = value.as(Double.self) { Text(wanText(yuan: double)) }
                }
            }
        }
        .chartLegend(.hidden)
        .frame(height: 80)
        .accessibilityLabel("预计利息累计小图，期末预计利息 \(MoneyFormatter.string(cents: (visiblePoints.last?.totalCents ?? 0) - (visiblePoints.last?.principalCents ?? 0)))")
    }

    // MARK: 图例

    private var legend: some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            HStack(spacing: DS.s4) {
                legendSwatch(theme.palette.income, dashed: false, "实际累计（真实记录）")
                legendSwatch(theme.palette.brand, dashed: true, "预计总资产（今天后虚线）")
            }
            HStack(spacing: DS.s4) {
                legendSwatch(Color(.systemGray), dashed: true, "计划本金")
                legendSwatch(theme.palette.expense, dashed: false, "预计利息（下图）")
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }

    private func legendSwatch(_ color: Color, dashed: Bool, _ label: String) -> some View {
        HStack(spacing: DS.s1) {
            Path { path in
                path.move(to: CGPoint(x: 0, y: 2))
                path.addLine(to: CGPoint(x: 16, y: 2))
            }
            .stroke(color, style: StrokeStyle(lineWidth: 2.5, dash: dashed ? [4, 2] : []))
            .frame(width: 16, height: 4)
            Text(label)
        }
    }

    // MARK: 工具

    private func yuan(_ cents: Int64) -> Double { Double(cents) / 100 }

    private func monthDate(_ monthIndex: Int) -> Date {
        calendar.date(byAdding: .month, value: monthIndex, to: startDate) ?? startDate
    }

    private func monthTitle(_ monthIndex: Int) -> String {
        let components = calendar.dateComponents([.year, .month], from: monthDate(monthIndex))
        return "\(components.year ?? 0) 年 \(components.month ?? 0) 月"
    }

    private func wanText(yuan: Double) -> String {
        let wan = yuan / 10_000
        if wan >= 100 { return String(format: "%.0f万", wan) }
        if wan >= 1 { return String(format: "%.1f万", wan) }
        return String(format: "%.0f", yuan)
    }

    private var chartAccessibilityLabel: String {
        var parts = ["增长曲线"]
        if let last = visiblePoints.last {
            parts.append("显示范围期末预计总资产 \(MoneyFormatter.string(cents: last.totalCents))，计划本金 \(MoneyFormatter.string(cents: last.principalCents))")
        }
        if let actualLast = visibleActual.last {
            parts.append("实际累计投入 \(MoneyFormatter.string(cents: actualLast.cumulativeCents))")
        }
        if let first = firstMaturityIndex, first < visibleCount {
            parts.append("第 \(first + 1) 个月首笔存单到期")
        }
        if let reach = targetReachIndex, reach < visibleCount {
            parts.append("第 \(reach + 1) 个月预计达成目标")
        }
        parts.append("虚线为计划或预测，实线为已发生或真实记录")
        return parts.joined(separator: "，")
    }
}
