import Foundation

/// 农历日名（初一…初十、十一…十九、二十、廿一…廿九、三十）。
///
/// 仅用 Foundation `Calendar(identifier: .chinese)`，零第三方依赖。
/// 设计取舍（有意为之，见 T3 任务书）：
/// - **不做节气**：Foundation 无官方节气 API，硬编码查表违反「不许猜 API / 零依赖」铁律；
/// - **闰月不输出「闰」前缀**：日历条小字一行放不下三字标签，民间口头对闰月日期也直呼日名
///   （「闰六初五」说成「初五」），如需区分月份上下文由调用方自行补充。
public enum LunarDayLabel {

    /// 公历日期 → 农历日名。时区跟随传入日历（避免隐式时区导致跨日误差）；
    /// 取不到农历日分量时返回 nil，不强制解包。
    public static func dayName(for date: Date, calendar: Calendar = .current) -> String? {
        var chinese = Calendar(identifier: .chinese)
        chinese.timeZone = calendar.timeZone
        guard let day = chinese.dateComponents([.day], from: date).day else { return nil }
        return dayName(dayNumber: day)
    }

    /// 农历日号（1…30）→ 日名；越界输入返回 nil。
    /// 映射表独立暴露，便于用边界字面量直接单测（不依赖日期换算）。
    public static func dayName(dayNumber: Int) -> String? {
        switch dayNumber {
        case 1...10:  return "初" + cn(dayNumber)
        case 11...19: return "十" + cn(dayNumber - 10)
        case 20:      return "二十"
        case 21...29: return "廿" + cn(dayNumber - 20)
        case 30:      return "三十"
        default:      return nil
        }
    }

    /// 一…十；越界返回空串（dayName 已先做范围判定，这里只为索引安全）。
    private static func cn(_ number: Int) -> String {
        let digits = ["一", "二", "三", "四", "五", "六", "七", "八", "九", "十"]
        guard digits.indices.contains(number - 1) else { return "" }
        return digits[number - 1]
    }
}
