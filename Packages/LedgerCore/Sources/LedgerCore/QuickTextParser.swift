import Foundation

/// 快速文字解析草稿（随手记账「快速文字」输入，Stage 37）。
/// 识别不出的字段为 nil，由上层按「字段是否被用户手改」决定是否套用；
/// 草稿本身不承诺全部字段有值。
public struct QuickTextDraft: Sendable, Equatable {
    /// nil = 没认出金额（token 可能仍被消费，不进商户）。
    public let amountCents: Int64?
    /// 命中收入词 → .income，否则 .expense。转账不在快速文字范围。
    public let type: TxnType
    /// 剩余文本（剥离日期/金额/收入词/边缘动词后）。
    public let merchant: String?
    /// 学习规则 > 分类名直说 > 内置关键词；没把握为 nil（不动分类栏）。
    public let category: String?
    /// 未提及日期即基准时间（时分秒沿用基准，只有年月日被日期词改写）。
    public let date: Date
    /// 命中的日期词原文（诊断/状态行）。
    public let dateWord: String?
    /// 命中的收入词原文（诊断/状态行）。
    public let incomeWord: String?

    public init(amountCents: Int64?, type: TxnType, merchant: String?, category: String?,
                date: Date, dateWord: String?, incomeWord: String?) {
        self.amountCents = amountCents
        self.type = type
        self.merchant = merchant
        self.category = category
        self.date = date
        self.dateWord = dateWord
        self.incomeWord = incomeWord
    }
}

/// 口语短句 → 记账草稿（「奶茶 15」「昨天霸王茶姬15」「12月3日午饭 30」）。
///
/// 解析顺序：归一化 → 日期词（数字先被日期消费）→ 收入词 → 金额 token（量词排除）→
/// 边缘动词剥离 → 剩余文本 = 商户 → 分类推断。纯 Foundation、零依赖、无网络。
///
/// 语义约定（[Engineering Decision]，见 arena-outputs/implementation-plan-2026-12-07）：
/// - 日期默认指向最近的过去（记账是事后行为）；仅显式「下周X」允许未来；
/// - 一周按周一起算（中文语境），不依赖 locale firstWeekday；
/// - 日期词只改年月日，时分秒沿用基准时间（晚上补昨天的账 → 昨天晚上）；
/// - `12.3` 是金额 ¥12.30 不是日期，`12-03` 才是日期（小数金额优先）；
/// - 金额取「最后一个非计数数字 token」（记账口语金额常在句尾），带 ¥/元/块 者优先；
/// - 裸「周X」= 最近一个已过的星期 X（今天是 X 则今天）；「这/本周X」= 本周的 X（字面义）。
/// 用 NSRegularExpression 而非 /.../ 字面量：包以 Swift 5 模式编译（Mac/Windows 双工具链）。
public enum QuickTextParser {

    // MARK: - 词表与模式

    /// 相对日期词（Alternation 最长优先：「大前天」须在「前天」前）。
    static let relativePattern = regex("(大前天|前天|昨日|昨天|今日|今天|当天)")
    static let relativeOffsets: [String: Int] = ["大前天": -3, "前天": -2, "昨日": -1, "昨天": -1,
                                                 "今日": 0, "今天": 0, "当天": 0]
    /// 2026-12-03 / 2026/12/3 / 2026.12.03。组：1=年 2=月 3=日
    static let fullDatePattern = regex(#"(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})"#)
    /// 12月3日 / 12月3号。组：1=月 2=日
    static let monthDayPattern = regex(#"(\d{1,2})月(\d{1,2})[日号]"#)
    /// (上|下|这|本)?周X / 星期X / 礼拜X。组：1=前缀(可缺) 2=星期
    static let weekdayPattern = regex(#"(上|下|这|本)?(?:周|礼拜|星期)([一二三四五六日天])"#)
    /// 12-03。组：1=月 2=日（`12.3` 不是日期——小数金额优先）
    static let shortDatePattern = regex(#"(\d{1,2})-(\d{1,2})"#)
    /// 3号 / 31日（须在 monthDay 之后扫描）。组：1=日
    static let dayOnlyPattern = regex(#"(\d{1,2})[日号]"#)
    /// 收入触发词（Alternation 最长优先：「年终奖」须在「奖金」前、「薪资」在「薪」前）。
    static let incomePattern = regex("(年终奖|薪资|薪酬|工资|奖金|红包|报销|退款|利息|收入|收款|到账|稿费|分红|薪)")
    /// 金额 token：¥ 前缀 / 千分位 / 小数（任意位，超 2 位由 MoneyParser 拒绝）/ 元块后缀。
    static let amountPattern = regex(#"(¥)?\s*(\d{1,3}(?:,\d{3})+(?:\.\d+)?|\d+(?:\.\d+)?)(\s?(?:元|块))?"#)
    /// 数字后跟这些字 = 计数/时间表达而非金额（「2人」「3杯」「8折」「15点」），消费但不作金额。
    static let counterCharacters: Set<Character> =
        ["人", "个", "只", "支", "杯", "瓶", "包", "份", "张", "次", "场", "位", "岁", "折",
         "层", "楼", "页", "章", "本", "堂", "节", "课", "台", "件", "碗", "盘", "盒", "袋",
         "套", "年", "月", "日", "号", "点"]
    /// 商户两端的口语冗余（反复剥离直到不再命中）。
    static let leadingStripWords = ["记一笔", "记个账", "记账", "花了钱", "花了", "花掉", "买了个",
                                    "买了", "买", "付了款", "付了", "支付", "付", "在", "去", "到"]
    static let trailingStripWords = ["块钱", "买的", "钱", "的", "了", "元", "块"]
    static let trimCharacters = CharacterSet(charactersIn:
        "，。、；：！？,.;:!?~～—-\"'“”‘’()（）[]【】%…·")

    /// 星期字 → 周一=1 … 周日=7。
    static let weekdayIndex: [Character: Int] = ["一": 1, "二": 2, "三": 3, "四": 4, "五": 5,
                                                 "六": 6, "日": 7, "天": 7]

    // MARK: - 入口

    /// - Parameters:
    ///   - learnedLookup: 用户商户学习规则查询（App 层基于 `LedgerStore.learnedCategory` 包装，
    ///     含 90 天新鲜度），参数为解析出的剩余文本（商户候选），优先级最高。
    ///   - expenseCategories / incomeCategories: 用户当前实际存在的分类名（「分类名直说」用），
    ///     按解析出的类型取对应一组。
    public static func parse(_ raw: String,
                             now: Date = Date(),
                             calendar: Calendar = .current,
                             learnedLookup: ((String) -> String?)? = nil,
                             expenseCategories: Set<String> = [],
                             incomeCategories: Set<String> = []) -> QuickTextDraft {
        let normalized = TextNormalizer.normalize(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else {
            return QuickTextDraft(amountCents: nil, type: .expense, merchant: nil, category: nil,
                                  date: now, dateWord: nil, incomeWord: nil)
        }
        var text = normalized

        // ---- 1. 日期词（数字先被日期消费，才轮到金额） ----
        var dateWord: String?
        var date = now
        for pass in makeDatePasses(now: now, calendar: calendar) {
            guard dateWord == nil else { break }
            guard let m = pass.pattern.firstMatch(in: text,
                                                  range: NSRange(text.startIndex..., in: text)) else { continue }
            let matched = Self.stringRange(m, at: 0, in: text)
            let word = String(text[matched])
            if let resolved = pass.resolve(text, m) {
                date = resolved
                dateWord = word
                text = remove(matched, from: text)
            } else if pass.consumesOnFailure {
                // 结构性词（含 月/日/号/周 等汉字）分量非法 = 乱数垃圾，消费掉免得混进商户；
                // 裸数字形式（12-03）不消费——它更像被打断的金额。
                text = remove(matched, from: text)
            }
        }

        // ---- 2. 收入词 ----
        var incomeWord: String?
        var type: TxnType = .expense
        if let m = incomePattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) {
            let matched = Self.stringRange(m, at: 0, in: text)
            incomeWord = String(text[matched])
            type = .income
            text = remove(matched, from: text)
        }

        // ---- 3. 金额 token：带 ¥/元/块 者优先，同级取最右；计数 token 消费但不作金额 ----
        struct Candidate { let text: String; let range: Range<String.Index>; let marker: Bool }
        var consumed: [Range<String.Index>] = []
        var usable: [Candidate] = []
        amountPattern.enumerateMatches(in: text, range: NSRange(text.startIndex..., in: text)) { m, _, _ in
            guard let m else { return }
            let range = Self.stringRange(m, at: 0, in: text)
            let token = String(text[range])
            let marker = Self.group(m, at: 1, in: text) != nil || Self.group(m, at: 3, in: text) != nil
            var end = range.upperBound
            var isCounter = false
            if end < text.endIndex, counterCharacters.contains(text[end]) {
                // 计数表达（「2人」「8折」）：连量词一起消费，残字不进商户
                isCounter = true
                end = text.index(after: end)
            }
            consumed.append(range.lowerBound..<end)
            if !isCounter {
                usable.append(Candidate(text: token, range: range, marker: marker))
            }
        }
        var amountCents: Int64?
        if let winner = usable.max(by: {
            if $0.marker != $1.marker { return !$0.marker }   // marker 优先
            return $0.range.lowerBound < $1.range.lowerBound  // 同级取最右
        }) {
            amountCents = MoneyParser.parse(winner.text)   // 非法形态（3 位小数/超上限）→ nil
        }
        for range in consumed.sorted(by: { $0.lowerBound > $1.lowerBound }) {
            text = remove(range, from: text)
        }

        // ---- 4. 剩余文本 = 商户（两端口语冗余反复剥离） ----
        var leftover = leftoverMerchant(from: text)

        // ---- 5. 分类：学习规则 > 分类名直说 > 内置关键词 ----
        var category: String?
        let cleanLearned = leftover.flatMap { learnedLookup?($0) }
            .flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty ? nil : $0 }
        if let cleanLearned {
            category = cleanLearned
        } else if let spoken = leftover,
                  type == .income ? incomeCategories.contains(spoken) : expenseCategories.contains(spoken) {
            // 整句剩余就是分类名（「餐饮 30」）：以它为准，商户留空
            category = spoken
            leftover = nil
        } else {
            let recommended = CategoryRecommender.recommend(type: type, merchant: leftover,
                                                            contextText: normalized, learnedCategory: nil)
            category = recommended == "其他" ? nil : recommended
        }

        return QuickTextDraft(amountCents: amountCents, type: type, merchant: leftover,
                              category: category, date: date, dateWord: dateWord,
                              incomeWord: incomeWord)
    }

    // MARK: - 日期各模式

    struct DatePass {
        let pattern: NSRegularExpression
        /// 命中但分量非法时是否仍消费（含汉字的垃圾如「13月40日」→ 丢弃；裸数字「15-20」→ 保留）。
        let consumesOnFailure: Bool
        let resolve: (_ text: String, _ match: NSTextCheckingResult) -> Date?
    }

    static func makeDatePasses(now: Date, calendar: Calendar) -> [DatePass] {
        [
            DatePass(pattern: relativePattern, consumesOnFailure: false) { text, m in
                guard let word = group(m, at: 0, in: text),
                      let offset = relativeOffsets[String(word)] else { return nil }
                return calendar.date(byAdding: .day, value: offset, to: now)
            },
            DatePass(pattern: fullDatePattern, consumesOnFailure: true) { text, m in
                guard let year = int(m, 1, text), let month = int(m, 2, text),
                      let day = int(m, 3, text) else { return nil }
                return absoluteDate(year: year, month: month, day: day, now: now, calendar: calendar)
            },
            DatePass(pattern: monthDayPattern, consumesOnFailure: true) { text, m in
                guard let month = int(m, 1, text), let day = int(m, 2, text) else { return nil }
                return monthDayDate(month: month, day: day, now: now, calendar: calendar)
            },
            DatePass(pattern: weekdayPattern, consumesOnFailure: false) { text, m in
                let prefix = group(m, at: 1, in: text).map(String.init)
                guard let char = group(m, at: 2, in: text),
                      let index = char.first.flatMap({ weekdayIndex[$0] }) else { return nil }
                return weekdayDate(prefix: prefix, index: index, now: now, calendar: calendar)
            },
            DatePass(pattern: shortDatePattern, consumesOnFailure: false) { text, m in
                guard let month = int(m, 1, text), let day = int(m, 2, text) else { return nil }
                return monthDayDate(month: month, day: day, now: now, calendar: calendar)
            },
            DatePass(pattern: dayOnlyPattern, consumesOnFailure: true) { text, m in
                guard let day = int(m, 1, text) else { return nil }
                return dayOnlyDate(day: day, now: now, calendar: calendar)
            },
        ]
    }

    /// 显式年月日：年份 ≥ 2010（单号垃圾防护，与 PaymentTimeExtractor 同规），不得晚于当前时间 + 10 分钟。
    static func absoluteDate(year: Int, month: Int, day: Int,
                             now: Date, calendar: Calendar) -> Date? {
        guard year >= 2010,
              let candidate = buildMonthDay(year: year, month: month, day: day, calendar: calendar),
              candidate.timeIntervalSince(now) <= 600 else { return nil }
        return withClock(of: candidate, now: now, calendar: calendar)
    }

    /// 月日（无年份）：今年优先，未来回退去年（去年 12 月的账 1 月补记同理）。
    static func monthDayDate(month: Int, day: Int, now: Date, calendar: Calendar) -> Date? {
        let thisYear = calendar.component(.year, from: now)
        for year in [thisYear, thisYear - 1] {
            guard let candidate = buildMonthDay(year: year, month: month, day: day, calendar: calendar),
                  candidate <= now else { continue }
            return withClock(of: candidate, now: now, calendar: calendar)
        }
        return nil
    }

    static func buildMonthDay(year: Int, month: Int, day: Int, calendar: Calendar) -> Date? {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        guard let date = calendar.date(from: comps),
              calendar.component(.month, from: date) == month,
              calendar.component(.day, from: date) == day else { return nil }
        return date
    }

    /// 「N号/日」：本月 ≤ 今天取本月，否则逐月回退找最近的过去 N 日（最多回溯 24 个月）。
    static func dayOnlyDate(day: Int, now: Date, calendar: Calendar) -> Date? {
        let today = calendar.startOfDay(for: now)
        for monthsBack in 0...24 {
            guard let anchor = calendar.date(byAdding: .month, value: -monthsBack, to: today),
                  let candidate = buildMonthDay(year: calendar.component(.year, from: anchor),
                                                month: calendar.component(.month, from: anchor),
                                                day: day, calendar: calendar),
                  candidate <= now else { continue }
            return withClock(of: candidate, now: now, calendar: calendar)
        }
        return nil
    }

    /// 星期词：周一为一週之首；裸 X = 最近已过的 X（今天是 X 则今天）；上 X −7 天；下 X +7 天（唯一允许未来）。
    static func weekdayDate(prefix: String?, index: Int, now: Date, calendar: Calendar) -> Date {
        let weekday = calendar.component(.weekday, from: now)   // 1=周日 … 7=周六
        let daysSinceMonday = (weekday + 5) % 7                 // 周一=0 … 周日=6
        let today = calendar.startOfDay(for: now)
        let monday = calendar.date(byAdding: .day, value: -daysSinceMonday, to: today) ?? today
        let thisWeek = calendar.date(byAdding: .day, value: index - 1, to: monday) ?? today
        let target: Date
        switch prefix {
        case "下":
            target = calendar.date(byAdding: .day, value: 7, to: thisWeek) ?? thisWeek
        case "上":
            target = calendar.date(byAdding: .day, value: -7, to: thisWeek) ?? thisWeek
        case "这", "本":
            target = thisWeek
        default:
            target = thisWeek <= now
                ? thisWeek
                : (calendar.date(byAdding: .day, value: -7, to: thisWeek) ?? thisWeek)
        }
        let offset = calendar.dateComponents([.day],
                                             from: today,
                                             to: calendar.startOfDay(for: target)).day ?? 0
        return calendar.date(byAdding: .day, value: offset, to: now) ?? now
    }

    /// 只换年月日，时分秒沿用基准时间。
    static func withClock(of day: Date, now: Date, calendar: Calendar) -> Date {
        var comps = calendar.dateComponents([.year, .month, .day], from: day)
        let clock = calendar.dateComponents([.hour, .minute, .second], from: now)
        comps.hour = clock.hour
        comps.minute = clock.minute
        comps.second = clock.second
        return calendar.date(from: comps) ?? day
    }

    // MARK: - 商户剥离

    /// 两端口语冗余反复剥离 + 首尾标点空白修剪（每轮剥离后重新修剪，
    /// 处理「花了 30 买咖啡」这类剥离后露出空格/冗余的形态）。
    static func leftoverMerchant(from text: String) -> String? {
        var leftover = text
        var changed = true
        while changed {
            changed = false
            leftover = leftover
                .trimmingCharacters(in: trimCharacters)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            for word in leadingStripWords where leftover.hasPrefix(word) {
                leftover.removeFirst(word.count)
                changed = true
            }
            for word in trailingStripWords where leftover.hasSuffix(word) {
                leftover.removeLast(word.count)
                changed = true
            }
        }
        let collapsed = leftover
            .trimmingCharacters(in: trimCharacters)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0 == " " || $0 == "\t" })
            .joined(separator: " ")
        return collapsed.isEmpty ? nil : collapsed
    }

    // MARK: - 小工具

    static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern)
    }

    /// 第 index 组对应的 String 索引范围（匹配基于同一文本实例，索引必然有效）。
    static func stringRange(_ match: NSTextCheckingResult, at index: Int, in text: String) -> Range<String.Index> {
        Range(match.range(at: index), in: text)!
    }

    /// 第 index 捕获组（1 起）；组未参与匹配（可选组）返回 nil。
    static func group(_ match: NSTextCheckingResult, at index: Int, in text: String) -> Substring? {
        guard index < match.numberOfRanges,
              let range = Range(match.range(at: index), in: text) else { return nil }
        return text[range]
    }

    static func int(_ match: NSTextCheckingResult, _ index: Int, _ text: String) -> Int? {
        group(match, at: index, in: text).flatMap { Int($0) }
    }

    /// 从文本中切除一段（返回新串）。
    static func remove(_ range: Range<String.Index>, from text: String) -> String {
        String(text[text.startIndex..<range.lowerBound]) + String(text[range.upperBound...])
    }
}
