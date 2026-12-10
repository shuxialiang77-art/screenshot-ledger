import Foundation

/// 心情打卡（T6 竞品图「每天打卡 · 整月情绪一目了然」）：与钱无关的按日事实记录，
/// 禁止挂到 Transaction 上（心情不是交易）。5 档固定；中文名与 SF Symbol 名在此定义，
/// 颜色映射属 UI，放 App 层（铁律：不自建品牌色，用系统语义色）。
public enum MoodType: String, Codable, CaseIterable, Sendable {
    case happy
    case calm
    case tired
    case irritable
    case sad

    public var label: String {
        switch self {
        case .happy: return "开心"
        case .calm: return "平静"
        case .tired: return "疲惫"
        case .irritable: return "烦躁"
        case .sad: return "难过"
        }
    }

    /// SF Symbol 名（face.smiling / cloud / moon.zzz / flame / cloud.rain 均为长期存在的基础符号）。
    public var symbolName: String {
        switch self {
        case .happy: return "face.smiling"
        case .calm: return "cloud"
        case .tired: return "moon.zzz"
        case .irritable: return "flame"
        case .sad: return "cloud.rain"
        }
    }

    /// 未知 raw（旧备份 / 脏数据）→ nil，由调用方决定丢弃。
    public static func parse(_ raw: String) -> MoodType? {
        MoodType(rawValue: raw)
    }
}

/// dayKey "yyyy-MM-dd" 的严格构造 / 解析（纯 Foundation，无 DateFormatter 隐式时区）。
///
/// 规则（T6 任务书 + Arena 方案 §四.1）：
/// - 构造必须先验证真实日历日期：2 月 30 日返回 nil，**绝不滚动**成 3 月日期；
/// - 解析只接受 10 字符的 `yyyy-MM-dd`（含补零），其余一律 nil；
/// - key(for:) 用传入 Calendar 的分量（时区跟随日历），避免 UTC 偏移跨日。
public enum MoodDayKey {

    public static let supportedYearRange = 1970...9999

    /// 按给定日历（含时区）取日期的 dayKey。
    /// [Engineering Decision] 分量提取固定公历（仅继承传入日历的时区）：dayKey 的 "yyyy-MM-dd"
    /// 约定公历日期，设备设为佛历/日本历时 Calendar.current 的 year/month/day 语义会漂移；
    /// firstWeekday 等排版属性仍由调用方日历决定（年视图网格）。
    public static func key(for date: Date, calendar: Calendar) -> String? {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let comps = gregorian.dateComponents([.year, .month, .day], from: date)
        guard let year = comps.year, let month = comps.month, let day = comps.day else { return nil }
        return make(year: year, month: month, day: day, calendar: gregorian)
    }

    /// 三分量 → 规范 dayKey；非法日期（如 2 月 30 日）与超范围年份返回 nil。
    public static func make(year: Int, month: Int, day: Int, calendar: Calendar) -> String? {
        guard supportedYearRange.contains(year), (1...12).contains(month) else { return nil }
        guard let anchor = calendar.date(from: DateComponents(year: year, month: month, day: day)) else {
            return nil
        }
        // 回读比对：Calendar 对越界分量会滚动（2/30 → 3/1），滚动即非法。
        let resolved = calendar.dateComponents([.year, .month, .day], from: anchor)
        guard resolved.year == year, resolved.month == month, resolved.day == day else { return nil }
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// "yyyy-MM-dd" → (年, 月, 日)；格式不符或日期非法返回 nil。
    public static func parse(_ key: String) -> (year: Int, month: Int, day: Int)? {
        let chars = Array(key)
        guard chars.count == 10,
              chars[4] == "-", chars[7] == "-",
              (0...3).allSatisfy({ chars[$0].isNumber && chars[$0].isASCII }),
              (5...6).allSatisfy({ chars[$0].isNumber && chars[$0].isASCII }),
              (8...9).allSatisfy({ chars[$0].isNumber && chars[$0].isASCII }) else { return nil }
        let year = Int(key.prefix(4)) ?? 0
        let month = Int(key.dropFirst(5).prefix(2)) ?? 0
        let day = Int(key.suffix(2)) ?? 0
        guard supportedYearRange.contains(year) else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC") ?? .current
        guard make(year: year, month: month, day: day, calendar: cal) != nil else { return nil }
        return (year, month, day)
    }
}

/// 年视图的输入行（App 层从 MoodRecord 映射而来；纯值类型便于单测）。
public struct MoodEntry: Equatable, Sendable {
    public let dayKey: String
    public let mood: MoodType

    public init(dayKey: String, mood: MoodType) {
        self.dayKey = dayKey
        self.mood = mood
    }
}

/// 年视图的日格：日号 + 规范 dayKey + 已打卡心情（nil = 空格）。
public struct MoodDayCell: Equatable, Sendable {
    public let day: Int
    public let dayKey: String
    public let mood: MoodType?
}

/// 单月网格：首日星期偏移按传入 Calendar.firstWeekday 计算，days 只含真实日。
public struct MoodMonthGrid: Equatable, Sendable {
    public let year: Int
    public let month: Int
    /// 月首空格数（首日星期相对 firstWeekday 的偏移，0-6）。
    public let leadingBlanks: Int
    public let days: [MoodDayCell]
}

/// 整年 12 个月网格构建（统计页「心情记录 · YYYY年」的数据源）。
///
/// 输入容忍度（确定性规则，均有单测锚定）：
/// - dayKey 解析失败 / 非法日期 → **丢弃该条**（不报错不滚动）；
/// - 不属于目标年份 → 丢弃；
/// - 同一 dayKey 重复出现 → **最后一条胜出**（与 MoodStore 覆盖语义一致）；
/// - 未来日期正常展示（打卡只发生在过去/今天，但渲染不应歧视数据）。
public enum MoodCalendarGrid {

    /// 构建整年 12 个月（1…12 顺序）。年份超支持范围或传入非公历日历返回 nil
    /// （月长/星期偏移的公历语义只在 gregorian 下成立；firstWeekday/时区仍可自定义）。
    public static func months(inYear year: Int,
                              calendar: Calendar,
                              entries: [MoodEntry]) -> [MoodMonthGrid]? {
        guard MoodDayKey.supportedYearRange.contains(year) else { return nil }
        guard calendar.identifier == .gregorian else { return nil }
        // 去重：后者胜出（与打卡覆盖语义一致）。
        var byKey: [String: MoodType] = [:]
        for entry in entries {
            guard let parts = MoodDayKey.parse(entry.dayKey), parts.year == year else { continue }
            byKey[entry.dayKey] = entry.mood
        }

        var result: [MoodMonthGrid] = []
        for month in 1...12 {
            guard let firstOfMonth = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
                  let dayCount = calendar.range(of: .day, in: .month, for: firstOfMonth)?.count else { return nil }
            let weekdayOfFirst = calendar.component(.weekday, from: firstOfMonth)
            let leadingBlanks = (weekdayOfFirst - calendar.firstWeekday + 7) % 7
            let days = (1...dayCount).map { day -> MoodDayCell in
                let key = String(format: "%04d-%02d-%02d", year, month, day)
                return MoodDayCell(day: day, dayKey: key, mood: byKey[key])
            }
            result.append(MoodMonthGrid(year: year, month: month,
                                        leadingBlanks: leadingBlanks, days: days))
        }
        return result
    }
}
