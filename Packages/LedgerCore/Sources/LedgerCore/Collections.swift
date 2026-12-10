import Foundation

/// 专项集合（Stage 30）纯逻辑：状态推导、首页可见性与排序、日期文案、记账默认值、
/// 候选时间范围、输入校验。
///
/// 概念（用户已确认）：
/// - 「日常开销」不建表 = 所有没归入任何专项的支出；专项由用户手建、数量不限。
/// - 一笔支出最多属于一个专项（互斥），所以「日常 + 专项 = 支出」恒成立。
/// - 日期只做参考：用于展示、状态、候选范围、记账默认值；**不做硬过滤**，改日期不移动已归类的账目。
/// 全部函数纯函数：日历与「现在」一律由调用方注入，不读全局时间。
public enum CollectionMath {

    /// 「添加账目」默认候选范围向前多看的自然日数（票通常提前买）。
    public static let candidateLookbackDays = 30
    public static let maxNameLength = 20
    public static let maxNoteLength = 50
    /// 预算上限（分）¥999,999.99，与愿望目标同量级，远离 Int64 溢出。
    public static let maxBudgetCents: Int64 = 99_999_999

    /// 专项状态（按自然日推导，区间两端含当天）。
    public enum Status: String, Sendable, Equatable {
        /// 今天早于开始日。
        case upcoming
        /// 今天在区间内；没有开始日、或没有结束日且未过结束日的都算进行中。
        case ongoing
        /// 今天晚于结束日。
        case ended
    }

    /// 创建 / 编辑专项的校验结果（UI 映射为中文提示，引擎不感知文案）。
    public enum InputIssue: Equatable, Sendable {
        case emptyName
        case nameTooLong
        case noteTooLong
        /// 预算 ≤ 0 或超过上限。
        case invalidBudget
        /// 结束日早于开始日。
        case endBeforeStart
    }

    /// 专项给纯逻辑用的只读投影（App 层由 @Model 映射）。
    public struct Record: Sendable, Hashable {
        public let id: UUID
        public let name: String
        /// 含当天。
        public let startDate: Date?
        /// 含当天。
        public let endDate: Date?
        public let createdAt: Date
        /// 首页显示覆盖：nil = 按日期自动；true = 始终显示；false = 从首页收起。
        public let pinnedToHome: Bool?

        public init(id: UUID, name: String, startDate: Date? = nil, endDate: Date? = nil,
                    createdAt: Date, pinnedToHome: Bool? = nil) {
            self.id = id
            self.name = name
            self.startDate = startDate
            self.endDate = endDate
            self.createdAt = createdAt
            self.pinnedToHome = pinnedToHome
        }
    }

    // MARK: - 状态 / 可见性 / 排序

    public static func status(of record: Record, now: Date, calendar: Calendar) -> Status {
        let today = calendar.startOfDay(for: now)
        if let end = record.endDate, today > calendar.startOfDay(for: end) { return .ended }
        if let start = record.startDate, today < calendar.startOfDay(for: start) { return .upcoming }
        return .ongoing
    }

    /// 首页是否显示：手动覆盖优先（true = 始终显示；false = 从首页收起）。
    /// 没有覆盖时恒显示——2026-11-27（Stage 32）按用户要求取消原「结束 7 天自动收起」：
    /// 首页只列时间最近的 3 项（`orderedByTime`），旧专项自然沉底进「全部专项」，不再按日期隐藏；
    /// 不想在首页看到的用详情页「从首页收起」手动收起。
    public static func isHomeVisible(_ record: Record) -> Bool {
        if let pinned = record.pinnedToHome { return pinned }
        return true
    }

    /// 首页专项的「时间由近到远」排序（2026-11-27 按用户要求替换首页的状态分组序）：
    /// 开始日新的在前，没有开始日用创建时间；平局比创建时间（新的在前），再按 uuid 字符串
    /// ——保证任何输入顺序得到同一结果。状态只影响可见性（`isHomeVisible`），不影响顺序。
    public static func orderedByTime(_ records: [Record]) -> [Record] {
        records.sorted { a, b in
            if a.id == b.id { return false }
            let ta = a.startDate ?? a.createdAt
            let tb = b.startDate ?? b.createdAt
            if ta != tb { return ta > tb }
            if a.createdAt != b.createdAt { return a.createdAt > b.createdAt }
            return a.id.uuidString < b.id.uuidString
        }
    }

    /// 全部专项的确定性排序：进行中 → 未开始 → 已结束；
    /// 进行中按结束日近的在前（无结束日排最后）；未开始按开始日近的在前；已结束按刚结束的在前。
    /// 平局：新创建的在前，再按 uuid 字符串——保证任何输入顺序得到同一结果。
    public static func ordered(_ records: [Record], now: Date, calendar: Calendar) -> [Record] {
        records.sorted { a, b in
            if a.id == b.id { return false }
            let (ra, rb) = (rank(a, now: now, calendar: calendar), rank(b, now: now, calendar: calendar))
            if ra != rb { return ra < rb }
            switch ra {
            case 0:
                let ea = a.endDate.map { calendar.startOfDay(for: $0) } ?? Date.distantFuture
                let eb = b.endDate.map { calendar.startOfDay(for: $0) } ?? Date.distantFuture
                if ea != eb { return ea < eb }
                let sa = a.startDate.map { calendar.startOfDay(for: $0) } ?? Date.distantPast
                let sb = b.startDate.map { calendar.startOfDay(for: $0) } ?? Date.distantPast
                if sa != sb { return sa > sb }
            case 1:
                let sa = a.startDate.map { calendar.startOfDay(for: $0) } ?? Date.distantFuture
                let sb = b.startDate.map { calendar.startOfDay(for: $0) } ?? Date.distantFuture
                if sa != sb { return sa < sb }
            default:
                let ea = a.endDate.map { calendar.startOfDay(for: $0) } ?? Date.distantPast
                let eb = b.endDate.map { calendar.startOfDay(for: $0) } ?? Date.distantPast
                if ea != eb { return ea > eb }
            }
            if a.createdAt != b.createdAt { return a.createdAt > b.createdAt }
            return a.id.uuidString < b.id.uuidString
        }
    }

    private static func rank(_ record: Record, now: Date, calendar: Calendar) -> Int {
        switch status(of: record, now: now, calendar: calendar) {
        case .ongoing: return 0
        case .upcoming: return 1
        case .ended: return 2
        }
    }

    /// 年份分组依据（全部专项页）：开始日所在年；没有开始日用创建年。
    public static func year(of record: Record, calendar: Calendar) -> Int {
        calendar.component(.year, from: record.startDate ?? record.createdAt)
    }

    // MARK: - 日期文案（固定中文格式，不随设备语言）

    /// 「11月24日」「10月20日–10月21日」「10月30日–11月2日」「12月20日–2026年1月2日」；
    /// 只填了一端：「11月1日起」「至12月31日」；都没填 → nil。
    /// 开始日不在今年时补年份（「2025年12月20日–12月25日」），避免跨年歧义。
    public static func dateText(start: Date?, end: Date?, now: Date, calendar: Calendar) -> String? {
        func text(_ date: Date, withYear: Bool) -> String {
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            let monthDay = "\(c.month ?? 0)月\(c.day ?? 0)日"
            return withYear ? "\(c.year ?? 0)年" + monthDay : monthDay
        }
        let thisYear = calendar.component(.year, from: now)
        switch (start, end) {
        case (nil, nil):
            return nil
        case (.some(let s), nil):
            return text(s, withYear: calendar.component(.year, from: s) != thisYear) + "起"
        case (nil, .some(let e)):
            return "至" + text(e, withYear: calendar.component(.year, from: e) != thisYear)
        case (.some(let s), .some(let e)):
            let startYear = calendar.component(.year, from: s)
            let withYear = startYear != thisYear
            if calendar.isDate(s, inSameDayAs: e) { return text(s, withYear: withYear) }
            // 同年区间：年份只出现在开头（需要时）；跨年区间：结束日一定带年份。
            let endWithYear = calendar.component(.year, from: e) != startYear
            return text(s, withYear: withYear) + "–" + text(e, withYear: endWithYear)
        }
    }

    // MARK: - 记账默认值

    /// 记账时默认选中的专项：记账自然日**恰好**落在唯一一个「开始、结束日期都填了且区间有效」的专项内。
    /// 多个匹配、区间只有一个端点、或没有匹配 → nil（= 日常）。首页是否收起不影响匹配（收起只是展示偏好）。
    /// [Engineering Decision] 只让两端齐全的区间参与：跨月的开放式专项（如装修）否则会把期间所有支出都吸进去。
    public static func suggestedCollectionID(on date: Date, in records: [Record],
                                             calendar: Calendar) -> UUID? {
        let day = calendar.startOfDay(for: date)
        var match: UUID?
        for record in records {
            guard let start = record.startDate, let end = record.endDate else { continue }
            let startDay = calendar.startOfDay(for: start)
            let endDay = calendar.startOfDay(for: end)
            guard startDay <= endDay, startDay <= day, day <= endDay else { continue }
            if match != nil { return nil }
            match = record.id
        }
        return match
    }

    // MARK: - 「添加账目」默认候选范围

    /// 默认候选范围 [开始, 结束)：开始 =（开始日，没有则创建日）向前 `candidateLookbackDays` 天；
    /// 结束 = 结束日次日，没有结束日则明天。一个日期都没填 → nil（由界面给通用范围）。
    /// 起点不早于终点（如开始日在 30 天以外的未来）时同样返回 nil——不静默交换成一个超大范围。
    public static func candidateRange(for record: Record, now: Date, calendar: Calendar)
        -> (start: Date, end: Date)? {
        guard record.startDate != nil || record.endDate != nil else { return nil }
        let anchor = calendar.startOfDay(for: record.startDate ?? record.createdAt)
        let start = calendar.date(byAdding: .day, value: -candidateLookbackDays, to: anchor)
        let end: Date
        if let last = record.endDate {
            end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: last)) ?? Date.distantFuture
        } else {
            end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? Date.distantFuture
        }
        guard let start, start < end else { return nil }
        return (start, end)
    }

    // MARK: - 校验

    /// name / note 先去首尾空白；budgetCents 传 nil 表示没填预算；日期按自然日比较（同一天合法）。
    public static func validate(name: String, note: String?, budgetCents: Int64?,
                                startDate: Date?, endDate: Date?, calendar: Calendar) -> InputIssue? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .emptyName }
        if trimmed.count > maxNameLength { return .nameTooLong }
        if let note, note.trimmingCharacters(in: .whitespacesAndNewlines).count > maxNoteLength {
            return .noteTooLong
        }
        if let budget = budgetCents, !(budget > 0 && budget <= maxBudgetCents) { return .invalidBudget }
        if let start = startDate, let end = endDate,
           calendar.startOfDay(for: end) < calendar.startOfDay(for: start) {
            return .endBeforeStart
        }
        return nil
    }

    /// 预算进度 0...1（已超预算封顶为 1；金额文案另由调用方按真实口径展示）。
    public static func budgetProgress(spentCents: Int64, budgetCents: Int64) -> Double {
        guard budgetCents > 0 else { return 0 }
        return min(1, max(0, Double(spentCents) / Double(budgetCents)))
    }
}

// MARK: - 按集合桶聚合

/// 单个集合桶（日常或某个专项）的金额与笔数（分，Int64）。
public struct CollectionBucketTotals: Sendable, Hashable {
    /// 原始支出合计。
    public private(set) var expenseCents: Int64 = 0
    /// 归属到本桶的关联退款合计。
    public private(set) var refundCents: Int64 = 0
    /// 支出笔数（退款不另算支出笔）。
    public private(set) var count: Int = 0
    /// 累加过程中是否溢出（true 时数值已饱和，不可当作真实金额展示）。
    public private(set) var overflowed = false

    /// 净额 = 支出 − 关联退款；退款超过支出时为负，不截断（真实口径）。
    public var netCents: Int64 { expenseCents - refundCents }

    public init() {}

    fileprivate mutating func addExpense(_ cents: Int64) {
        var value = expenseCents
        overflowed = checkedAdd(&value, cents) || overflowed
        expenseCents = value
        count += 1
    }

    fileprivate mutating func addRefund(_ cents: Int64) {
        var value = refundCents
        overflowed = checkedAdd(&value, cents) || overflowed
        refundCents = value
    }
}

extension LedgerAggregator {

    /// 月份的「日常 / 专项」构成；`overflowed` 为真时比例无意义，界面只提示不画条。
    /// 同时给净额与总额两套口径：首页「统计按净支出」开关决定用哪套，两套都满足
    /// 「日常 + 专项 = `monthSummary` 对应的数」。
    public struct CollectionMonthSplit: Sendable, Hashable {
        public let daily: CollectionBucketTotals
        /// 专项原始支出合计（各专项之和）。
        public let specialExpenseCents: Int64
        /// 专项净额合计（原始支出 − 关联退款）。
        public let specialCents: Int64
        public let specialCount: Int
        public let overflowed: Bool

        /// 日常 + 专项（净额），恒等于 `monthSummary.netExpenseCents`（未溢出时）。
        public var totalCents: Int64 { saturatingSum(daily.netCents, specialCents) }

        /// 日常 + 专项（总额，不扣退款），恒等于 `monthSummary.totalExpenseCents`（未溢出时）。
        public var grossTotalCents: Int64 { saturatingSum(daily.expenseCents, specialExpenseCents) }

        /// 条形图占比（净额口径）：仅当两桶都 ≥ 0 且合计 > 0 时有意义；负数或零不伪造比例。
        public var dailyShare: Double? { share(daily: daily.netCents, special: specialCents, total: totalCents) }
        public var specialShare: Double? {
            guard let dailyShare else { return nil }
            return 1 - dailyShare
        }

        /// 条形图占比（总额口径）。
        public var grossDailyShare: Double? {
            share(daily: daily.expenseCents, special: specialExpenseCents, total: grossTotalCents)
        }
        public var grossSpecialShare: Double? {
            guard let grossDailyShare else { return nil }
            return 1 - grossDailyShare
        }

        private func share(daily: Int64, special: Int64, total: Int64) -> Double? {
            guard !overflowed, daily >= 0, special >= 0, total > 0 else { return nil }
            return Double(daily) / Double(total)
        }

        private func saturatingSum(_ lhs: Int64, _ rhs: Int64) -> Int64 {
            let (sum, overflow) = lhs.addingReportingOverflow(rhs)
            return overflow ? (rhs >= 0 ? Int64.max : Int64.min) : sum
        }
    }
}

/// 一次遍历得到的全部集合桶金额。
public struct CollectionBreakdown: Sendable, Hashable {
    /// 日常 = 没归入专项的支出，以及原支出找不到 / 不可归类 / 本就在日常的关联退款（残差桶）。
    public private(set) var daily = CollectionBucketTotals()
    /// 专项 id → 该专项的桶。
    public private(set) var special: [UUID: CollectionBucketTotals] = [:]
    public var overflowed: Bool {
        daily.overflowed || special.values.contains { $0.overflowed }
    }

    /// 各专项净额合计（专项之间的和；溢出时饱和）。
    public var specialNetCents: Int64 {
        var total: Int64 = 0
        for bucket in special.values {
            let (sum, overflow) = total.addingReportingOverflow(bucket.netCents)
            if overflow { return total >= 0 ? Int64.max : Int64.min }
            total = sum
        }
        return total
    }

    public init() {}

    /// 某桶（nil = 日常）；不存在的专项返回空桶。
    public func bucket(_ id: UUID?) -> CollectionBucketTotals {
        guard let id else { return daily }
        return special[id] ?? CollectionBucketTotals()
    }

    /// 遍历所有出现过的专项桶（含只收到退款的）。
    public var specialIDs: [UUID] { Array(special.keys) }

    fileprivate mutating func addExpense(_ cents: Int64, to id: UUID?) {
        if let id { special[id, default: CollectionBucketTotals()].addExpense(cents) } else { daily.addExpense(cents) }
    }

    fileprivate mutating func addRefund(_ cents: Int64, to id: UUID?) {
        if let id { special[id, default: CollectionBucketTotals()].addRefund(cents) } else { daily.addRefund(cents) }
    }
}

/// 某分类在集合内的净额。
public struct CollectionCategoryAmount: Sendable, Hashable {
    public let name: String
    public let amountCents: Int64
}

/// 集合内有支出的一个自然日。
public struct CollectionDayAmount: Sendable, Hashable {
    /// 当天 0 点。
    public let date: Date
    public let expenseCents: Int64
    public let count: Int
}

/// 单个集合（日常或某专项）在区间内的汇总，界面唯一可信口径。
public struct CollectionSummary: Sendable, Hashable {
    public let totals: CollectionBucketTotals
    /// 分类净额排行（降序；退款把某分类抵成负数时按既有月汇总口径截为 0 后剔除）。
    public let byCategory: [CollectionCategoryAmount]
    /// 有支出的自然日（旧 → 新，稀疏；只统计支出，不含退款）。
    public let byDay: [CollectionDayAmount]
    /// 最早 / 最晚一笔支出（全为退款或无支出时为 nil）。
    public let firstDate: Date?
    public let lastDate: Date?
    public var netCents: Int64 { totals.netCents }
    public var count: Int { totals.count }
    /// 总额或任一分类 / 按天小计溢出：数值已饱和，界面须提示而不是展示假数字。
    public let overflowed: Bool
}

/// 防溢出累加（单笔有上限、实际不可达；金额代码不允许存在静默回绕分支）。返回是否溢出。
private func checkedAdd(_ value: inout Int64, _ cents: Int64) -> Bool {
    let (sum, overflow) = value.addingReportingOverflow(cents)
    if overflow {
        value = cents > 0 ? Int64.max : Int64.min
    } else {
        value = sum
    }
    return overflow
}

/// 关联退款的集合归属判定。
public enum CollectionRefundAttribution: Equatable, Sendable {
    /// 不是关联退款（没有原支出 id，或指向自己）：不参与任何集合的抵扣，与月汇总口径一致。
    case notLinked
    /// 抵扣日常。
    case daily
    /// 抵扣某专项。
    case special(UUID)
}

extension LedgerAggregator {

    /// 支出的集合桶：专项 id；nil = 日常残差桶。非支出、关联退款、不计入统计的一律 nil。
    static func collectionBucket(of expense: LedgerEntry) -> UUID? {
        guard expense.type == .expense, !expense.isRefund, !expense.excludeFromStats else { return nil }
        return expense.collectionID
    }

    /// 关联退款抵扣哪个桶 = 原支出所在的桶；原支出缺失（被删 / 孤儿引用）时抵扣日常残差桶——
    /// 这样「日常 + 专项 = 月净支出」与 `monthSummary.netExpenseCents` 逐月恒等，不会凭空少一笔退款。
    public static func refundAttribution(of refund: LedgerEntry, allByID: [UUID: LedgerEntry]) -> CollectionRefundAttribution {
        guard refund.isRefund, let relatedID = refund.relatedID, relatedID != refund.id else { return .notLinked }
        guard let original = allByID[relatedID] else { return .daily }
        if let id = collectionBucket(of: original) { return .special(id) }
        return .daily
    }

    /// 单次遍历：把 [start, end) 内的账目按集合桶累计（nil 端点表示不设界）。
    /// 与 `monthSummary` / `rangeSummary` 同一套范围与过滤（不计入统计的整体跳过、
    /// 关联退款 = isRefund 且 relatedID 非空且不指向自己），退款按**退款发生的时间**落在区间内才算。
    public static func collectionBreakdown(of entries: [LedgerEntry], from start: Date? = nil,
                                           to end: Date? = nil) -> CollectionBreakdown {
        var inRange = entries.filter { !$0.excludeFromStats }
        if let start { inRange = inRange.filter { $0.transactionDate >= start } }
        if let end { inRange = inRange.filter { $0.transactionDate < end } }
        let allByID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var result = CollectionBreakdown()
        for entry in inRange where entry.type == .expense {
            result.addExpense(entry.amountCents, to: entry.collectionID)
        }
        for refund in inRange {
            switch refundAttribution(of: refund, allByID: allByID) {
            case .notLinked:
                continue
            case .daily:
                result.addRefund(refund.amountCents, to: nil)
            case .special(let id):
                result.addRefund(refund.amountCents, to: id)
            }
        }
        return result
    }

    /// 集合桶内的账目（支出 + 抵扣到本桶的关联退款），时间新 → 旧；同刻按 id 稳定排序。
    /// 不含「不计入统计」的账目（它们不进任何集合金额，也不该出现在集合清单里造成对不上账）。
    public static func collectionEntries(of entries: [LedgerEntry], collectionID: UUID?,
                                         from start: Date? = nil, to end: Date? = nil) -> [LedgerEntry] {
        let allByID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return entries.filter { entry in
            guard !entry.excludeFromStats else { return false }
            if let start, entry.transactionDate < start { return false }
            if let end, entry.transactionDate >= end { return false }
            if entry.type == .expense && !entry.isRefund { return entry.collectionID == collectionID }
            switch refundAttribution(of: entry, allByID: allByID) {
            case .daily: return collectionID == nil
            case .special(let id): return id == collectionID
            case .notLinked: return false
            }
        }
        .sorted { lhs, rhs in
            if lhs.transactionDate != rhs.transactionDate { return lhs.transactionDate > rhs.transactionDate }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    /// 单个集合在 [start, end) 内的汇总：金额走 `collectionBreakdown`，另给分类净额与按天分布。
    public static func collectionSummary(of entries: [LedgerEntry], collectionID: UUID?,
                                         from start: Date? = nil, to end: Date? = nil,
                                         calendar: Calendar = .current) -> CollectionSummary {
        let inRange = entries.filter { entry in
            guard !entry.excludeFromStats, entry.type == .expense, !entry.isRefund,
                  entry.collectionID == collectionID else { return false }
            if let start, entry.transactionDate < start { return false }
            if let end, entry.transactionDate >= end { return false }
            return true
        }
        var byCategory: [String: Int64] = [:]
        var byDay: [Date: (cents: Int64, count: Int)] = [:]
        var first: Date?
        var last: Date?
        var overflowed = false
        for entry in inRange {
            let name = entry.categoryName ?? "其他"
            overflowed = checkedAdd(&byCategory[name, default: 0], entry.amountCents) || overflowed
            let day = calendar.startOfDay(for: entry.transactionDate)
            var dayCents = byDay[day]?.cents ?? 0
            overflowed = checkedAdd(&dayCents, entry.amountCents) || overflowed
            byDay[day] = (dayCents, (byDay[day]?.count ?? 0) + 1)
            if let known = first {
                if entry.transactionDate < known { first = entry.transactionDate }
            } else {
                first = entry.transactionDate
            }
            if let known = last {
                if entry.transactionDate > known { last = entry.transactionDate }
            } else {
                last = entry.transactionDate
            }
        }
        // 关联退款抵扣到原支出的分类（与月汇总同口径；抵成负数截为 0）。
        let allByID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for refund in entries where refund.isRefund && !refund.excludeFromStats {
            if let start, refund.transactionDate < start { continue }
            if let end, refund.transactionDate >= end { continue }
            let attributed: Bool
            switch refundAttribution(of: refund, allByID: allByID) {
            case .daily: attributed = collectionID == nil
            case .special(let id): attributed = id == collectionID
            case .notLinked: attributed = false
            }
            guard attributed, let relatedID = refund.relatedID, let original = allByID[relatedID],
                  original.type == .expense, !original.isRefund else { continue }
            let name = original.categoryName ?? "其他"
            var net = byCategory[name] ?? 0
            overflowed = checkedAdd(&net, 0 - refund.amountCents) || overflowed
            byCategory[name] = max(0, net)
        }
        let totals = collectionBreakdown(of: entries, from: start, to: end).bucket(collectionID)
        return CollectionSummary(
            totals: totals,
            byCategory: byCategory
                .filter { $0.value > 0 }
                .map { CollectionCategoryAmount(name: $0.key, amountCents: $0.value) }
                .sorted { lhs, rhs in
                    if lhs.amountCents != rhs.amountCents { return lhs.amountCents > rhs.amountCents }
                    return lhs.name < rhs.name
                },
            byDay: byDay.sorted { $0.key < $1.key }
                .map { CollectionDayAmount(date: $0.key, expenseCents: $0.value.cents, count: $0.value.count) },
            firstDate: first,
            lastDate: last,
            overflowed: overflowed || totals.overflowed)
    }

    /// 月度「日常 / 专项」构成（首页日常页）：日常桶 + 专项净额合计。
    public static func collectionMonthSplit(of entries: [LedgerEntry], year: Int, month: Int,
                                            calendar: Calendar = .current) -> CollectionMonthSplit {
        let breakdown = collectionMonthBreakdown(of: entries, year: year, month: month, calendar: calendar)
        var specialCount = 0
        var specialExpense: Int64 = 0
        var expenseOverflowed = false
        for bucket in breakdown.special.values {
            specialCount += bucket.count
            let (sum, overflow) = specialExpense.addingReportingOverflow(bucket.expenseCents)
            if overflow { expenseOverflowed = true; specialExpense = Int64.max } else { specialExpense = sum }
        }
        return CollectionMonthSplit(daily: breakdown.daily,
                                    specialExpenseCents: specialExpense,
                                    specialCents: breakdown.specialNetCents,
                                    specialCount: specialCount,
                                    overflowed: breakdown.overflowed || expenseOverflowed)
    }

    /// 月度「日常 / 专项」构成（与 `monthSummary(of:year:month:)` 同范围同口径）。
    public static func collectionMonthBreakdown(of entries: [LedgerEntry], year: Int, month: Int,
                                                calendar: Calendar = .current) -> CollectionBreakdown {
        guard let range = monthRange(year: year, month: month, calendar: calendar) else {
            return CollectionBreakdown()
        }
        return collectionBreakdown(of: entries, from: range.start, to: range.end)
    }
}
