import Foundation

/// 星期标签（周日、周一…周六），固定中文输出，不随设备语言/地区变化。
///
/// 日期条小字用（替代原农历日名，T15 用户反馈：不要阴历，要星期）。
/// 星期分量跟随传入日历的时区计算（与日期条、按天分组的口径一致，避免临近午夜串日）。
public enum WeekdayLabel {

    /// `Calendar.weekday`：1 = 周日，2 = 周一，……，7 = 周六。
    private static let names = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]

    /// 日期 → 「周日」…「周六」。时区跟随传入日历。
    public static func name(for date: Date, calendar: Calendar = .current) -> String {
        name(weekdayNumber: calendar.component(.weekday, from: date))
    }

    /// 星期号（1…7）→ 标签；越界输入返回空串（防御性：calendar.component 不会越界）。
    /// 下标映射独立暴露，便于用字面量直接单测（不依赖日期换算）。
    public static func name(weekdayNumber: Int) -> String {
        guard names.indices.contains(weekdayNumber - 1) else { return "" }
        return names[weekdayNumber - 1]
    }
}
