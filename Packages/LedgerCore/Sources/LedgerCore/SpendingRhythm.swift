import Foundation

// MARK: - 消费节律（收支页月历头的时间模式洞察，Arena 方案 需求一「消费发生在什么时候」）。
//
// 日历的独立价值不是"换个方式挑日期看列表"，而是时间模式：工作日 vs 周末、单日峰值。
// 口径：只看该月已过去的日子（当月到 asOf 当天为止；历史月全月）；日均含 0 消费日（真实日均）；
// 全程整数分。总支出为 0 或月份尚未开始 → nil（UI 不展示）。
// 「工作日」= 周一至周五的日历语义，不含法定节假日/调休（App 无节假日数据，UI 文案用「周一至五」如实表述）。

public struct SpendingRhythm: Equatable, Sendable {
    /// 参与统计的工作日 / 周末天数（已过去的）。
    public let weekdayDays: Int
    public let weekendDays: Int
    /// 工作日 / 周末日均支出（分，整数除法；对应天数为 0 时为 0）。
    public let weekdayAverageCents: Int64
    public let weekendAverageCents: Int64
    /// 支出最高的一天（并列取更早）及其金额。
    public let peakDay: Date?
    public let peakCents: Int64
    /// 有支出记录的天数。
    public let activeDays: Int
}

extension LedgerAggregator {

    /// - dayAggregates: `dayAggregates(inMonth:ofYear:of:)` 的结果（key = startOfDay）。
    /// - asOf: 「今天」；统计到 min(月末, asOf) 为止。
    public static func spendingRhythm(dayAggregates: [Date: DayAggregate], year: Int, month: Int,
                                      asOf: Date, calendar: Calendar = .current) -> SpendingRhythm? {
        guard let range = monthRange(year: year, month: month, calendar: calendar) else { return nil }
        let today = calendar.startOfDay(for: asOf)
        guard today >= range.start else { return nil }
        let lastDay = min(today, calendar.date(byAdding: .day, value: -1, to: range.end) ?? range.start)

        var weekdayDays = 0, weekendDays = 0, activeDays = 0
        var weekdayTotal: Int64 = 0, weekendTotal: Int64 = 0
        var peakDay: Date?
        var peakCents: Int64 = 0
        var cursor = range.start
        while cursor <= lastDay {
            let expense = dayAggregates[cursor]?.expenseCents ?? 0
            let weekday = calendar.component(.weekday, from: cursor)   // 1 = 周日, 7 = 周六
            if weekday == 1 || weekday == 7 {
                weekendDays += 1
                weekendTotal += expense
            } else {
                weekdayDays += 1
                weekdayTotal += expense
            }
            if expense > 0 {
                activeDays += 1
                if expense > peakCents {
                    peakCents = expense
                    peakDay = cursor
                }
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }
        guard weekdayTotal + weekendTotal > 0 else { return nil }
        return SpendingRhythm(weekdayDays: weekdayDays, weekendDays: weekendDays,
                              weekdayAverageCents: weekdayDays > 0 ? weekdayTotal / Int64(weekdayDays) : 0,
                              weekendAverageCents: weekendDays > 0 ? weekendTotal / Int64(weekendDays) : 0,
                              peakDay: peakDay, peakCents: peakCents, activeDays: activeDays)
    }
}
