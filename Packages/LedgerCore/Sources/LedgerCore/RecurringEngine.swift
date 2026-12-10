import Foundation

/// 定期账单周期（Stage 17「定期账单」）：会员订阅、房租等固定周期支出的规则计算。
/// 纯 Foundation，日期一律按给定 Calendar 的时区做自然日语义，不参与任何浮点运算。
public enum BillFrequency: String, Codable, CaseIterable, Sendable {
    case weekly
    case monthly
    case yearly
}

/// 周期规则。weekly 用 weekday（Calendar.weekday 口径：1=周日…7=周六）；
/// monthly 用 dayOfMonth（1…31，小月钳制到月末，原始 day 永不丢失）；
/// yearly 用 month + dayOfMonth（平年 2月29日 → 2月28日）。
public struct RecurringRule: Equatable, Sendable, Codable {
    public let frequency: BillFrequency
    public let weekday: Int?
    public let dayOfMonth: Int?
    public let month: Int?

    public init(frequency: BillFrequency, weekday: Int? = nil, dayOfMonth: Int? = nil, month: Int? = nil) {
        self.frequency = frequency
        switch frequency {
        case .weekly:
            self.weekday = min(max(weekday ?? 1, 1), 7)
            self.dayOfMonth = nil
            self.month = nil
        case .monthly:
            self.weekday = nil
            self.dayOfMonth = min(max(dayOfMonth ?? 1, 1), 31)
            self.month = nil
        case .yearly:
            self.weekday = nil
            self.dayOfMonth = min(max(dayOfMonth ?? 1, 1), 31)
            self.month = min(max(month ?? 1, 1), 12)
        }
    }

    public static func weekly(_ weekday: Int) -> RecurringRule {
        RecurringRule(frequency: .weekly, weekday: weekday)
    }
    public static func monthly(_ day: Int) -> RecurringRule {
        RecurringRule(frequency: .monthly, dayOfMonth: day)
    }
    public static func yearly(month: Int, day: Int) -> RecurringRule {
        RecurringRule(frequency: .yearly, dayOfMonth: day, month: month)
    }
}

public enum RecurringEngine {

    /// 自然日 key（"2026-10-22"）：幂等与跳过标记的唯一依据，与时刻无关。
    public static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// 窗口 [from, to] 内（含两端，按自然日比较）的所有发生日，升序。
    /// 发生日只携带年月日语义（时刻为零点）。
    public static func occurrences(rule: RecurringRule, from: Date, to: Date,
                                   calendar: Calendar = .current) -> [Date] {
        let start = calendar.startOfDay(for: from)
        let end = calendar.startOfDay(for: to)
        guard start <= end else { return [] }
        switch rule.frequency {
        case .weekly:
            return weeklyOccurrences(rule: rule, from: start, to: end, calendar: calendar)
        case .monthly:
            let startYear = calendar.component(.year, from: start)
            let startMonth = calendar.component(.month, from: start)
            let endYear = calendar.component(.year, from: end)
            let endMonth = calendar.component(.month, from: end)
            var result: [Date] = []
            var year = startYear
            var month = startMonth
            while year < endYear || (year == endYear && month <= endMonth) {
                if let date = clampedDate(year: year, month: month, day: rule.dayOfMonth ?? 1,
                                          calendar: calendar),
                   date >= start, date <= end {
                    result.append(date)
                }
                if month == 12 { year += 1; month = 1 } else { month += 1 }
            }
            return result
        case .yearly:
            let targetMonth = rule.month ?? 1
            let startYear = calendar.component(.year, from: start)
            let endYear = calendar.component(.year, from: end)
            var result: [Date] = []
            for year in startYear...max(startYear, endYear) {
                if let date = clampedDate(year: year, month: targetMonth, day: rule.dayOfMonth ?? 1,
                                          calendar: calendar),
                   date >= start, date <= end {
                    result.append(date)
                }
            }
            return result
        }
    }

    /// onOrAfter 当天（含）起的第一个发生日。
    public static func nextOccurrence(rule: RecurringRule, onOrAfter: Date,
                                      calendar: Calendar = .current) -> Date? {
        let start = calendar.startOfDay(for: onOrAfter)
        switch rule.frequency {
        case .weekly:
            let target = rule.weekday ?? 1
            let current = calendar.component(.weekday, from: start)
            let offset = (target - current + 7) % 7
            return calendar.date(byAdding: .day, value: offset, to: start)
        case .monthly, .yearly:
            // 两年窗口必含一个候选（钳制保证每月/每年都有发生日）；31 年上限只是防御。
            let limit = calendar.date(byAdding: .year, value: 31, to: start) ?? start
            var windowStart = start
            while windowStart < limit {
                let rawEnd = calendar.date(byAdding: .year, value: 2, to: windowStart) ?? limit
                let windowEnd = min(rawEnd, limit)
                if let first = occurrences(rule: rule, from: windowStart, to: windowEnd,
                                           calendar: calendar).first {
                    return first
                }
                windowStart = calendar.date(byAdding: .day, value: 1, to: windowEnd) ?? limit
            }
            return nil
        }
    }

    // MARK: - 实现

    private static func weeklyOccurrences(rule: RecurringRule, from: Date, to: Date,
                                          calendar: Calendar) -> [Date] {
        let target = rule.weekday ?? 1
        let current = calendar.component(.weekday, from: from)
        let offset = (target - current + 7) % 7
        var result: [Date] = []
        var cursor = calendar.date(byAdding: .day, value: offset, to: from) ?? to
        while cursor <= to {
            result.append(cursor)
            guard let next = calendar.date(byAdding: .day, value: 7, to: cursor), next > cursor else { break }
            cursor = next
        }
        return result
    }

    /// 该年该月内被钳制后的日期（31 日 → 小月月末；2月29日 → 平年28日）。
    private static func clampedDate(year: Int, month: Int, day: Int, calendar: Calendar) -> Date? {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = min(day, daysInMonth(year: year, month: month, calendar: calendar))
        return calendar.date(from: components)
    }

    public static func daysInMonth(year: Int, month: Int, calendar: Calendar = .current) -> Int {
        var components = DateComponents()
        components.year = year
        components.month = month
        guard let base = calendar.date(from: components),
              let interval = calendar.dateInterval(of: .month, for: base)
        else { return 30 }
        return calendar.range(of: .day, in: .month, for: interval.start)?.count ?? 30
    }
}
