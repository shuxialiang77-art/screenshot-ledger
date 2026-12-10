import Foundation

/// 支付时间候选：从 OCR 块中识别出的付款/交易时间。
public struct PaymentTimeCandidate: Sendable, Hashable {
    public let date: Date
    /// 0...1，来源可靠度 × Vision 置信度，仅供上层展示参考。
    public let confidence: Double
    /// 命中来源（诊断）：inline / standalone / dateOnly / column 系列。
    public let source: String
}

/// 支付时间提取（宁缺勿错：取不到返回 nil，上层回退当前时间）。
///
/// 真实账单页版式（微信/支付宝 2026）：
/// - 同行锚定：「支付时间 2026-09-19 14:32」（支付成功页）；
/// - 两列布局：「交易时间」标签块 + 同行右侧值块（账单详情页，与商户提取共用布局假设）；
/// - OCR 拆行：日期「2026-09-19」与时间「14:32:05」被切成两块 → 相邻拼接；
/// - 无年份：「9月19日 14:32」（账单列表行）→ 按当前年推断，推断结果落在未来则回退一年
///   （去年 12 月的截图在 1 月补记）；结果在日期选择器里可见可改。
/// 防御：显式年份 < 2010 视为单号等垃圾文本；日期分量做日历校验（2月30日之类滚转拒绝）；
/// 任何解析结果不得晚于当前时间 + 10 分钟（平台与设备时钟差容忍）。
/// 用 NSRegularExpression 而非 /.../ 字面量：包以 Swift 5 模式编译（Mac/Windows 双工具链），
/// 裸斜杠正则在该模式下需要额外编译开关。
public enum PaymentTimeExtractor {

    static let anchors = ["支付时间", "付款时间", "交易时间", "创建时间", "完成时间",
                          "成交时间", "退款时间", "转账时间", "到账时间", "扣款时间"]
    /// 支付平台与手机时钟的可能偏差。
    static let futureTolerance: TimeInterval = 600

    /// 2026-09-19 14:32[:05] / 2026/9/19 / 2026.09.19 / 2026年9月19日
    /// 组：1=年 2=月 3=日 4=时 5=分 6=秒(可选)
    static let fullPattern = regex(#"(\d{4})[年./-](\d{1,2})[月./-](\d{1,2})日?\s*(\d{1,2}):(\d{2})(?::(\d{2}))?"#)
    /// 无年份：9月19日 14:32[:05]。组：1=月 2=日 3=时 4=分 5=秒(可选)
    static let noYearPattern = regex(#"(\d{1,2})月(\d{1,2})日\s*(\d{1,2}):(\d{2})(?::(\d{2}))?"#)
    /// 组：1=年 2=月 3=日
    static let dateOnlyPattern = regex(#"(\d{4})[年./-](\d{1,2})[月./-](\d{1,2})日?"#)
    /// 纯时间块（拆行拼接用）。组：1=时 2=分 3=秒(可选)
    static let timeOnlyPattern = regex(#"(\d{1,2}):(\d{2})(?::(\d{2}))?"#)

    private static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern)
    }

    /// 时间三元组（秒可缺省）。
    private typealias TimeParts = (hour: Int, minute: Int, second: Int?)

    public static func extract(blocks: [OCRBlock],
                               now: Date = Date(),
                               timeZone: TimeZone = .current) -> PaymentTimeCandidate? {
        let normalized = OCRBlock.sortedTopDown(blocks).map {
            OCRBlock(text: TextNormalizer.normalize($0.text), rect: $0.rect, confidence: $0.confidence)
        }
        guard !normalized.isEmpty else { return nil }
        let median = OCRBlock.medianLineHeight(of: normalized)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        struct Hit {
            let date: Date
            let confidence: Double
            let source: String
            let index: Int
        }
        var hits: [Hit] = []

        func matchOf(_ regex: NSRegularExpression, _ text: String) -> NSTextCheckingResult? {
            regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
        }
        func int(_ text: String, _ m: NSTextCheckingResult, _ i: Int) -> Int? {
            Self.group(i, of: m, in: text).flatMap { Int($0) }
        }
        func fullDate(_ text: String, _ m: NSTextCheckingResult) -> Date? {
            Self.assemble(year: int(text, m, 1), month: int(text, m, 2), day: int(text, m, 3),
                          hour: int(text, m, 4), minute: int(text, m, 5), second: int(text, m, 6),
                          now: now, calendar: calendar)
        }
        func noYearDate(_ text: String, _ m: NSTextCheckingResult) -> Date? {
            Self.assemble(year: nil, month: int(text, m, 1), day: int(text, m, 2),
                          hour: int(text, m, 3), minute: int(text, m, 4), second: int(text, m, 5),
                          now: now, calendar: calendar)
        }
        /// 时间缺省按 12:00（未知时刻取日中）；带配对时间时并入。
        func dateOnlyDate(_ text: String, _ m: NSTextCheckingResult, time: TimeParts?) -> Date? {
            Self.assemble(year: int(text, m, 1), month: int(text, m, 2), day: int(text, m, 3),
                          hour: time?.hour, minute: time?.minute, second: time?.second,
                          now: now, calendar: calendar)
        }
        func timeParts(_ text: String, _ m: NSTextCheckingResult) -> TimeParts? {
            guard let hour = int(text, m, 1), let minute = int(text, m, 2) else { return nil }
            return (hour, minute, int(text, m, 3))
        }
        func anchored(_ text: String) -> Bool {
            anchors.contains { text.contains($0) }
        }
        func add(_ date: Date, _ base: Double, _ source: String, _ index: Int, _ block: OCRBlock) {
            let confidence = min(1, base * (0.85 + 0.15 * block.confidence))
            hits.append(Hit(date: date, confidence: confidence, source: source, index: index))
        }

        // ---- Pass 1：块内完整「日期 + 时间」 ----
        var hasComplete = Array(repeating: false, count: normalized.count)
        for (index, block) in normalized.enumerated() {
            let isAnchored = anchored(block.text)
            if let m = matchOf(fullPattern, block.text), let date = fullDate(block.text, m) {
                hasComplete[index] = true
                add(date, isAnchored ? 0.90 : 0.75, isAnchored ? "inline" : "standalone", index, block)
            } else if let m = matchOf(noYearPattern, block.text), let date = noYearDate(block.text, m) {
                hasComplete[index] = true
                add(date, isAnchored ? 0.80 : 0.65,
                    isAnchored ? "inlineNoYear" : "standaloneNoYear", index, block)
            }
        }

        // ---- Pass 2：只有日期的块，与下一块（≤2 行高）的纯时间块拼接 ----
        for (index, block) in normalized.enumerated() where !hasComplete[index] {
            guard let m = matchOf(dateOnlyPattern, block.text) else { continue }
            let paired = pairedTime(of: normalized, after: index, within: median * 2)
            let time = paired.flatMap { timeParts($0.text, $0.match) }
            let date = dateOnlyDate(block.text, m, time: time) ?? dateOnlyDate(block.text, m, time: nil)
            guard let date else { continue }
            let isAnchored = anchored(block.text)
            add(date, (isAnchored ? 0.70 : 0.55) + (time != nil ? 0.10 : 0),
                time != nil ? (isAnchored ? "inlinePaired" : "paired") : "dateOnly", index, block)
        }

        // ---- Pass 3：锚点标签块自身无日期 → 两列右值，其次下一行（账单详情页布局）----
        for (index, block) in normalized.enumerated() {
            guard !hasComplete[index], anchored(block.text),
                  matchOf(dateOnlyPattern, block.text) == nil else { continue }
            let value: OCRBlock?
            if let right = MerchantExtractor.rightNeighbor(of: block, in: normalized, median: median) {
                value = right
            } else if index + 1 < normalized.count,
                      abs(normalized[index + 1].rect.centerY - block.rect.centerY) <= median * 1.8 {
                value = normalized[index + 1]
            } else {
                value = nil
            }
            guard let value, let vIndex = normalized.firstIndex(of: value) else { continue }
            if let m = matchOf(fullPattern, value.text), let date = fullDate(value.text, m) {
                add(date, 0.85, "column", vIndex, value)
            } else if let m = matchOf(noYearPattern, value.text), let date = noYearDate(value.text, m) {
                add(date, 0.80, "columnNoYear", vIndex, value)
            } else if let m = matchOf(dateOnlyPattern, value.text) {
                let paired = pairedTime(of: normalized, after: vIndex, within: median * 1.8)
                let time = paired.flatMap { timeParts($0.text, $0.match) }
                if let date = dateOnlyDate(value.text, m, time: time)
                                ?? dateOnlyDate(value.text, m, time: nil) {
                    add(date, 0.70 + (time != nil ? 0.10 : 0),
                        time != nil ? "columnPaired" : "columnDateOnly", vIndex, value)
                }
            }
        }

        let best = hits.max(by: {
            $0.confidence != $1.confidence ? $0.confidence < $1.confidence : $0.index > $1.index
        })
        guard let best else { return nil }
        return PaymentTimeCandidate(date: best.date,
                                    confidence: best.confidence,
                                    source: best.source)
    }

    // MARK: - 正则辅助

    /// 第 index 捕获组（1 起）；组未参与匹配（可选组）返回 nil。
    static func group(_ index: Int, of match: NSTextCheckingResult, in text: String) -> Substring? {
        guard index < match.numberOfRanges, let range = Range(match.range(at: index), in: text) else {
            return nil
        }
        return text[range]
    }

    /// index 的下一块在 distance 行高内且含纯时间 → 返回（块文本, 匹配）；否则 nil。
    static func pairedTime(of blocks: [OCRBlock], after index: Int, within distance: Double)
        -> (text: String, match: NSTextCheckingResult)? {
        let next = index + 1
        guard next < blocks.count else { return nil }
        guard abs(blocks[next].rect.centerY - blocks[index].rect.centerY) <= distance else { return nil }
        let text = blocks[next].text
        guard let match = timeOnlyPattern.firstMatch(in: text,
                                                     range: NSRange(text.startIndex..., in: text)) else {
            return nil
        }
        return (text, match)
    }

    /// 分量校验 + 构造 Date。显式年份 < 2010 拒绝（单号垃圾）；结果晚于 now + 容忍时拒绝；
    /// 无年份按 now 所在年推断、落在未来回退一年。时间缺省按 12:00（未知时刻取日中）。
    static func assemble(year: Int?, month: Int?, day: Int?, hour: Int?, minute: Int?, second: Int?,
                         now: Date, calendar: Calendar) -> Date? {
        guard let month, let day else { return nil }
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        if let hour { guard (0...23).contains(hour) else { return nil } }
        if let minute { guard (0...59).contains(minute) else { return nil } }
        if let second { guard (0...59).contains(second) else { return nil } }
        let currentYear = calendar.component(.year, from: now)
        var comps = DateComponents()
        comps.month = month
        comps.day = day
        comps.hour = hour ?? 12
        comps.minute = minute ?? 0
        comps.second = second ?? 0
        func build(_ y: Int) -> Date? {
            guard y >= 2010 else { return nil }
            comps.year = y
            guard let date = calendar.date(from: comps) else { return nil }
            let check = calendar.dateComponents([.month, .day], from: date)
            guard check.month == month, check.day == day else { return nil }
            return date
        }
        if let year {
            guard let date = build(year), date.timeIntervalSince(now) <= futureTolerance else { return nil }
            return date
        }
        if let thisYear = build(currentYear), thisYear.timeIntervalSince(now) <= futureTolerance {
            return thisYear
        }
        if let lastYear = build(currentYear - 1), lastYear.timeIntervalSince(now) <= futureTolerance {
            return lastYear
        }
        return nil
    }
}
