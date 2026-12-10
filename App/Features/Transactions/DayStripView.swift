import SwiftUI
import LedgerCore

/// 横向日历账单条（竞品图「交易流水」样式）：展示月每天一列，日号在上、星期小字在下
/// （周一…周日，固定中文；T15 用户反馈：不要农历）。
/// 放在明细 List 的月头 Section 行内（与月历同组、同滚动），不用 LazyHStack——
/// 子项最多 31 个且尺寸固定，一次性构建成本可忽略；Lazy 的按需创建反而带来
/// 滚动中尺寸抖动与 VoiceOver 顺序不确定性。
struct DayStripView: View {
    @Environment(\.appTheme) private var theme
    /// 展示月份代表日期（跟随月头 ‹ ›）。
    let monthDate: Date
    /// 与月历共享的同一选中状态（单一事实源，双向同步靠它）。
    @Binding var selectedDay: Date?
    let aggregates: [Date: DayAggregate]
    let calendar: Calendar

    private var days: [Date] {
        guard let interval = calendar.dateInterval(of: .month, for: monthDate) else { return [] }
        let count = calendar.range(of: .day, in: .month, for: monthDate)?.count ?? 30
        return (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: interval.start) }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.s1) {
                    ForEach(days, id: \.self) { day in
                        cell(day)
                    }
                }
                .padding(.horizontal, DS.s2)
                .padding(.vertical, DS.s1)
            }
            .onAppear { scroll(to: targetDay, proxy: proxy) }
            .onChange(of: selectedDay) { _, _ in scroll(to: targetDay, proxy: proxy) }
            .onChange(of: monthDate) { _, _ in scroll(to: targetDay, proxy: proxy) }
        }
    }

    /// 滚动目标优先级：展示月内的选中日 → 展示月内的今天 → 展示月 1 日。
    /// 跨月切换时旧 selectedDay 不在本月，直接落回今天/1 日，避免 scrollTo 一个
    /// 不在当前内容里的 ID 静默失败。
    private var targetDay: Date? {
        if let selected = selectedDay, calendar.isDate(selected, inSameDayAsMonthAs: monthDate) {
            return selected
        }
        if let today = calendar.dateInterval(of: .day, for: Date())?.start,
           calendar.isDate(today, inSameDayAsMonthAs: monthDate) {
            return today
        }
        return days.first
    }

    private func scroll(to day: Date?, proxy: ScrollViewProxy) {
        guard let day else { return }
        withAnimation(.snappy(duration: 0.25)) {
            proxy.scrollTo(calendar.startOfDay(for: day), anchor: .center)
        }
    }

    private func cell(_ day: Date) -> some View {
        let dayStart = calendar.startOfDay(for: day)
        let isToday = calendar.isDateInToday(day)
        let isSelected = selectedDay.map { calendar.isDate($0, inSameDayAs: day) } ?? false
        let isFuture = day > Date()
        let agg = aggregates[dayStart]
        return Button {
            if isFuture {
                // 与月历一致：未来日期不可选，警告触觉 + 取消选中
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                selectedDay = nil
                return
            }
            selectedDay = isSelected ? nil : day
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            VStack(spacing: 1) {
                Text(String(calendar.component(.day, from: day)))
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? theme.palette.onBrand : .primary)
                Text(WeekdayLabel.name(for: day, calendar: calendar))
                    .font(.system(size: 9))
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                    .foregroundStyle(isSelected ? theme.palette.onBrand.opacity(0.85) : .secondary)
            }
            .frame(width: 40, height: 40)
            .background {
                if isSelected {
                    Circle().fill(theme.palette.brand)
                } else if isToday {
                    Circle().strokeBorder(theme.palette.brand, lineWidth: 1.5)
                }
            }
            .overlay(alignment: .top) {
                // 有账轻量标记（与月历圆点模式同语义：支出 expense 色 / 仅收入 income 色）
                if let agg, !isSelected {
                    Circle()
                        .fill(agg.expenseCents > 0 ? theme.palette.expense : theme.palette.income)
                        .frame(width: 4, height: 4)
                        .offset(y: -1)
                }
            }
        }
        .buttonStyle(.borderless) // List 行内按钮必须显式 borderless（默认样式整行接管点击）
        .opacity(isFuture ? 0.35 : 1)
        .accessibilityLabel(accessibilityText(day: day, aggregate: agg))
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier("txn.daystrip.\(calendar.component(.day, from: day))")
    }

    /// 「11月8日，周日，支出232元」；仅收入日不能误读成「无记录」；
    /// 未来日不可选必须有非视觉表达（透明度不够，VoiceOver 需要文字说明）。
    private func accessibilityText(day: Date, aggregate: DayAggregate?) -> String {
        var parts = "\(calendar.component(.month, from: day))月\(calendar.component(.day, from: day))日"
        parts += "，\(WeekdayLabel.name(for: day, calendar: calendar))"
        if day > Date() { return parts + "，未来，不可选" }
        guard let aggregate else { return parts + "，无记录" }
        if aggregate.expenseCents > 0 {
            parts += "，支出\(MoneyFormatter.digits(cents: aggregate.expenseCents))元"
        } else if aggregate.incomeCents > 0 {
            parts += "，收入\(MoneyFormatter.digits(cents: aggregate.incomeCents))元"
        } else {
            parts += "，无记录"
        }
        if calendar.isDateInToday(day) { parts += "，今天" }
        return parts
    }
}

extension Calendar {
    /// 同月同日判断（按本日历的日粒度，不比较时间分量）。
    func isDate(_ date1: Date, inSameDayAsMonthAs date2: Date) -> Bool {
        let a = dateComponents([.year, .month], from: date1)
        let b = dateComponents([.year, .month], from: date2)
        return a.year == b.year && a.month == b.month
    }
}
