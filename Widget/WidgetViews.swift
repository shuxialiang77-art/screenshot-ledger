import SwiftUI
import LedgerCore

// MARK: - 小组件视图（Ledger 与 LedgerWidget 两个 target 共用编译）
//
// v2 版式（mock-2026-12-07-widgets-v2 示意图，用户已确认）：
// - 小 A「本周花费」：本周至今 + 迷你 7 日柱 + 上周同期环比
// - 小 B「预算圆环」：月预算进度环 + 已花/剩余 + 日均还可花
// - 中 A「本周账周」：12月第N周 + 支出/收入 + 一行日历 + 每日柱状图（收支页日历收起态同构）
// - 中 B「可花+今日明细」：沿用 v1
// - 大 A「月历账本」：月头 + 带金额月历 + 周柱
// - 大 B「预算仪表盘」：预算环 + 燃尽预估 + 全月日柱 + 分类 Top3
//
// 设计约定：
// - 外观跟随 App 主题（WidgetConfig.theme 经 App Group 传递），牛皮纸/暗夜棕带衬线金额与纸纹；
//   浅深色随系统 colorScheme 切换 Theme.swift 同名色板（**色值与 Theme.swift 双份维护，改色两边同步**）
// - 语义色：支出不着色、收入绿、超支红、>90% 橙（不只靠颜色：金额带 − / +、环比带 ↓ / ↑）
// - 金额一律 Int64 分 → MoneyFormatter / WidgetMoney.compact；tabular 对齐用 .monospacedDigit()
// - 未来日期不画 0 柱（淡显），0 消费日画短基线，两者可区分
// - 快照缺失 / 月份翻篇 → 用户可读中文空态

/// 尺寸抽象：视图层不接触 WidgetKit 类型（本文件两端共用）。
enum WidgetSizeKind {
    case small, medium, large

    /// 该尺寸当前格式对应的版式。
    var formatLabel: String {
        switch self {
        case .small: return "小尺寸"
        case .medium: return "中尺寸"
        case .large: return "大尺寸"
        }
    }
}

// MARK: - 主题（与 App/DesignSystem/Theme.swift 的色板同源）

/// 小组件主题色板。由 `WidgetConfig.theme`（App 主题 rawValue）+ 系统 colorScheme 解析。
/// clean 保持系统观感（语义色），其余主题带纸纹与衬线金额。
struct WidgetTheme {
    let backgroundTop: Color
    let backgroundBottom: Color
    let primary: Color
    let secondary: Color
    let brand: Color
    let onBrand: Color
    let income: Color
    /// 柱状图/分类条用（支出方向的数据色）。
    let chart: Color
    let over: Color
    let warn: Color
    let track: Color
    let divider: Color
    /// 纸纹墨色（grain = false 时不用）。
    let grainInk: Color
    let grain: Bool
    let serif: Bool

    var heroDesign: Font.Design { serif ? .serif : .rounded }
    var amountDesign: Font.Design { serif ? .serif : .default }
    /// 过去日的柱/次级图形透明度。
    var chartDimmedOpacity: Double { 0.5 }

    static func resolve(themeRaw: String, scheme: ColorScheme) -> WidgetTheme {
        switch themeRaw {
        case "parchment":
            return scheme == .dark ? parchmentDark : parchmentLight
        case "nightBrown":
            return nightBrown
        default:
            return clean(scheme: scheme)
        }
    }

    /// 清爽白：系统语义色（与 v1 观感一致）。
    private static func clean(scheme: ColorScheme) -> WidgetTheme {
        WidgetTheme(
            backgroundTop: Color(uiColor: .systemGray6),
            backgroundBottom: Color(uiColor: .systemGray6),
            primary: .primary,
            secondary: .secondary,
            brand: .accentColor,
            onBrand: .white,
            income: .green,
            chart: .accentColor,
            over: .red,
            warn: .orange,
            track: Color.primary.opacity(0.12),
            divider: Color.primary.opacity(0.12),
            grainInk: .clear,
            grain: false,
            serif: false)
    }

    /// 复古牛皮纸 · 浅色（= Theme.swift parchment light）。
    private static let parchmentLight = WidgetTheme(
        backgroundTop: Color(widgetHex: 0xFBF3E1),
        backgroundBottom: Color(widgetHex: 0xEFDEBC),
        primary: Color(widgetHex: 0x5A4636),
        secondary: Color(widgetHex: 0x735D49),
        brand: Color(widgetHex: 0x5A4636),
        onBrand: Color(widgetHex: 0xFFF8EB),
        income: Color(widgetHex: 0x476A4D),
        chart: Color(widgetHex: 0x9B5B2E),
        over: Color(widgetHex: 0xA23F36),
        warn: Color(widgetHex: 0xA87332),
        track: Color(widgetHex: 0xB49A76).opacity(0.38),
        divider: Color(widgetHex: 0xB49A76).opacity(0.45),
        grainInk: Color(widgetHex: 0x5A4636),
        grain: true,
        serif: true)

    /// 复古牛皮纸 · 深色（= Theme.swift parchment dark）。
    private static let parchmentDark = WidgetTheme(
        backgroundTop: Color(widgetHex: 0x453929),
        backgroundBottom: Color(widgetHex: 0x322921),
        primary: Color(widgetHex: 0xF3E4C8),
        secondary: Color(widgetHex: 0xCDBA9A),
        brand: Color(widgetHex: 0xE4CDA8),
        onBrand: Color(widgetHex: 0x302318),
        income: Color(widgetHex: 0xA8C39B),
        chart: Color(widgetHex: 0xE8B36E),
        over: Color(widgetHex: 0xF1A49A),
        warn: Color(widgetHex: 0xD9AD73),
        track: Color(widgetHex: 0x80694F).opacity(0.55),
        divider: Color(widgetHex: 0x80694F).opacity(0.6),
        grainInk: Color(widgetHex: 0xF3E4C8),
        grain: true,
        serif: true)

    /// 暗夜棕：深色专属主题，深浅外观都用深棕板（= Theme.swift nightBrown）。
    private static let nightBrown = WidgetTheme(
        backgroundTop: Color(widgetHex: 0x403029),
        backgroundBottom: Color(widgetHex: 0x30241F),
        primary: Color(widgetHex: 0xF8EBDD),
        secondary: Color(widgetHex: 0xD0BBAA),
        brand: Color(widgetHex: 0xE7C5A2),
        onBrand: Color(widgetHex: 0x2B1C16),
        income: Color(widgetHex: 0xA5C7A5),
        chart: Color(widgetHex: 0xEDB879),
        over: Color(widgetHex: 0xF3A7A0),
        warn: Color(widgetHex: 0xDAB080),
        track: Color(widgetHex: 0x806452).opacity(0.5),
        divider: Color(widgetHex: 0x806452).opacity(0.6),
        grainInk: Color(widgetHex: 0xF8EBDD),
        grain: false,
        serif: false)
}

/// 小组件容器背景：主题渐变 +（牛皮纸）稀疏纸纹线。WidgetKit 的 containerBackground
/// 与设置页预览共用此视图。
struct WidgetContainerBackground: View {
    let theme: WidgetTheme

    var body: some View {
        ZStack {
            LinearGradient(colors: [theme.backgroundTop, theme.backgroundBottom],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            if theme.grain {
                PaperGrainCanvas(ink: theme.grainInk)
                    .allowsHitTesting(false)
            }
        }
    }

    /// 纸纹：两组固定角度的 1px 细线（112°/23° 附近），透明度极低。
    /// Canvas 一次绘制即可，无随机性（避免每次渲染观感漂移）。
    private struct PaperGrainCanvas: View {
        let ink: Color

        var body: some View {
            Canvas { context, size in
                var mutableContext = context
                drawDiagonals(step: 9, dxPerHeight: 0.45, opacity: 0.032, size: size, context: &mutableContext)
                drawDiagonals(step: 13, dxPerHeight: -0.28, opacity: 0.026, size: size, context: &mutableContext)
            }
        }

        private func drawDiagonals(step: CGFloat, dxPerHeight: CGFloat, opacity: Double,
                                   size: CGSize, context: inout GraphicsContext) {
            let dx = size.height * dxPerHeight
            var originX = -abs(dx) - step
            let stroke = ink.opacity(opacity)
            while originX < size.width + abs(dx) + step {
                var path = Path()
                path.move(to: CGPoint(x: originX, y: size.height))
                path.addLine(to: CGPoint(x: originX + dx, y: 0))
                context.stroke(path, with: .color(stroke), lineWidth: 1)
                originX += step
            }
        }
    }
}

// MARK: - 根分发

struct WidgetBodyView: View {
    let snapshot: WidgetSnapshot?
    let config: WidgetConfig
    let size: WidgetSizeKind

    @Environment(\.colorScheme) private var scheme

    private var theme: WidgetTheme { WidgetTheme.resolve(themeRaw: config.theme, scheme: scheme) }

    private var format: WidgetFormat {
        switch size {
        case .small: return config.formatSmall
        case .medium: return config.formatMedium
        case .large: return config.formatLarge
        }
    }

    var body: some View {
        if let snapshot, !WidgetMath.isStaleMonth(snapshot, now: Date()) {
            Group {
                switch (size, format) {
                case (.small, .a): WidgetSmallGlanceView(snapshot: snapshot, config: config, theme: theme)
                case (.small, .b): WidgetSmallProgressView(snapshot: snapshot, config: config, theme: theme)
                case (.small, .c): WidgetSmallRangeView(snapshot: snapshot, config: config, theme: theme)
                case (.medium, .a): WidgetMediumChartView(snapshot: snapshot, config: config, theme: theme)
                case (.medium, .b): WidgetMediumDetailView(snapshot: snapshot, config: config, theme: theme)
                case (.medium, .c): WidgetMediumDetailView(snapshot: snapshot, config: config, theme: theme) // 中尺寸暂无 C，回退 B
                case (.large, .a): WidgetLargeCalendarView(snapshot: snapshot, config: config, theme: theme)
                case (.large, .b): WidgetLargeDashboardView(snapshot: snapshot, config: config, theme: theme)
                case (.large, .c): WidgetLargeDashboardView(snapshot: snapshot, config: config, theme: theme) // 大尺寸暂无 C，回退 B
                }
            }
        } else if let snapshot, WidgetMath.isStaleMonth(snapshot, now: Date()) {
            WidgetEmptyView(icon: "calendar.badge.exclamationmark",
                            title: "新月份开始了",
                            message: "打开记账 App 刷新数据。",
                            theme: theme)
        } else {
            WidgetEmptyView(icon: "rectangle.on.rectangle",
                            title: "还没有数据",
                            message: "打开记账 App 后，小组件会自动同步。",
                            theme: theme)
        }
    }
}

// MARK: - 空态

struct WidgetEmptyView: View {
    let icon: String
    let title: String
    let message: String
    let theme: WidgetTheme

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(theme.secondary)
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.primary)
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(theme.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(14)
    }
}

// MARK: - 通用小组件

/// 金额文本：隐私遮罩统一走这里（¥•••）。
func widgetMoney(_ cents: Int64, masked: Bool) -> String {
    masked ? "¥•••" : MoneyFormatter.string(cents: cents)
}

/// 主题化字体：金额类（衬线跟随主题，Dynamic Type 不适用于组件固定字号场景）。
func widgetFont(_ theme: WidgetTheme, size: CGFloat, weight: Font.Weight = .regular,
                design: Font.Design? = nil) -> Font {
    .system(size: size, weight: weight, design: design ?? theme.amountDesign)
}

/// 预算细进度条：正常 brand、>90% warn、超支 over（口径与首页预算块一致）。比例 clamp 0...1。
struct WidgetProgressBar: View {
    let progress: Double
    let theme: WidgetTheme

    private var clamped: Double { min(max(progress, 0), 1) }
    private var color: Color {
        if progress > 1 { return theme.over }
        if progress > 0.9 { return theme.warn }
        return theme.brand
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(theme.track)
                Capsule().fill(color).frame(width: max(2, geo.size.width * clamped))
            }
        }
        .frame(height: 4.5)
    }
}

/// 进度圆环（小 B 预算 / 小 C 区间收支）：中心衬线百分比，环色随进度。
/// style = .budget：>100% 红、>90% 橙、其余 brand（预算语义）；
/// style = .spendRatio：>100%（花得比收入多）红、其余 brand。环弧 clamp 到一圈，
/// 超过 100% 时靠颜色 + 真实百分比文字表达（不只靠颜色）。
struct WidgetProgressRing: View {
    enum RingStyle { case budget, spendRatio }
    let progress: Double
    let lineWidth: CGFloat
    let percentFontSize: CGFloat
    let theme: WidgetTheme
    var style: RingStyle = .budget

    private var clamped: Double { min(max(progress, 0), 1) }
    private var color: Color {
        switch style {
        case .budget:
            if progress > 1 { return theme.over }
            if progress > 0.9 { return theme.warn }
            return theme.brand
        case .spendRatio:
            // 支出 ≥ 收入（含零收入却有支出）都算警戒态；>100% 时弧已画满，靠颜色+文字表达
            return progress >= 1 ? theme.over : theme.brand
        }
    }
    private var percentText: String { "\(Int((progress * 100).rounded()))%" }

    var body: some View {
        ZStack {
            Circle()
                .stroke(theme.track, style: StrokeStyle(lineWidth: lineWidth))
            Circle()
                .trim(from: 0, to: clamped)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(percentText)
                .font(.system(size: percentFontSize, weight: .bold, design: theme.heroDesign))
                .monospacedDigit()
                .foregroundStyle(theme.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .accessibilityLabel(style == .budget
            ? "本月预算已使用\(percentText)"
            : "区间支出已达收入的\(percentText)")
    }
}

/// 迷你 7 日柱（小 A 底部）：今天实心、过去半透、未来只有淡基线（不画 0）。
struct WidgetWeekMiniBars: View {
    let columns: [WidgetWeekDayColumn]
    let theme: WidgetTheme

    private var maxCents: Int64 {
        max(columns.map(\.expenseCents).max() ?? 0, 1)
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(columns) { column in
                VStack(spacing: 2) {
                    bar(for: column)
                    Text(column.weekdayChar)
                        .font(.system(size: 7.5, weight: column.isToday ? .semibold : .regular))
                        .foregroundStyle(column.isToday ? theme.primary : theme.secondary)
                        .opacity(column.isFuture ? 0.45 : 1)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private func bar(for column: WidgetWeekDayColumn) -> some View {
        GeometryReader { geo in
            let height = barHeight(for: column, in: geo.size.height)
            RoundedRectangle(cornerRadius: 1.5)
                .fill(barColor(for: column))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .frame(height: height, alignment: .bottom)
        }
        .frame(height: 30)
    }

    private func barHeight(for column: WidgetWeekDayColumn, in available: CGFloat) -> CGFloat {
        if column.isFuture { return 1.5 }
        if column.expenseCents == 0 { return 2 }
        return max(3, available * Double(column.expenseCents) / Double(maxCents))
    }

    private func barColor(for column: WidgetWeekDayColumn) -> Color {
        if column.isFuture { return theme.primary.opacity(0.14) }
        if column.expenseCents == 0 { return theme.primary.opacity(0.3) }
        return column.isToday ? theme.chart : theme.chart.opacity(theme.chartDimmedOpacity)
    }
}

/// 中尺寸日历列的一格数据（视图层组装，weekdayChar 由视图给）。
struct WidgetWeekDayColumn: Identifiable {
    enum State { case past, today, future }
    let id: String        // dayKey
    let dayNumber: Int
    let weekdayChar: String
    let expenseCents: Int64
    let state: State
    var isToday: Bool { state == .today }
    var isFuture: Bool { state == .future }
}

/// 从快照组装「本周」7 列（周一起始跟随设置）。数据源 recentDays（≤14 天必覆盖整周）。
func widgetWeekColumns(of snapshot: WidgetSnapshot, now: Date,
                       weekStartMonday: Bool, calendar: Calendar = .current) -> [WidgetWeekDayColumn] {
    var cal = calendar
    cal.firstWeekday = weekStartMonday ? 2 : 1
    let interval = WidgetMath.weekInterval(of: now, weekStartMonday: weekStartMonday, calendar: calendar)
    let weekdayChars = weekStartMonday
        ? ["一", "二", "三", "四", "五", "六", "日"]
        : ["日", "一", "二", "三", "四", "五", "六"]
    let byKey = Dictionary(snapshot.recentDays.map { ($0.dayKey, $0) }, uniquingKeysWith: { first, _ in first })

    var columns: [WidgetWeekDayColumn] = []
    for offset in 0..<7 {
        guard let day = cal.date(byAdding: .day, value: offset, to: interval.start) else { continue }
        let key = WidgetDayKey.string(from: day, calendar: cal)
        let weekdayIndex = (cal.component(.weekday, from: day) - cal.firstWeekday + 7) % 7
        let amount = byKey[key]?.expenseCents ?? 0
        let state: WidgetWeekDayColumn.State
        if cal.isDate(day, inSameDayAs: now) {
            state = .today
        } else {
            state = day > now ? .future : .past
        }
        columns.append(WidgetWeekDayColumn(
            id: key,
            dayNumber: cal.component(.day, from: day),
            weekdayChar: weekdayChars[weekdayIndex],
            expenseCents: amount,
            state: state))
    }
    return columns
}

/// 明细行：色点 + 商户 + 分类 + 金额（支出 − 不着色 / 收入 + 绿）。
struct WidgetDetailRow: View {
    let brief: WidgetTxnBrief
    let masked: Bool
    let theme: WidgetTheme

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(brief.merchantName ?? LedgerAggregator.unrecordedMerchantName)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(theme.primary)
                .lineLimit(1)
            Text(brief.categoryName ?? "")
                .font(.system(size: 9.5))
                .foregroundStyle(theme.secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(amountText)
                .font(widgetFont(theme, size: 11.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(brief.isExpense ? theme.primary : theme.income)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }

    private var color: Color {
        guard let name = brief.categoryName else { return theme.brand }
        return widgetCategoryColor(named: name)
    }

    private var amountText: String {
        masked
            ? "¥•••"
            : MoneyFormatter.transaction(cents: brief.amountCents,
                                         type: brief.isExpense ? .expense : .income)
    }
}

/// 「今日可花」英雄数字：超支 → 红色「已超 ¥x」；未设预算 → 显示「今日已花」。
struct WidgetSpendableHero: View {
    let snapshot: WidgetSnapshot
    let masked: Bool
    let theme: WidgetTheme

    private var spendable: Int64? {
        WidgetMath.spendableTodayCents(of: snapshot, now: Date())
    }

    var body: some View {
        if let spendable {
            if spendable < 0 {
                VStack(alignment: .leading, spacing: 1) {
                    Text("已超支")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.over)
                    Text(widgetMoney(-spendable, masked: masked))
                        .font(.system(size: 28, weight: .bold, design: theme.heroDesign))
                        .monospacedDigit()
                        .foregroundStyle(theme.over)
                }
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text("今日可花")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.secondary)
                    Text(widgetMoney(spendable, masked: masked))
                        .font(.system(size: 28, weight: .bold, design: theme.heroDesign))
                        .monospacedDigit()
                        .foregroundStyle(theme.primary)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 1) {
                Text("今日已花")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.secondary)
                Text(widgetMoney(WidgetMath.todayExpenseCents(of: snapshot, now: Date()), masked: masked))
                    .font(.system(size: 28, weight: .bold, design: theme.heroDesign))
                    .monospacedDigit()
                    .foregroundStyle(theme.primary)
            }
        }
    }
}

/// 小键值行（左灰标题 + 右粗值）。
struct WidgetKeyValueRow: View {
    let title: String
    let value: String
    var valueColor: Color?
    let theme: WidgetTheme

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(theme.secondary)
            Spacer(minLength: 4)
            Text(value)
                .font(widgetFont(theme, size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(valueColor ?? theme.primary)
        }
    }
}

/// 周环比小标签（↓ 绿 / ↑ 红；nil 时不渲染）。Accessibility 靠箭头符号不只靠颜色。
struct WidgetWeekDeltaLabel: View {
    let percent: Int?
    let lastWeekCents: Int64
    let masked: Bool
    let theme: WidgetTheme

    var body: some View {
        if let percent, percent != 0 {
            HStack(spacing: 3) {
                Text(percent < 0 ? "↓" : "↑")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(percent < 0 ? theme.income : theme.over)
                Text("\(abs(percent))%")
                    .font(.system(size: 10.5, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(percent < 0 ? theme.income : theme.over)
                Text("上周同期 \(widgetMoney(lastWeekCents, masked: masked))")
                    .font(.system(size: 9.5))
                    .foregroundStyle(theme.secondary)
                    .monospacedDigit()
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityLabel(percent < 0
                ? "比上周同期少花\(abs(percent))%"
                : "比上周同期多花\(percent)%")
        }
    }
}

// MARK: - 小尺寸 A「本周花费」

struct WidgetSmallGlanceView: View {
    let snapshot: WidgetSnapshot
    let config: WidgetConfig
    let theme: WidgetTheme

    private var columns: [WidgetWeekDayColumn] {
        widgetWeekColumns(of: snapshot, now: Date(), weekStartMonday: snapshot.weekStartMonday)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("本周花费")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(theme.secondary)
                Spacer(minLength: 4)
                if let average = WidgetMath.weekDailyAverageCents(of: snapshot, now: Date(),
                                                                  weekStartMonday: snapshot.weekStartMonday) {
                    Text("日均 \(widgetMoney(average, masked: config.privacyMask))")
                        .font(.system(size: 9.5))
                        .monospacedDigit()
                        .foregroundStyle(theme.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            Text(widgetMoney(WidgetMath.weekExpenseCents(of: snapshot, now: Date(),
                                                         weekStartMonday: snapshot.weekStartMonday),
                             masked: config.privacyMask))
                .font(.system(size: 24, weight: .bold, design: theme.heroDesign))
                .monospacedDigit()
                .foregroundStyle(theme.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.top, 2)
            Spacer(minLength: 4)
            WidgetWeekMiniBars(columns: columns, theme: theme)
            WidgetWeekDeltaLabel(percent: WidgetMath.weekOverWeekPercent(of: snapshot, now: Date(),
                                                                         weekStartMonday: snapshot.weekStartMonday),
                                 lastWeekCents: WidgetMath.lastWeekSamePeriodCents(of: snapshot, now: Date(),
                                                                                   weekStartMonday: snapshot.weekStartMonday),
                                 masked: config.privacyMask,
                                 theme: theme)
                .padding(.top, 5)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 小尺寸 B「预算圆环」

struct WidgetSmallProgressView: View {
    let snapshot: WidgetSnapshot
    let config: WidgetConfig
    let theme: WidgetTheme

    private var progress: Double? { WidgetMath.budgetProgress(of: snapshot, now: Date()) }
    private var daysLeftText: String {
        let calendar = Calendar.current
        let today = calendar.component(.day, from: Date())
        let daysInMonth = calendar.range(of: .day, in: .month, for: Date())?.count ?? 30
        return "剩 \(max(0, daysInMonth - today)) 天"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("本月预算")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(theme.secondary)
                Spacer(minLength: 4)
                Text(daysLeftText)
                    .font(.system(size: 9.5))
                    .monospacedDigit()
                    .foregroundStyle(theme.secondary)
            }
            Spacer(minLength: 2)
            HStack(spacing: 8) {
                if let progress {
                    WidgetProgressRing(progress: progress, lineWidth: 6, percentFontSize: 12, theme: theme)
                        .frame(width: 50, height: 50)
                    VStack(alignment: .leading, spacing: 4) {
                        keyRow("已花", widgetMoney(WidgetMath.monthSpentCents(of: snapshot), masked: config.privacyMask))
                        keyRow("预算", widgetMoney(snapshot.monthlyBudgetCents ?? 0, masked: config.privacyMask))
                        keyRow("剩余",
                               widgetMoney(abs((snapshot.monthlyBudgetCents ?? 0) - WidgetMath.monthSpentCents(of: snapshot)),
                                           masked: config.privacyMask),
                               color: remainingColor)
                    }
                } else {
                    // 未设预算降级：直接展示本月已花
                    VStack(alignment: .leading, spacing: 2) {
                        Text("本月已花")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(theme.secondary)
                        Text(widgetMoney(WidgetMath.monthSpentCents(of: snapshot), masked: config.privacyMask))
                            .font(.system(size: 24, weight: .bold, design: theme.heroDesign))
                            .monospacedDigit()
                            .foregroundStyle(theme.primary)
                    }
                }
                Spacer(minLength: 0)
            }
            Spacer(minLength: 2)
            bottomLine
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var remainingColor: Color? {
        guard let budget = snapshot.monthlyBudgetCents else { return nil }
        return WidgetMath.monthSpentCents(of: snapshot) > budget ? theme.over : theme.income
    }

    /// 底部洞察行：预算内 → 日均还可花；超支 → 红「已超支」；未设预算 → 引导设预算。
    /// 「按剩余天数」口径说明放设置页 footer（小尺寸宽度 precious，不放组件里）。
    @ViewBuilder
    private var bottomLine: some View {
        if let progress {
            if let spendable = WidgetMath.spendableTodayCents(of: snapshot, now: Date()), spendable >= 0 {
                HStack(spacing: 3) {
                    Text("日均还可花")
                        .font(.system(size: 9.5))
                        .foregroundStyle(theme.secondary)
                    Text(widgetMoney(spendable, masked: config.privacyMask))
                        .font(widgetFont(theme, size: 10.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(theme.primary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            } else if let spendable = WidgetMath.spendableTodayCents(of: snapshot, now: Date()) {
                Text("已超支，日均要压 \(widgetMoney(-spendable, masked: config.privacyMask))")
                    .font(.system(size: 9.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(theme.over)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        } else {
            Text("在设置 → 预算中设一个月预算")
                .font(.system(size: 9.5))
                .foregroundStyle(theme.secondary)
                .lineLimit(1)
        }
    }

    private func keyRow(_ title: String, _ value: String, color: Color? = nil) -> some View {
        HStack(spacing: 3) {
            Text(title)
                .font(.system(size: 9.5))
                .foregroundStyle(theme.secondary)
            Text(value)
                .font(widgetFont(theme, size: 10.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(color ?? theme.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
    }
}

// MARK: - 小尺寸 C「区间收支」（收支页自定义区间的镜像）

struct WidgetSmallRangeView: View {
    let snapshot: WidgetSnapshot
    let config: WidgetConfig
    let theme: WidgetTheme

    var body: some View {
        if let range = snapshot.range {
            content(range)
        } else {
            WidgetEmptyView(icon: "calendar.badge.clock",
                            title: "还没有自定义区间",
                            message: "在 收支 › 统计图 里设置起止日期后，这里展示该区间的收支。",
                            theme: theme)
        }
    }

    private func content(_ range: WidgetRangeBrief) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(range.title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(theme.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 4)
                Text("\(range.dayCount) 天")
                    .font(.system(size: 9.5))
                    .monospacedDigit()
                    .foregroundStyle(theme.secondary)
            }
            Spacer(minLength: 2)
            HStack(spacing: 8) {
                if let ratio = WidgetMath.rangeSpendRatio(of: snapshot) {
                    WidgetProgressRing(progress: ratio, lineWidth: 6, percentFontSize: 12,
                                       theme: theme, style: .spendRatio)
                        .frame(width: 50, height: 50)
                }
                VStack(alignment: .leading, spacing: 4) {
                    keyRow("支出", widgetMoney(range.expenseCents, masked: config.privacyMask),
                           color: theme.primary)
                    keyRow("收入", signedText(range.incomeCents), color: theme.income)
                    if let balance = WidgetMath.rangeBalanceCents(of: snapshot) {
                        keyRow("结余", signedText(balance),
                               color: balance < 0 ? theme.over : theme.primary)
                    }
                }
                Spacer(minLength: 0)
            }
            Spacer(minLength: 2)
            bottomLines(range)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// 底部洞察两行：日均支出（区间支出 ÷ 含首尾天数，同统计页「日均」）；
    /// 日均可花（结余 ÷ 区间剩余天数，含今天；区间已结束/结余 ≤ 0 时隐藏）。
    @ViewBuilder
    private func bottomLines(_ range: WidgetRangeBrief) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 3) {
                Text("日均支出")
                    .font(.system(size: 9.5))
                    .foregroundStyle(theme.secondary)
                if let average = WidgetMath.rangeDailyAverageCents(of: snapshot) {
                    Text(widgetMoney(average, masked: config.privacyMask))
                        .font(widgetFont(theme, size: 10.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(theme.primary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            if let allowance = WidgetMath.rangeDailyAllowanceCents(of: snapshot, now: Date()) {
                HStack(spacing: 3) {
                    Text("日均可花")
                        .font(.system(size: 9.5))
                        .foregroundStyle(theme.secondary)
                    Text(widgetMoney(allowance, masked: config.privacyMask))
                        .font(widgetFont(theme, size: 10.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(theme.primary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            }
        }
    }

    /// 方向金额：收入/结余带 +/− 符号（Accessibility 不只靠颜色）；遮罩统一 ¥•••。
    private func signedText(_ cents: Int64) -> String {
        guard !config.privacyMask else { return "¥•••" }
        return MoneyFormatter.signed(cents: cents)
    }

    private func keyRow(_ title: String, _ value: String, color: Color) -> some View {
        HStack(spacing: 3) {
            Text(title)
                .font(.system(size: 9.5))
                .foregroundStyle(theme.secondary)
            Text(value)
                .font(widgetFont(theme, size: 10.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
    }
}

// MARK: - 中尺寸 A「本周账周」

struct WidgetMediumChartView: View {
    let snapshot: WidgetSnapshot
    let config: WidgetConfig
    let theme: WidgetTheme

    private var now: Date { Date() }
    private var weekStartMonday: Bool { snapshot.weekStartMonday }
    private var weekExpenseText: String {
        widgetMoney(WidgetMath.weekExpenseCents(of: snapshot, now: now, weekStartMonday: weekStartMonday),
                    masked: config.privacyMask)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(WidgetMath.weekTitle(of: now, weekStartMonday: weekStartMonday))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(theme.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                Text(WidgetMath.weekRangeText(of: now, weekStartMonday: weekStartMonday))
                    .font(.system(size: 9.5))
                    .monospacedDigit()
                    .foregroundStyle(theme.secondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("支出 \(weekExpenseText)")
                    .font(widgetFont(theme, size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(theme.primary)
                if let income = WidgetMath.weekIncomeCents(of: snapshot, now: now, weekStartMonday: weekStartMonday),
                   income > 0 {
                    Text("收入 +\(widgetMoney(income, masked: config.privacyMask))")
                        .font(widgetFont(theme, size: 12, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(theme.income)
                }
                Spacer(minLength: 4)
                WidgetWeekDeltaLabel(percent: WidgetMath.weekOverWeekPercent(of: snapshot, now: now,
                                                                             weekStartMonday: weekStartMonday),
                                     lastWeekCents: WidgetMath.lastWeekSamePeriodCents(of: snapshot, now: now,
                                                                                       weekStartMonday: weekStartMonday),
                                     masked: config.privacyMask,
                                     theme: theme)
            }
            .padding(.top, 1)
            WeekStrip(columns: widgetWeekColumns(of: snapshot, now: now, weekStartMonday: weekStartMonday),
                      masked: config.privacyMask, theme: theme)
                .padding(.top, 6)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// 上=日号/周几/紧凑金额（基线对齐），下=每日柱（未来日不画 0 柱）。
    private struct WeekStrip: View {
        let columns: [WidgetWeekDayColumn]
        let masked: Bool
        let theme: WidgetTheme

        private var maxCents: Int64 { max(columns.map(\.expenseCents).max() ?? 0, 1) }

        var body: some View {
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(columns) { column in
                    VStack(spacing: 2) {
                        dayNumber(column)
                        Text(column.weekdayChar)
                            .font(.system(size: 8))
                            .foregroundStyle(theme.secondary)
                            .opacity(column.isFuture ? 0.45 : 1)
                        Text(amountText(column))
                            .font(.system(size: 8, weight: column.isToday ? .bold : .semibold))
                            .monospacedDigit()
                            .foregroundStyle(column.isToday ? theme.primary : theme.secondary)
                            .frame(height: 11)
                        Spacer(minLength: 0)
                        bar(column)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 2)
        }

        @ViewBuilder
        private func dayNumber(_ column: WidgetWeekDayColumn) -> some View {
            if column.isToday {
                Text("\(column.dayNumber)")
                    .font(.system(size: 11, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(theme.onBrand)
                    .frame(width: 19, height: 19)
                    .background(Circle().fill(theme.brand))
            } else {
                Text("\(column.dayNumber)")
                    .font(.system(size: 11.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(theme.primary)
                    .opacity(column.isFuture ? 0.35 : 1)
            }
        }

        private func amountText(_ column: WidgetWeekDayColumn) -> String {
            guard !column.isFuture else { return " " }
            guard column.expenseCents > 0 else { return "—" }
            return masked ? "•••" : WidgetMoney.compact(cents: column.expenseCents)
        }

        @ViewBuilder
        private func bar(_ column: WidgetWeekDayColumn) -> some View {
            GeometryReader { geo in
                let height = barHeight(column, in: geo.size.height)
                RoundedRectangle(cornerRadius: 2)
                    .fill(barColor(column))
                    .frame(height: height, alignment: .bottom)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .frame(height: 40)
        }

        private func barHeight(_ column: WidgetWeekDayColumn, in available: CGFloat) -> CGFloat {
            if column.isFuture { return 1.5 }
            if column.expenseCents == 0 { return 2 }
            return max(4, available * Double(column.expenseCents) / Double(maxCents))
        }

        private func barColor(_ column: WidgetWeekDayColumn) -> Color {
            if column.isFuture { return theme.primary.opacity(0.14) }
            if column.expenseCents == 0 { return theme.primary.opacity(0.3) }
            return column.isToday ? theme.chart : theme.chart.opacity(theme.chartDimmedOpacity)
        }
    }
}

// MARK: - 中尺寸 B「可花 + 今日明细」（沿用 v1 结构，主题化）

struct WidgetMediumDetailView: View {
    let snapshot: WidgetSnapshot
    let config: WidgetConfig
    let theme: WidgetTheme

    private var detailTitle: String {
        if snapshot.detailDayKey == WidgetDayKey.string(from: Date()) {
            return "今天 · \(detailDateText)"
        }
        return detailDateText
    }

    private var detailDateText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日"
        return formatter.string(from: WidgetDayKey.date(from: snapshot.detailDayKey) ?? Date())
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                WidgetSpendableHero(snapshot: snapshot, masked: config.privacyMask, theme: theme)
                Spacer()
                if let progress = WidgetMath.budgetProgress(of: snapshot, now: Date()) {
                    WidgetProgressBar(progress: progress, theme: theme)
                    Text("今天已花 \(widgetMoney(WidgetMath.todayExpenseCents(of: snapshot, now: Date()), masked: config.privacyMask))")
                        .font(.system(size: 10))
                        .foregroundStyle(theme.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.top, 5)
                } else {
                    WidgetKeyValueRow(title: "本月已花",
                                      value: widgetMoney(WidgetMath.monthSpentCents(of: snapshot), masked: config.privacyMask),
                                      theme: theme)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle()
                .fill(theme.divider)
                .frame(width: 1)
                .padding(.horizontal, 12)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(detailTitle)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: 4)
                    Text("共 \(snapshot.detailTotalCount) 笔")
                        .font(.system(size: 9.5))
                        .foregroundStyle(theme.secondary)
                        .monospacedDigit()
                }
                if snapshot.detail.isEmpty {
                    Spacer()
                    Text("这一天还没有支出记录")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                    Spacer()
                } else {
                    ForEach(Array(snapshot.detail.prefix(3).enumerated()), id: \.offset) { _, brief in
                        WidgetDetailRow(brief: brief, masked: config.privacyMask, theme: theme)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 大尺寸 A「月历账本」

struct WidgetLargeCalendarView: View {
    let snapshot: WidgetSnapshot
    let config: WidgetConfig
    let theme: WidgetTheme

    private var calendar: Calendar { Calendar.current }
    private var today: Date { Date() }
    private var daysInMonth: Int {
        calendar.range(of: .day, in: .month, for: today)?.count ?? 30
    }
    /// 1 号是周几（相对周起始的偏移，0 = 第一列）。
    private var firstWeekdayOffset: Int {
        var comps = DateComponents()
        comps.year = snapshot.year
        comps.month = snapshot.month
        comps.day = 1
        let firstDay = calendar.date(from: comps) ?? today
        let weekday = calendar.component(.weekday, from: firstDay)
        let offset = weekStartMonday
            ? (weekday + 5) % 7   //周一=0
            : weekday - 1          //周日=0
        return offset
    }
    private var weekStartMonday: Bool { snapshot.weekStartMonday }
    private var weekdaySymbols: [String] {
        weekStartMonday ? ["一", "二", "三", "四", "五", "六", "日"] : ["日", "一", "二", "三", "四", "五", "六"]
    }
    private var todayDay: Int { calendar.component(.day, from: today) }
    private var progress: Double? { WidgetMath.budgetProgress(of: snapshot, now: today) }
    private var monthIncome: Int64 { snapshot.monthIncomeCents }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(snapshot.month)月")
                    .font(.system(size: 14, weight: .bold, design: theme.amountDesign))
                    .foregroundStyle(theme.primary)
                Spacer(minLength: 6)
                Text("已花 \(widgetMoney(WidgetMath.monthSpentCents(of: snapshot), masked: config.privacyMask))")
                    .font(widgetFont(theme, size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(theme.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if monthIncome > 0 {
                    Text("收入 +\(widgetMoney(monthIncome, masked: config.privacyMask))")
                        .font(widgetFont(theme, size: 12, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(theme.income)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            if let progress {
                WidgetProgressBar(progress: progress, theme: theme)
                    .padding(.top, 5)
            }

            // 周几表头 + 日历格（金额缩写同月历「金额模式」）
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(weekdaySymbols, id: \.self) { symbol in
                        Text(symbol)
                            .font(.system(size: 8.5))
                            .foregroundStyle(theme.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                ForEach(0..<calendarRows.count, id: \.self) { rowIndex in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { colIndex in
                            cell(calendarRows[rowIndex][colIndex])
                        }
                    }
                    .padding(.vertical, 1.5)
                }
            }
            .padding(.top, 5)

            Spacer(minLength: 2)
            Divider().overlay(theme.divider)
            weekBars
                .padding(.top, 7)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// 每周一行；空位用 nil。31 天 + 首偏移最多 6 行。
    private var calendarRows: [[Int?]] {
        var cells: [Int?] = Array(repeating: nil, count: firstWeekdayOffset)
        cells += Array(1...daysInMonth) as [Int?]
        while cells.count % 7 != 0 {
            cells.append(nil)
        }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<min($0 + 7, cells.count)]) }
    }

    @ViewBuilder
    private func cell(_ day: Int?) -> some View {
        if let day {
            let amount = snapshot.dailyExpenseByDay[day] ?? 0
            let isToday = day == todayDay
            let isFuture = day > todayDay
            VStack(spacing: 1) {
                Text("\(day)")
                    .font(.system(size: 9.5, weight: isToday ? .bold : .regular))
                    .monospacedDigit()
                Text(amount > 0 ? WidgetMoney.compact(cents: amount) : " ")
                    .font(.system(size: 7.5, weight: isToday ? .bold : .medium))
                    .monospacedDigit()
                    .foregroundStyle(isToday ? theme.primary : theme.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .foregroundStyle(isToday ? theme.onBrand : (isFuture ? theme.primary.opacity(0.38) : theme.primary))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 1)
            .background(isToday ? AnyShapeStyle(theme.brand) : AnyShapeStyle(Color.clear),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        } else {
            Text(" ")
                .font(.system(size: 9.5))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 1)
        }
    }

    /// 底部周柱：第 1..N 周，当前周全彩 + 「至今」，未来周只有淡基线。
    private var weekBars: some View {
        let bars = WidgetMath.monthWeekBars(of: snapshot, now: today,
                                            weekStartMonday: weekStartMonday, calendar: calendar)
        let maxCents = max(bars.map(\.cents).max() ?? 0, 1)
        let barArea: CGFloat = 30
        return HStack(alignment: .bottom, spacing: 6) {
            ForEach(bars, id: \.index) { bar in
                VStack(spacing: 2) {
                    Text(bar.cents > 0 && !bar.isFuture
                         ? WidgetMoney.compact(cents: bar.cents) : " ")
                        .font(.system(size: 8.5, weight: bar.isCurrent ? .bold : .semibold))
                        .monospacedDigit()
                        .foregroundStyle(bar.isCurrent ? theme.primary : theme.secondary)
                        .opacity(bar.isFuture ? 0.25 : 1)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    GeometryReader { geo in
                        let height: CGFloat = bar.isFuture
                            ? 1.5
                            : (bar.cents == 0 ? 2 : max(3, geo.size.height * Double(bar.cents) / Double(maxCents)))
                        RoundedRectangle(cornerRadius: 2)
                            .fill(bar.isFuture
                                  ? theme.primary.opacity(0.14)
                                  : (bar.isCurrent ? theme.chart : theme.chart.opacity(theme.chartDimmedOpacity)))
                            .frame(height: height, alignment: .bottom)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                    .frame(height: barArea)
                    Text("第\(bar.index)周")
                        .font(.system(size: 7.5))
                        .foregroundStyle(theme.secondary)
                        .opacity(bar.isFuture ? 0.45 : 1)
                    Text(bar.isCurrent ? "至今" : " ")
                        .font(.system(size: 7))
                        .foregroundStyle(theme.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: barArea + 34)
    }
}

// MARK: - 大尺寸 B「预算仪表盘」

struct WidgetLargeDashboardView: View {
    let snapshot: WidgetSnapshot
    let config: WidgetConfig
    let theme: WidgetTheme

    private var calendar: Calendar { Calendar.current }
    private var today: Date { Date() }
    private var progress: Double? { WidgetMath.budgetProgress(of: snapshot, now: today) }
    private var topMax: Int64 {
        max(snapshot.topCategories.first?.amountCents ?? 1, 1)
    }
    private var daysInMonth: Int {
        calendar.range(of: .day, in: .month, for: today)?.count ?? 30
    }
    private var todayDay: Int { calendar.component(.day, from: today) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("本月预算")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.secondary)
                Spacer(minLength: 4)
                Text("\(snapshot.month)月 · 剩 \(max(0, daysInMonth - todayDay)) 天")
                    .font(.system(size: 10))
                    .monospacedDigit()
                    .foregroundStyle(theme.secondary)
            }

            HStack(spacing: 14) {
                if let progress {
                    WidgetProgressRing(progress: progress, lineWidth: 8, percentFontSize: 21, theme: theme)
                        .frame(width: 78, height: 78)
                }
                VStack(alignment: .leading, spacing: 5) {
                    keyRow("已花", widgetMoney(WidgetMath.monthSpentCents(of: snapshot), masked: config.privacyMask),
                           color: theme.primary, size: 15)
                    if let budget = snapshot.monthlyBudgetCents {
                        let remaining = budget - WidgetMath.monthSpentCents(of: snapshot)
                        keyRow("剩余", widgetMoney(abs(remaining), masked: config.privacyMask),
                               color: remaining >= 0 ? theme.income : theme.over, size: 15)
                    } else {
                        keyRow("本月已花", widgetMoney(monthExpenseCents, masked: config.privacyMask),
                               color: theme.primary, size: 15)
                    }
                    allowanceRow
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 6)

            burnLine
                .padding(.top, 8)

            MonthDayBars(snapshot: snapshot, theme: theme)
                .padding(.top, 6)

            Divider().overlay(theme.divider)
                .padding(.top, 8)

            if !snapshot.topCategories.isEmpty {
                Text("本月分类 Top \(min(3, snapshot.topCategories.count))")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(theme.secondary)
                    .padding(.top, 5)
                ForEach(Array(snapshot.topCategories.prefix(3).enumerated()), id: \.offset) { _, category in
                    categoryRow(category)
                        .padding(.top, 5)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var monthExpenseCents: Int64 { snapshot.monthExpenseCents }

    /// 日均还可花（与首页口径一致）；超支 → 红「已超支」；未设预算 → 隐藏。
    @ViewBuilder
    private var allowanceRow: some View {
        if let spendable = WidgetMath.spendableTodayCents(of: snapshot, now: today), spendable >= 0 {
            HStack(spacing: 4) {
                Text("日均还可花")
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.secondary)
                Text(widgetMoney(spendable, masked: config.privacyMask))
                    .font(widgetFont(theme, size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(theme.primary)
            }
        } else if let spendable = WidgetMath.spendableTodayCents(of: snapshot, now: today) {
            HStack(spacing: 4) {
                Text("日均要压")
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.secondary)
                Text(widgetMoney(-spendable, masked: config.privacyMask))
                    .font(widgetFont(theme, size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(theme.over)
            }
        }
    }

    /// 燃尽预估：按当前速度月底约 ¥X（超预算红色 ▲ / 预算内绿色）。
    @ViewBuilder
    private var burnLine: some View {
        if let forecast = WidgetMath.monthBurnForecast(of: snapshot, now: today, calendar: calendar) {
            let amountText = widgetMoney(forecast.forecastCents, masked: config.privacyMask)
            if let over = forecast.overBudgetCents, over > 0 {
                Text("▲ 按当前速度月底约 \(amountText) · 超预算 \(widgetMoney(over, masked: config.privacyMask))")
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(theme.over)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityLabel("按当前消费速度，月底预计支出\(amountText)，将超预算\(widgetMoney(over, masked: config.privacyMask))")
            } else {
                Text("按当前速度月底约 \(amountText) · 预算内")
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(theme.income)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityLabel("按当前消费速度，月底预计支出\(amountText)，在预算内")
            }
        }
    }

    /// 全月日柱：过去日半透、今天全彩、未来日只有淡基线（不画 0）。
    private struct MonthDayBars: View {
        let snapshot: WidgetSnapshot
        let theme: WidgetTheme

        var body: some View {
            GeometryReader { geo in
                let days = calendarDays()
                let maxCents = max(snapshot.dailyExpenseByDay.values.max() ?? 0, 1)
                HStack(alignment: .bottom, spacing: 1.5) {
                    ForEach(days, id: \.day) { day in
                        Capsule()
                            .fill(barColor(day))
                            .frame(maxWidth: .infinity)
                            .frame(height: barHeight(day, in: geo.size.height, maxCents: maxCents),
                                   alignment: .bottom)
                    }
                }
            }
            .frame(height: 38)
            .accessibilityLabel("本月每日支出柱状图")
        }

        private func calendarDays() -> [(day: Int, cents: Int64, isPast: Bool, isToday: Bool)] {
            let calendar = Calendar.current
            let today = Date()
            let count = calendar.range(of: .day, in: .month, for: today)?.count ?? 30
            let todayDay = calendar.component(.day, from: today)
            return (1...count).map { day in
                (day, snapshot.dailyExpenseByDay[day] ?? 0, day < todayDay, day == todayDay)
            }
        }

        private func barHeight(_ day: (day: Int, cents: Int64, isPast: Bool, isToday: Bool),
                               in available: CGFloat, maxCents: Int64) -> CGFloat {
            if !day.isPast && !day.isToday { return 1.5 }
            if day.cents == 0 { return 2 }
            return max(2, available * Double(day.cents) / Double(maxCents))
        }

        private func barColor(_ day: (day: Int, cents: Int64, isPast: Bool, isToday: Bool)) -> Color {
            if !day.isPast && !day.isToday { return theme.primary.opacity(0.14) }
            if day.cents == 0 { return theme.primary.opacity(0.3) }
            return day.isToday ? theme.chart : theme.chart.opacity(theme.chartDimmedOpacity)
        }
    }

    private func categoryRow(_ category: WidgetCategoryBrief) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(category.name)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(theme.primary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(widgetMoney(category.amountCents, masked: config.privacyMask))
                    .font(widgetFont(theme, size: 10.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(theme.primary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.track)
                    Capsule()
                        .fill(widgetCategoryColor(named: category.name).opacity(0.85))
                        .frame(width: max(3, geo.size.width * Double(category.amountCents) / Double(topMax)))
                }
            }
            .frame(height: 4)
        }
    }

    private func keyRow(_ title: String, _ value: String, color: Color, size: CGFloat) -> some View {
        HStack(spacing: 5) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(theme.secondary)
            Text(value)
                .font(widgetFont(theme, size: size, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}

// MARK: - 辅助

/// 分类色映射：与 App/DesignSystem/DesignTokens.swift 的 `CategoryStyle.color(named:kind:)`
/// 保持同一份映射（该文件依赖 App 层 TxnDisplay 不能整份共享；**改名/加分类时两边要同步**）。
func widgetCategoryColor(named name: String) -> Color {
    switch name {
    case "餐饮": return .orange
    case "交通": return .blue
    case "购物": return .pink
    case "娱乐": return .purple
    case "居住": return .teal
    case "医疗": return .red
    case "教育": return .indigo
    case "数码": return .cyan
    case "旅行": return .mint
    case "订阅": return .yellow
    case "人情": return .brown
    case "工资": return .green
    case "奖金": return .mint
    case "退款": return .orange
    case "投资": return .purple
    case "转账": return .blue
    default:
        let palette: [Color] = [.orange, .blue, .pink, .purple, .teal, .red,
                                .indigo, .cyan, .mint, .yellow, .brown, .green]
        let scalarSum = name.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return palette[scalarSum % palette.count]
    }
}

extension Color {
    /// 0xRRGGBB → Color（小组件主题板专用；App 层同名初始化在 Theme.swift，两份独立）。
    init(widgetHex hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}

// MARK: - 演示快照（小组件图库占位 & 设置页无数据时预览）

extension WidgetSnapshot {
    static func demo() -> WidgetSnapshot {
        WidgetSnapshot(
            monthKey: "2026-12", year: 2026, month: 12,
            monthExpenseCents: 278_893, monthNetExpenseCents: 278_893, monthIncomeCents: 1_200_000,
            monthlyBudgetCents: 800_000,
            dailyExpenseByDay: [1: 8_620, 2: 14_350, 4: 31_275, 5: 9_540, 6: 27_427, 7: 12_310],
            recentDays: {
                let keys = ["2026-11-24", "2026-11-25", "2026-11-26", "2026-11-27",
                            "2026-11-28", "2026-11-29", "2026-11-30", "2026-12-01",
                            "2026-12-02", "2026-12-03", "2026-12-04", "2026-12-05",
                            "2026-12-06", "2026-12-07"]
                let cents: [Int64] = [4_800, 18_900, 6_400, 22_300, 15_600, 3_200, 8_620,
                                      8_620, 14_350, 0, 31_275, 9_540, 27_427, 12_310]
                let incomes: [String: Int64] = ["2026-12-03": 32_000]
                return keys.map { key in
                    WidgetDayAmount(dayKey: key, expenseCents: cents[keys.firstIndex(of: key) ?? 0],
                                    incomeCents: incomes[key])
                }
            }(),
            detailDayKey: "2026-12-07",
            detailTotalCount: 4,
            detail: [
                WidgetTxnBrief(merchantName: "中国移动", categoryName: "话费充值", amountCents: 6_660, isExpense: true),
                WidgetTxnBrief(merchantName: "美团外卖", categoryName: "餐饮外卖", amountCents: 3_370, isExpense: true),
                WidgetTxnBrief(merchantName: "滴滴出行", categoryName: "交通出行", amountCents: 1_280, isExpense: true),
                WidgetTxnBrief(merchantName: "瑞幸咖啡", categoryName: "餐饮咖啡", amountCents: 1_000, isExpense: true),
            ],
            topCategories: [
                WidgetCategoryBrief(name: "餐饮食品", amountCents: 58_820),
                WidgetCategoryBrief(name: "交通出行", amountCents: 31_275),
                WidgetCategoryBrief(name: "话费充值", amountCents: 6_660),
            ],
            netExpenseMode: true,
            weekStartMonday: true,
            generatedAt: Date(),
            range: WidgetRangeBrief(title: "11月24日 - 12月15日",
                                    expenseCents: 278_893, incomeCents: 400_000, dayCount: 22,
                                    endKey: "2026-12-15"))
    }
}
