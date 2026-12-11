import SwiftUI
import SwiftData
import Charts
import LedgerCore

/// 统计内容（UI 方案 §4.3）：月 ｜ 年 ｜ 自定义 三档时间维度，
/// 环形图回答「花去哪」，柱状图回答「趋势如何」。
/// Stage 19 起作为「收支」页的图表段嵌入（不再自带 NavigationStack 与导航标题）。
/// 2026-12-01 交互改版：图表即入口——点环形扇区 / 图例 chip 进分类下钻，
/// 点日柱进当日明细、点年柱进当月明细；原「分类支出」列表卡随之移除（同信息经环形图可达）。
/// 自定义区间改用 @AppStorage（epoch 秒）持久化：退出 App 再进仍保留上次设置。
struct StatisticsPane: View {
    @Environment(\.appTheme) private var theme

    @Query(sort: \Transaction.transactionDate, order: .reverse) private var transactions: [Transaction]

    @AppStorage("statsMonthOffset") private var monthOffset = 0
    @AppStorage("statsTimeScope") private var timeScope: TimeScope = .month
    @AppStorage("netExpenseMode") private var netExpenseMode = true

    // 自定义区间持久化（epoch 秒，跨 App 重启保留）。
    @AppStorage("statsCustomStartAt") private var customStartAt: Double = StatisticsPane.defaultCustomStartAt()
    @AppStorage("statsCustomEndAt") private var customEndAt: Double = Date().timeIntervalSince1970

    // 图表点击下钻路由（navigationDestination(item:) 槽位）。
    private struct CategoryRoute: Identifiable, Hashable { let name: String; var id: String { name } }
    private struct DayRoute: Identifiable, Hashable { let day: Date; var id: Date { day } }
    private struct MonthRoute: Identifiable, Hashable {
        let year: Int
        let month: Int
        var id: String { "\(year)-\(month)" }
    }
    @State private var categoryRoute: CategoryRoute?
    @State private var dayRoute: DayRoute?
    @State private var monthRoute: MonthRoute?

    enum TimeScope: String, CaseIterable {
        case month = "月"
        case year = "年"
        case custom = "自定义"
    }

    private var calendar: Calendar { Calendar.current }
    private var entries: [LedgerEntry] { transactions.map(\.ledgerEntry) }

    // MARK: 自定义区间（持久化）

    private var customStart: Date { Date(timeIntervalSince1970: customStartAt) }

    /// 结束日夹紧 ≥ 开始日（DatePicker 允许手选反向）。
    private var customEnd: Date { max(Date(timeIntervalSince1970: customEndAt), customStart) }

    private var customStartBinding: Binding<Date> {
        Binding(get: { Date(timeIntervalSince1970: customStartAt) },
                set: { customStartAt = $0.timeIntervalSince1970 })
    }

    private var customEndBinding: Binding<Date> {
        Binding(get: { customEnd },
                set: { customEndAt = max($0.timeIntervalSince1970, customStartAt) })
    }

    /// 默认自定义区间：近 30 天（仅首次落库，之后以用户设置为准）。
    private static func defaultCustomStartAt() -> Double {
        (Calendar.current.date(byAdding: .day, value: -29,
                               to: Calendar.current.startOfDay(for: Date())) ?? Date())
            .timeIntervalSince1970
    }

    // MARK: 目标区间

    private var targetDate: Date {
        calendar.date(byAdding: .month, value: -monthOffset, to: Date()) ?? Date()
    }

    private var monthComponents: (year: Int, month: Int) {
        let comps = calendar.dateComponents([.year, .month], from: targetDate)
        return (comps.year ?? 2026, comps.month ?? 1)
    }

    /// 各时间档统一的 [start, end)。
    private var range: (start: Date, end: Date) {
        switch timeScope {
        case .month:
            guard let r = LedgerAggregator.monthRange(year: monthComponents.year,
                                                      month: monthComponents.month, calendar: calendar)
            else { break }
            return r
        case .year:
            let start = calendar.date(from: DateComponents(year: yearScope, month: 1, day: 1)) ?? Date()
            let end = calendar.date(from: DateComponents(year: yearScope + 1, month: 1, day: 1)) ?? Date()
            return (start, end)
        case .custom:
            // 「到」为自然日：纳入结束日全天（end = 次日零点），与明细筛选 TxnFilter 同口径。
            return LedgerAggregator.dayRange(from: customStart, to: customEnd, calendar: calendar)
        }
        return (Date(), Date())
    }

    private var yearScope: Int {
        calendar.component(.year, from: targetDate)
    }

    private var rangeTitle: String {
        switch timeScope {
        case .month: return "\(String(monthComponents.year))年\(monthComponents.month)月"
        case .year: return "\(String(yearScope))年"
        case .custom:
            let formatter = DateFormatter()
            formatter.dateFormat = "M月d日"
            // range.end 是半开端点（次日零点），展示时回到用户选中的结束日。
            let displayEnd = calendar.date(byAdding: .day, value: -1, to: range.end) ?? range.end
            return "\(formatter.string(from: range.start)) - \(formatter.string(from: displayEnd))"
        }
    }

    /// 区间汇总（统一入口）。
    private var rangeTotals: (totalExpenseCents: Int64, totalIncomeCents: Int64,
                              balanceCents: Int64, linkedRefundCents: Int64,
                              netExpenseCents: Int64, daily: [DailyPoint],
                              topExpenseCategories: [CategoryTotal]) {
        LedgerAggregator.rangeSummary(of: entries, from: range.start, to: range.end, calendar: calendar)
    }

    /// 展示口径：净支出开关。
    private var headlineExpense: Int64 {
        let totals = rangeTotals
        return netExpenseMode ? totals.netExpenseCents : totals.totalExpenseCents
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.s4) {
                summaryCard
                scopePicker
                switch timeScope {
                case .month:
                    monthCharts
                case .year:
                    yearCharts
                case .custom:
                    customRangePicker
                    monthCharts
                }
            }
            .padding(.horizontal, DS.s4)
            .padding(.top, DS.s2)
            .padding(.bottom, DS.s6)
        }
        .sensoryFeedback(.selection, trigger: monthOffset)
        .sensoryFeedback(.selection, trigger: timeScope)
        // 图表点击下钻（图表即入口）。
        .navigationDestination(item: $categoryRoute) { route in
            CategoryDrillDownView(categoryName: route.name,
                                  start: range.start, end: range.end,
                                  title: rangeTitle)
        }
        .navigationDestination(item: $dayRoute) { route in
            RangeDrillDownView(start: route.day,
                               end: calendar.date(byAdding: .day, value: 1, to: route.day) ?? route.day,
                               title: TxnDisplay.dayTitle(for: route.day))
        }
        .navigationDestination(item: $monthRoute) { route in
            let pushed = LedgerAggregator.monthRange(year: route.year, month: route.month, calendar: calendar)
            RangeDrillDownView(start: pushed?.start ?? Date(),
                               end: pushed?.end ?? Date(),
                               title: "\(route.year)年\(route.month)月")
        }
        .onAppear {
            #if DEBUG
            // 截图审查钩子：-customRange 直接预置自定义区间（覆盖存储值，保证可复现）。
            if let demo = DemoRoute.demoCustomRange {
                customStartAt = demo.start.timeIntervalSince1970
                customEndAt = demo.end.timeIntervalSince1970
            }
            #endif
        }
    }

    // MARK: 汇总卡（含月份导航）

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: DS.s3) {
            HStack {
                if timeScope == .month {
                    monthNavigator
                } else {
                    Text(rangeTitle).font(.headline)
                }
                Spacer()
                if timeScope != .custom {
                    // B1 修复（2026-12-10 交互审查）：环比分子必须与旁边大数字同口径
                    //（此前分子恒毛支出、分母随净/毛开关——默认净模式下同屏两数字可反向）。
                    // B2 修复：年档对比期是去年，文案不得写「比上月」。
                    ComparisonChip(current: headlineExpense,
                                   previous: previousPeriodExpense,
                                   period: timeScope == .year ? "去年" : "上月")
                }
            }
            Text("支出")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(MoneyFormatter.string(cents: headlineExpense))
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.4)
            HStack(spacing: DS.s6) {
                metricColumn("收入", MoneyFormatter.signed(cents: rangeTotals.totalIncomeCents),
                             color: rangeTotals.totalIncomeCents > 0 ? theme.palette.income : .primary)
                metricColumn("结余", MoneyFormatter.signed(cents: rangeTotals.balanceCents),
                             color: rangeTotals.balanceCents < 0 ? theme.palette.overspend : .primary)
                if rangeTotals.linkedRefundCents > 0 {
                    metricColumn("退款抵扣", MoneyFormatter.string(cents: rangeTotals.linkedRefundCents),
                                 color: theme.palette.income)
                }
                Spacer()
            }
            if netExpenseMode && rangeTotals.linkedRefundCents > 0 {
                Text("口径：净支出（已扣除关联退款）")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.s5)
        .themeCard()
    }

    private var previousPeriodExpense: Int64 {
        switch timeScope {
        case .month:
            let monthStart = calendar.date(from: DateComponents(year: monthComponents.year,
                                                                month: monthComponents.month, day: 1)) ?? Date()
            let previous = calendar.date(byAdding: .month, value: -1, to: monthStart) ?? Date()
            let comps = calendar.dateComponents([.year, .month], from: previous)
            let summary = LedgerAggregator.monthSummary(of: entries,
                                                        year: comps.year ?? 2026, month: comps.month ?? 1,
                                                        calendar: calendar)
            return netExpenseMode ? summary.netExpenseCents : summary.totalExpenseCents
        case .year:
            let start = calendar.date(from: DateComponents(year: yearScope - 1, month: 1, day: 1))!
            let end = calendar.date(from: DateComponents(year: yearScope, month: 1, day: 1))!
            // B1 修复：对比期口径必须与分子一致（跟随净/毛开关），不得一边净一边毛。
            let totals = LedgerAggregator.rangeSummary(of: entries, from: start, to: end, calendar: calendar)
            return netExpenseMode ? totals.netExpenseCents : totals.totalExpenseCents
        case .custom:
            return 0
        }
    }

    private func metricColumn(_ caption: String, _ value: String, color: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(caption).font(.caption).foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .accessibilityElement(children: .combine)
    }

    private var monthNavigator: some View {
        HStack(spacing: DS.s3) {
            Button {
                monthOffset += 1
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(.borderless)
            Text("\(String(monthComponents.year))年\(monthComponents.month)月")
                .font(.headline)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .accessibilityIdentifier("stats.month.header")
            Button {
                if monthOffset > 0 { monthOffset -= 1 }
            } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(.borderless)
            .disabled(monthOffset == 0)
        }
    }

    private var scopePicker: some View {
        ThemeSegmentedPicker(label: "时间维度", selection: $timeScope,
                             options: TimeScope.allCases.map {
                                 .init(value: $0, title: $0.rawValue)
                             })
    }

    private var customRangePicker: some View {
        HStack {
            DatePicker("从", selection: customStartBinding, displayedComponents: .date)
            DatePicker("到", selection: customEndBinding, in: customStart..., displayedComponents: .date)
        }
        .font(.subheadline)
        .padding(DS.s3)
        .themeCard(radius: DS.cornerS)
    }

    // MARK: 月 / 自定义图表（环形 + 每日柱状）

    @ViewBuilder
    private var monthCharts: some View {
        let totals = rangeTotals
        if totals.totalExpenseCents == 0 {
            emptyChartHint
        } else {
            donutCard(totals)
            dailyBarCard(totals.daily)
        }
    }

    @ViewBuilder
    private var yearCharts: some View {
        let series = LedgerAggregator.monthlySeries(of: entries, year: yearScope, calendar: calendar)
        if series.reduce(Int64(0)) { $0 + $1.expenseCents } == 0 {
            emptyChartHint
        } else {
            yearBarCard(series)
            // 年度分类构成与月/自定义同卡片：点扇区/图例进分类下钻。
            donutCard(rangeTotals)
        }
    }

    private var emptyChartHint: some View {
        VStack(spacing: DS.s2) {
            Image(systemName: "chart.pie")
                .font(.title2)
                .foregroundStyle(.tertiary)
            Text("这个区间还没有支出记录")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(DS.s6)
        .themeCard()
    }

    // MARK: 环形图（点扇区 / 图例进分类下钻）

    private func donutCard(_ totals: (totalExpenseCents: Int64, totalIncomeCents: Int64,
                                       balanceCents: Int64, linkedRefundCents: Int64,
                                       netExpenseCents: Int64, daily: [DailyPoint],
                                       topExpenseCategories: [CategoryTotal])) -> some View {
        let displayTotal = netExpenseMode ? totals.netExpenseCents : totals.totalExpenseCents
        let categories = totals.topExpenseCategories
        return VStack(spacing: DS.s3) {
            ZStack {
                Chart(categories, id: \.name) { item in
                    SectorMark(
                        angle: .value("支出", Double(item.amountCents) / 100),
                        innerRadius: .ratio(0.62),
                        angularInset: 1.2
                    )
                    .foregroundStyle(CategoryStyle.color(named: item.name, kind: .expense))
                    .cornerRadius(3)
                }
                .frame(height: 190)
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        Rectangle().fill(.clear)
                            .contentShape(Rectangle())
                            .gesture(SpatialTapGesture().onEnded { tap in
                                guard let plotFrame = proxy.plotFrame.map({ geo[$0] }) else { return }
                                let local = CGPoint(x: tap.location.x - plotFrame.minX,
                                                    y: tap.location.y - plotFrame.minY)
                                if let name = donutCategory(at: local, plotSize: plotFrame.size,
                                                            categories: categories) {
                                    categoryRoute = CategoryRoute(name: name)
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                }
                            })
                    }
                }
                VStack(spacing: DS.s1) {
                    Text("总支出")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(MoneyFormatter.string(cents: displayTotal))
                        .font(.title2.weight(.bold).monospacedDigit())
                        .contentTransition(.numericText())
                }
                // 中心读数不拦截点击：落进环形图的手势层。
                .allowsHitTesting(false)
            }
            // 分类图例（环形色 + 名称 + 百分比），点按进对应分类下钻。
            FlowLegend(categories: Array(categories.prefix(6)),
                       start: range.start, end: range.end, title: rangeTitle)
        }
        .padding(DS.s5)
        .themeCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stats.donut.card")
    }

    /// 环形图点击命中：落点 → 扇区分类名。
    /// SectorMark 约定：0° 在 12 点方向、顺时针铺开，扇区按 categories 数组顺序排列
    /// （排序降序，与用户截图核对一致）；内环 0.62 与上方 innerRadius 同值。
    private func donutCategory(at point: CGPoint, plotSize: CGSize,
                               categories: [CategoryTotal]) -> String? {
        let center = CGPoint(x: plotSize.width / 2, y: plotSize.height / 2)
        let dx = Double(point.x - center.x)
        let dy = Double(point.y - center.y)
        let distance = (dx * dx + dy * dy).squareRoot()
        let outer = Double(min(plotSize.width, plotSize.height)) / 2
        // 略放宽外缘（圆角切口吃掉一点边），点在环带附近也算命中。
        guard outer > 0, distance >= outer * 0.62, distance <= outer * 1.05 else { return nil }
        var degrees = atan2(dx, -dy) * 180 / .pi // -dy：屏幕坐标 y 轴向下
        if degrees < 0 { degrees += 360 }
        let total = categories.reduce(0.0) { $0 + Double($1.amountCents) / 100 }
        guard total > 0 else { return nil }
        var cumulative = 0.0
        for item in categories {
            cumulative += Double(item.amountCents) / 100
            if degrees / 360 * total <= cumulative || item.name == categories.last?.name {
                return item.name
            }
        }
        return nil
    }

    // MARK: 每日柱状（圆角柱 + 日均线 + 点按读数）

    private func dailyBarCard(_ daily: [DailyPoint]) -> some View {
        let average = daily.isEmpty ? 0.0 : Double(daily.reduce(Int64(0)) { $0 + $1.expenseCents }) / Double(daily.count) / 100
        return VStack(alignment: .leading, spacing: DS.s2) {
            HStack {
                Text("每日支出")
                    .font(.subheadline.weight(.medium))
                Spacer()
                if average > 0 {
                    Text("日均 ¥\(String(format: "%.0f", average))")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            Chart {
                ForEach(daily, id: \.date) { item in
                    BarMark(
                        x: .value("日", item.date, unit: .day),
                        y: .value("支出", Double(item.expenseCents) / 100)
                    )
                    .foregroundStyle(theme.palette.brand.opacity(0.75))
                    .cornerRadius(2)
                }
                if average > 0 {
                    RuleMark(y: .value("日均", average))
                        .foregroundStyle(theme.palette.expense)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .annotation(position: .top, alignment: .trailing) {
                            Text("日均")
                                .font(.caption2)
                                .foregroundStyle(theme.palette.expense)
                        }
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                    AxisValueLabel(format: .dateTime.day())
                    AxisGridLine()
                }
            }
            .frame(height: 160)
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle().fill(.clear)
                        .contentShape(Rectangle())
                        .gesture(SpatialTapGesture().onEnded { tap in
                            guard let plotFrame = proxy.plotFrame.map({ geo[$0] }),
                                  plotFrame.contains(tap.location), !daily.isEmpty else { return }
                            let x = tap.location.x - plotFrame.minX
                            // 优先按日期轴反查归到最近柱；带宽日期轴（unit day）反查不可用时，
                            // 柱等宽平铺（无端点留白，实机截图核对）按等分映射兜底。
                            let point: LedgerCore.DailyPoint
                            if let tapped: Date = proxy.value(atX: x, as: Date.self),
                               let nearest = daily.min(by: {
                                   abs($0.date.timeIntervalSince(tapped))
                                       < abs($1.date.timeIntervalSince(tapped))
                               }) {
                                point = nearest
                            } else {
                                let index = min(daily.count - 1,
                                                max(0, Int((x / plotFrame.width) * Double(daily.count))))
                                point = daily[index]
                            }
                            dayRoute = DayRoute(day: point.date)
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        })
                }
            }
        }
        .padding(DS.s4)
        .themeCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stats.daily.card")
    }

    // MARK: 年览（12 月柱，点柱进当月明细）

    private func yearBarCard(_ series: [MonthlyAmount]) -> some View {
        VStack(alignment: .leading, spacing: DS.s2) {
            Text("每月支出")
                .font(.subheadline.weight(.medium))
            Chart {
                ForEach(series, id: \.month) { item in
                    BarMark(
                        x: .value("月", item.month),
                        y: .value("支出", Double(item.expenseCents) / 100)
                    )
                    .foregroundStyle(theme.palette.brand.opacity(0.75))
                    .cornerRadius(2)
                }
            }
            .chartXAxis {
                AxisMarks(values: [1, 3, 5, 7, 9, 11]) { value in
                    AxisValueLabel {
                        if let month = value.as(Int.self) {
                            Text("\(month)月")
                        }
                    }
                }
            }
            .frame(height: 160)
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle().fill(.clear)
                        .contentShape(Rectangle())
                        .gesture(SpatialTapGesture().onEnded { tap in
                            guard let plotFrame = proxy.plotFrame.map({ geo[$0] }),
                                  plotFrame.contains(tap.location) else { return }
                            let x = tap.location.x - plotFrame.minX
                            // 数值轴反查 → 四舍五入到月；不可用时 12 根柱等分映射，均夹紧 1...12。
                            let month: Int
                            if let value = proxy.value(atX: x, as: Double.self) {
                                month = Int(min(max(value.rounded(), 1), 12))
                            } else {
                                let index = min(11, max(0, Int((x / plotFrame.width) * 12)))
                                month = index + 1
                            }
                            monthRoute = MonthRoute(year: yearScope, month: month)
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        })
                }
            }
        }
        .padding(DS.s4)
        .themeCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stats.year.card")
    }

    // MARK: 分类排行卡已移除（2026-12-01）：分类构成经环形图扇区 / 图例点击可达。

}

/// 环形图图例（wrap 布局的小 chips）：点按进对应分类的下钻页。
private struct FlowLegend: View {
    let categories: [CategoryTotal]
    let start: Date
    let end: Date
    var title: String = ""

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: DS.s1)], alignment: .leading, spacing: DS.s1) {
            ForEach(categories, id: \.name) { category in
                let color = CategoryStyle.color(named: category.name, kind: .expense)
                NavigationLink {
                    CategoryDrillDownView(categoryName: category.name,
                                          start: start, end: end, title: title)
                } label: {
                    HStack(spacing: 4) {
                        Circle().fill(color).frame(width: 7, height: 7)
                        Text(category.name)
                            .font(.caption2)
                            .lineLimit(1)
                        Text("\(Int((category.share * 100).rounded()))%")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, DS.s2)
                    .padding(.vertical, 3)
                    .background(Color(.tertiarySystemFill), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(category.name)，占百分之\(Int((category.share * 100).rounded()))")
            }
        }
    }
}

// MARK: - 区间支出下钻页（图表柱点击落点）

/// 任意 [start, end) 区间的全部支出账目，按日分组：日柱点某日 / 年柱点某月进这里，
/// 一眼回答「这根柱子是哪几笔」。行合计与柱高同口径（支出、计入统计，含关联退款行——柱高是毛支出）。
struct RangeDrillDownView: View {
    let start: Date
    let end: Date
    var title: String = ""

    @Query(sort: \Transaction.transactionDate, order: .reverse) private var transactions: [Transaction]

    private var calendar: Calendar { Calendar.current }

    private var inRangeTransactions: [Transaction] {
        transactions.filter {
            $0.type == .expense && !$0.isExcludedFromStats
                && $0.transactionDate >= start && $0.transactionDate < end
        }
    }

    private var totalCents: Int64 {
        inRangeTransactions.reduce(Int64(0)) { $0 + $1.amountCents }
    }

    /// 按日分桶（新 → 旧，@Query 已降序）。
    private var daySections: [(day: Date, txns: [Transaction])] {
        var buckets: [(day: Date, txns: [Transaction])] = []
        for txn in inRangeTransactions {
            let day = calendar.startOfDay(for: txn.transactionDate)
            if let last = buckets.last, last.day == day {
                buckets[buckets.count - 1].txns.append(txn)
            } else {
                buckets.append((day: day, txns: [txn]))
            }
        }
        return buckets
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.s4) {
                VStack(alignment: .leading, spacing: DS.s1) {
                    Text("合计 · \(inRangeTransactions.count) 笔")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(MoneyFormatter.string(cents: totalCents))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
                if daySections.isEmpty {
                    Text("这段时间没有支出记录")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, DS.s6)
                }
                ForEach(daySections, id: \.day) { section in
                    VStack(alignment: .leading, spacing: DS.s2) {
                        HStack {
                            Text(TxnDisplay.dayTitle(for: section.day))
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(MoneyFormatter.string(cents: section.txns.reduce(Int64(0)) { $0 + $1.amountCents }))
                                .font(.subheadline.weight(.medium))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        VStack(spacing: 0) {
                            ForEach(section.txns) { txn in
                                NavigationLink {
                                    TransactionDetailView(transaction: txn)
                                } label: {
                                    TransactionRowView(transaction: txn)
                                        .padding(.vertical, DS.s2)
                                }
                                .buttonStyle(.plain)
                                if txn.uuid != section.txns.last?.uuid {
                                    Divider().opacity(0.5)
                                }
                            }
                        }
                    }
                    .padding(DS.s5)
                    .themeCard()
                }
            }
            .padding(.horizontal, DS.s4)
            .padding(.bottom, DS.s6)
        }
        .background { ThemePageBackground() }
        .navigationTitle(title.isEmpty ? "支出明细" : title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 分类下钻页（优化点 #9）

struct CategoryDrillDownView: View {
    @Environment(\.appTheme) private var theme
    let categoryName: String
    let start: Date
    let end: Date
    var title: String = ""

    @Query(sort: \Transaction.transactionDate, order: .reverse) private var transactions: [Transaction]
    /// 商户归一映射（Stage 42）：统计/排行/下钻走归一视图，账目原始商户名不动。
    @Query private var merchantRules: [MerchantGroupRule]

    /// 合并编辑器呈现目标（sheet(item:)，同 MerchantMergeManageView 惯例）。
    @State private var mergeEditorTarget: MerchantMergeManageView.EditorTarget?

    private var calendar: Calendar { Calendar.current }
    private var entries: [LedgerEntry] { transactions.map(\.ledgerEntry) }

    private var snapshot: MerchantNormalization.Snapshot {
        MerchantNormalization.build(transactions: transactions, rules: merchantRules)
    }

    private var detail: LedgerAggregator.CategoryDetail {
        LedgerAggregator.categoryDetail(of: entries, categoryName: categoryName,
                                        from: start, to: end, calendar: calendar,
                                        merchantAliases: snapshot.map.displayNameByOriginal)
    }

    /// 与本页商户相关的建议合并（提示条只提醒本页商户名参与的对）。
    private var pageSuggestions: [MerchantNormalizer.MergeSuggestion] {
        snapshot.suggestions(relatedTo: Set(detail.topMerchants.map(\.name)))
    }

    /// B3 修复：归属本分类的关联退款账目（与 categoryDetail 的退款归属同口径——
    /// 目标分类取原支出分类、退款按自身日期入区间）。流水含退款行后，列表代数和 = 净合计。
    private var attributedRefundTxns: [Transaction] {
        let byID = Dictionary(transactions.map { ($0.uuid, $0) }, uniquingKeysWith: { first, _ in first })
        return transactions.filter { txn in
            guard txn.isRefund, !txn.isExcludedFromStats,
                  let related = txn.relatedTransactionId, related != txn.uuid,
                  txn.transactionDate >= start, txn.transactionDate < end else { return false }
            let target = byID[related]?.categoryName ?? txn.categoryName ?? "其他"
            return target == categoryName
        }
    }

    /// 流水展示行 = 支出 + 归属退款，按日期倒序混排。
    private var displayRows: [Transaction] {
        (inRangeTransactions + attributedRefundTxns)
            .sorted { $0.transactionDate > $1.transactionDate }
    }

    private var inRangeTransactions: [Transaction] {
        transactions.filter {
            $0.type == .expense && !$0.isRefund && !$0.isExcludedFromStats
                && ($0.categoryName ?? "其他") == categoryName
                && $0.transactionDate >= start && $0.transactionDate < end
        }
    }

    /// 某商户（归一显示名）在本分类区间内的账目（与 categoryDetail 商户聚合同口径：支出、非退款、计入统计）。
    /// 「未记商户」聚合桶对应 merchant 为 nil 的账目；其余按归一组的原始名集合反查。
    func merchantTransactions(_ name: String) -> [Transaction] {
        if name == LedgerAggregator.unrecordedMerchantName {
            return inRangeTransactions.filter { $0.merchant == nil }
        }
        let originals = snapshot.originalsByDisplay[name] ?? [name]
        return inRangeTransactions.filter { originals.contains($0.merchant ?? "") }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.s4) {
                VStack(alignment: .leading, spacing: DS.s1) {
                    // B3 修复（2026-12-10 交互审查）：大数字改净合计——与入口处（环形扇区/
                    // 「花在哪」排行）金额同口径，退款在页内如实披露，流水含退款行可配平。
                    Text("净合计 · \(String(detail.transactionCount)) 笔支出")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(MoneyFormatter.string(cents: detail.netTotalCents))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    if detail.linkedRefundCents > 0 {
                        Text("原始支出 \(MoneyFormatter.string(cents: detail.totalCents)) · 退款抵扣 −\(MoneyFormatter.string(cents: detail.linkedRefundCents))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                trendCard
                if !detail.topMerchants.isEmpty {
                    merchantCard
                }
                txnCard
            }
            .padding(.horizontal, DS.s4)
            .padding(.bottom, DS.s6)
        }
        .background { ThemePageBackground() }
        .navigationTitle(title.isEmpty ? categoryName : "\(categoryName) · \(title)")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var trendCard: some View {
        VStack(alignment: .leading, spacing: DS.s2) {
            Text("每日趋势").font(.subheadline.weight(.medium))
            Chart(detail.daily, id: \.date) { item in
                BarMark(
                    x: .value("日", item.date, unit: .day),
                    y: .value("支出", Double(item.expenseCents) / 100)
                )
                .foregroundStyle(CategoryStyle.color(named: categoryName, kind: .expense).opacity(0.8))
                .cornerRadius(2)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                    AxisValueLabel(format: .dateTime.day())
                }
            }
            .frame(height: 130)
            if detail.linkedRefundCents > 0 {
                Text("每日趋势与商户 Top 为原始支出口径（未扣退款）")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(DS.s4)
        .themeCard()
    }

    private var merchantCard: some View {
        VStack(alignment: .leading, spacing: DS.s3) {
            Text("商户 Top").font(.subheadline.weight(.medium))
            if !pageSuggestions.isEmpty {
                NavigationLink {
                    MerchantMergeManageView()
                } label: {
                    HStack(spacing: DS.s2) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(theme.palette.accentOchre)
                        Text("发现 \(String(pageSuggestions.count)) 组相似商户")
                            .font(.footnote)
                            .foregroundStyle(.primary)
                        Spacer()
                        Text("查看")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(theme.palette.brand)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(DS.s2)
                    .background(theme.palette.accentOchre.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("merchant.suggestionBanner")
            }
            VStack(spacing: 0) {
                ForEach(detail.topMerchants, id: \.name) { merchant in
                    NavigationLink {
                        MerchantDrillDownView(categoryName: categoryName,
                                              start: start, end: end,
                                              merchantName: merchant.name, title: title)
                    } label: {
                        merchantRow(merchant)
                    }
                    .buttonStyle(.plain)
                    // 「未记商户」是无商户账目的聚合占位，不参与归一，不提供合并入口
                    .contextMenu {
                        if merchant.name != LedgerAggregator.unrecordedMerchantName {
                            Button {
                                mergeEditorTarget = MerchantMergeManageView.EditorTarget(preselect: [merchant.name])
                            } label: {
                                Label("与其他商户合并…", systemImage: "arrow.triangle.merge")
                            }
                        }
                    }
                    if merchant.name != detail.topMerchants.last?.name {
                        Divider().opacity(0.5)
                    }
                }
            }
        }
        .padding(DS.s5)
        .themeCard()
        .sheet(item: $mergeEditorTarget) { target in
            MerchantMergeEditorView(preselect: target.preselect)
        }
    }

    /// 商户行可点进该商户的明细（点开即回答「这笔合计是哪几笔」）。
    /// 归一组行下小字披露并入的别名（统计合并、明细保留原始名）。
    private func merchantRow(_ merchant: LedgerAggregator.MerchantTotal) -> some View {
        let count = merchantTransactions(merchant.name).count
        let aliases = snapshot.aliasNames(forDisplay: merchant.name)
        return VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: DS.s2) {
                Text(merchant.name)
                    .font(.subheadline)
                    .lineLimit(1)
                if count > 0 {
                    Text("\(String(count)) 笔")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                Text(MoneyFormatter.string(cents: merchant.amountCents))
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            if !aliases.isEmpty {
                Text("已含别名：\(aliases.joined(separator: "、"))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, DS.s2)
        .contentShape(Rectangle())
    }

    private var txnCard: some View {
        VStack(alignment: .leading, spacing: DS.s2) {
            Text("流水").font(.subheadline.weight(.medium))
            VStack(spacing: 0) {
                ForEach(displayRows) { txn in
                    NavigationLink {
                        TransactionDetailView(transaction: txn)
                    } label: {
                        TransactionRowView(transaction: txn)
                            .padding(.vertical, DS.s2)
                    }
                    .buttonStyle(.plain)
                    if txn.uuid != displayRows.last?.uuid {
                        Divider().opacity(0.5)
                    }
                }
            }
        }
        .padding(DS.s5)
        .themeCard()
    }
}

// MARK: - 商户下钻页（商户 Top 点击落点）

/// 单个商户（归一显示名）在「分类 ∩ 区间」内的全部账目：点商户 Top 行进来，一眼看到合计由哪几笔构成。
/// 口径与聚合层完全一致（支出、非退款、计入统计），合计必然等于上一页商户行的金额。
/// 归一组按组内原始名集合反查账目；逐笔流水仍显示各账目的原始商户名（数据原则：映射不改写账目）。
struct MerchantDrillDownView: View {
    let categoryName: String
    let start: Date
    let end: Date
    let merchantName: String
    var title: String = ""

    @Query(sort: \Transaction.transactionDate, order: .reverse) private var transactions: [Transaction]
    @Query private var merchantRules: [MerchantGroupRule]

    /// 该归一显示名覆盖的原始商户名集合（「未记商户」桶不在归一范围内）。
    private var originals: Set<String> {
        guard merchantName != LedgerAggregator.unrecordedMerchantName else { return [] }
        let snapshot = MerchantNormalization.build(transactions: transactions, rules: merchantRules)
        return snapshot.originalsByDisplay[merchantName] ?? [merchantName]
    }

    private var merchantTxns: [Transaction] {
        let originals = self.originals
        return transactions.filter {
            $0.type == .expense && !$0.isRefund && !$0.isExcludedFromStats
                && ($0.categoryName ?? "其他") == categoryName
                && (merchantName == LedgerAggregator.unrecordedMerchantName ? $0.merchant == nil : originals.contains($0.merchant ?? ""))
                && $0.transactionDate >= start && $0.transactionDate < end
        }
    }

    private var totalCents: Int64 {
        merchantTxns.reduce(Int64(0)) { $0 + $1.amountCents }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.s4) {
                VStack(alignment: .leading, spacing: DS.s1) {
                    Text("合计 · \(merchantTxns.count) 笔 · \(categoryName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(MoneyFormatter.string(cents: totalCents))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
                VStack(alignment: .leading, spacing: DS.s2) {
                    Text("流水").font(.subheadline.weight(.medium))
                    VStack(spacing: 0) {
                        ForEach(merchantTxns) { txn in
                            NavigationLink {
                                TransactionDetailView(transaction: txn)
                            } label: {
                                TransactionRowView(transaction: txn)
                                    .padding(.vertical, DS.s2)
                            }
                            .buttonStyle(.plain)
                            if txn.uuid != merchantTxns.last?.uuid {
                                Divider().opacity(0.5)
                            }
                        }
                    }
                }
                .padding(DS.s5)
                .themeCard()
            }
            .padding(.horizontal, DS.s4)
            .padding(.bottom, DS.s6)
        }
        .background { ThemePageBackground() }
        .navigationTitle(title.isEmpty ? merchantName : "\(merchantName) · \(title)")
        .navigationBarTitleDisplayMode(.inline)
    }
}
