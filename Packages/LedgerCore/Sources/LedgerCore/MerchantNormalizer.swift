import Foundation

/// 商户归一化（docs/05 §3，Stage 42）：「美团」「美团外卖」「美团平台商户」在统计里各占一行，
/// 归一后它们是一行「美团」——用户第一次能看清钱到底花在哪。
///
/// 数据原则（用户拍板，硬性）：
/// - 归一 = **映射表**（canonical 显示名 ← 别名集合），绝不改写原始账目的商户字段；
///   统计/排行/下钻全部走归一视图，拆开映射即时生效、历史统计立即还原。
/// - 明细页逐笔展示维持原始商户名；学习链（MerchantLearning / HistoryCategoryLearner）
///   的学习键继续用原始商户名——归一只发生在聚合展示层。
///
/// 置信两档（用户拍板「互含自动 + 相似仅建议」）：
/// - **自动归一（高置信，直接生效）**：同一 merchantKey（分店括号/空白/大小写差异，既有
///   `Dedupe.merchantKey` 语义）无条件同组；跨 key 互含（双向 contains）且重叠片段 ≥3 字
///   → 自动合并，并沿强关系传递闭包（A–X 强、X–B 强 ⇒ 三者一组）。
/// - **建议合并（低置信，用户点头才生效）**：2 字弱互含（如「美团 / 美团买菜」）、
///   模糊相似（公共前缀 ≥2 字且编辑距离 ≤2，如「永和大王 / 永和豆浆」）只进建议清单，
///   绝不自动合并。
/// - [Engineering Decision] 2 字片段的处置取 Stage 40 的保守读法：短互含在分类推荐层
///   已被降级为弱信号（Arena 复审 2026-12-08 P0-2「美团连上美团买菜这类短前缀误判」），
///   聚合层误合并的代价更高（整月统计被改写），故 2 字互含一律走建议清单而非自动生效。
///   docs/05 §3.1 的「美团系归一为一行」叙事经建议确认一步达成。
/// - **拆开 / 不再合并**（用户拆开自动组、拒绝建议）：以排除对表达——终态任何组都不得
///   同时含有被排除的一对（合并前逐对校验，可挡传递桥接）；被排除对也不再进建议清单。
///
/// 主名选举 [Engineering Decision]：key 集群内代表名 = 覆盖笔数最多者（平局取最近一笔，
/// 再平局名字字典序）；组主名 = 组内覆盖笔数（集群合计）最多的集群的代表名；
/// 手动组主名 = 用户指定（「合并到其一」），不参与选举。
public enum MerchantNormalizer {

    // MARK: - 输入

    /// 单个原始商户名的使用概况（App 层从全部账目按 merchant 聚合得出）。
    /// count 口径由调用方决定（建议取全部账目笔数）；只影响主名选举与建议排序。
    public struct Usage: Sendable, Equatable {
        public let name: String
        public let count: Int
        public let latestDate: Date

        public init(name: String, count: Int, latestDate: Date) {
            self.name = name
            self.count = count
            self.latestDate = latestDate
        }
    }

    /// 用户显式手动合并（建议采纳 / 手动新建）。主名 = 用户指定，不参与选举。
    /// 成员的同 key 变体（如「美团买菜(龙翔店)」之于「美团买菜」）一并并入。
    public struct ManualGroup: Sendable, Equatable {
        public let canonicalName: String
        public let memberNames: [String]

        public init(canonicalName: String, memberNames: [String]) {
            self.canonicalName = canonicalName
            self.memberNames = memberNames
        }
    }

    // MARK: - 互含判定

    /// 互含强度（商户名经 `Dedupe.merchantKey` 归一后判定，双向 contains）。
    public enum Containment: Equatable, Sendable {
        /// 无互含（或重叠片段仅 1 字：单字 contains 噪声过大，一律不采）。
        case none
        /// 弱信号：重叠片段恰 2 字（较短 key 长度 = 2）。不自动合并，进建议清单。
        case weak
        /// 强：重叠片段 ≥3 字（或同 key）。自动合并。
        case strong
    }

    /// 互含判定：重叠片段 = 较短方 key 长度（与 HistoryCategoryLearner 同一阈值经验）。
    public static func containment(between a: String, and b: String) -> Containment {
        guard let ka = Dedupe.merchantKey(a), let kb = Dedupe.merchantKey(b) else { return .none }
        return containment(keyA: ka, keyB: kb)
    }

    static func containment(keyA: String, keyB: String) -> Containment {
        if keyA == keyB { return .strong }
        let overlap = min(keyA.count, keyB.count)
        guard overlap >= 2, keyA.contains(keyB) || keyB.contains(keyA) else { return .none }
        return overlap >= 3 ? .strong : .weak
    }

    // MARK: - 输出

    public struct Member: Sendable, Equatable {
        public let name: String
        public let count: Int
        public let latestDate: Date

        public init(name: String, count: Int, latestDate: Date) {
            self.name = name
            self.count = count
            self.latestDate = latestDate
        }
    }

    /// 归一组（≥2 个原始名才成组）。手动组的成员含按 key 并入的同 key 变体。
    public struct Group: Sendable, Equatable {
        public let canonicalName: String
        /// 组内全部原始名（含主名），笔数降序（平局最近一笔，再名字序）。
        public let members: [Member]
        public let totalCount: Int
        public let isManual: Bool

        public init(canonicalName: String, members: [Member], totalCount: Int, isManual: Bool) {
            self.canonicalName = canonicalName
            self.members = members
            self.totalCount = totalCount
            self.isManual = isManual
        }
    }

    public enum SuggestionReason: String, Sendable, Hashable {
        /// 2 字互含（同一短前缀家族，如「美团 / 美团买菜」）。
        case weakContainment
        /// 模糊相似：公共前缀 ≥2 字且编辑距离 ≤2（如「永和大王 / 永和豆浆」）。
        case similarText
    }

    public struct MergeSuggestion: Sendable, Equatable, Hashable {
        /// 两侧代表名（集群内笔数最多的原始名）。
        public let nameA: String
        public let nameB: String
        public let countA: Int
        public let countB: Int
        public let reason: SuggestionReason

        public init(nameA: String, nameB: String, countA: Int, countB: Int, reason: SuggestionReason) {
            self.nameA = nameA
            self.nameB = nameB
            self.countA = countA
            self.countB = countB
            self.reason = reason
        }
    }

    /// 归一映射：全部原始名 → 组主名（单名恒等映射）+ 成组清单 + 建议清单。
    /// 聚合层拿 `displayNameByOriginal` 做商户分桶；下钻反查用组的 members。
    public struct NormalizedMap: Sendable, Equatable {
        public let groups: [Group]
        public let displayNameByOriginal: [String: String]
        public let suggestions: [MergeSuggestion]

        public init(groups: [Group], displayNameByOriginal: [String: String],
                    suggestions: [MergeSuggestion]) {
            self.groups = groups
            self.displayNameByOriginal = displayNameByOriginal
            self.suggestions = suggestions
        }
    }

    // MARK: - 映射构建

    /// 构建归一映射。结果全序确定（相同输入必得相同输出）。
    ///
    /// - Parameters:
    ///   - usages: 全部账目的唯一商户名概况。「未记商户」占位与无有效 key 的名字不参与归一。
    ///   - manualGroups: 用户显式合并（建议采纳 / 手动新建），优先于自动推导——其成员 key
    ///     的集群整体退出自动推导并并入手动组。
    ///   - excludedGroups: 用户「拆开 / 不再合并」的成员名单（自动组拆开、建议拒绝），
    ///     展开为两两 key 对后参与合并校验与建议过滤。
    public static func build(usages: [Usage],
                             manualGroups: [ManualGroup] = [],
                             excludedGroups: [[String]] = []) -> NormalizedMap {
        // 0. 清洗：同名重复合并（count 相加、latest 取最近）；「未记商户」占位与空名不参与。
        var cleaned: [String: (count: Int, latest: Date)] = [:]
        for usage in usages {
            guard usage.name != LedgerAggregator.unrecordedMerchantName,
                  Dedupe.merchantKey(usage.name) != nil else { continue }
            var entry = cleaned[usage.name] ?? (0, .distantPast)
            entry.count += usage.count
            entry.latest = max(entry.latest, usage.latestDate)
            cleaned[usage.name] = entry
        }
        guard !cleaned.isEmpty else {
            return NormalizedMap(groups: [], displayNameByOriginal: [:], suggestions: [])
        }

        // 1. key 集群：同 key 原始名无条件同组（merchantKey 已消掉分店括号/空白/大小写差异）。
        var namesByKey: [String: [String]] = [:]
        for name in cleaned.keys {
            namesByKey[Dedupe.merchantKey(name)!, default: []].append(name)
        }
        struct Cluster {
            let key: String
            let names: [String]     // 代表名选举序：count 降 → latest 降 → 名字升
            let totalCount: Int
            let latest: Date
            let rep: String
        }
        let clusters: [Cluster] = namesByKey.keys.sorted().map { key in
            let names = namesByKey[key]!.sorted { a, b in
                let ca = cleaned[a]!, cb = cleaned[b]!
                if ca.count != cb.count { return ca.count > cb.count }
                if ca.latest != cb.latest { return ca.latest > cb.latest }
                return a < b
            }
            return Cluster(key: key,
                           names: names,
                           totalCount: names.reduce(0) { $0 + cleaned[$1]!.count },
                           latest: names.reduce(Date.distantPast) { max($0, cleaned[$1]!.latest) },
                           rep: names[0])
        }
        let clusterIndexByKey = Dictionary(uniqueKeysWithValues: clusters.enumerated().map { ($1.key, $0) })

        // 2. 手动组挂接：成员 key 的集群整体并入（手动优先）；同 key 撞多个手动组时取名字序首个。
        let sortedManual = manualGroups.sorted { $0.canonicalName < $1.canonicalName }
        let manualCanonical = sortedManual.map(\.canonicalName)
        let manualKeySets: [Set<String>] = sortedManual.map { group in
            var members = group.memberNames
            if !members.contains(group.canonicalName) { members.insert(group.canonicalName, at: 0) }
            return Set(members.compactMap { Dedupe.merchantKey($0) })
        }
        var clusterToManual: [Int: Int] = [:]
        for (mi, keys) in manualKeySets.enumerated() {
            for ci in clusters.indices where keys.contains(clusters[ci].key) {
                if clusterToManual[ci] == nil { clusterToManual[ci] = mi }
            }
        }

        // 3. 排除对（key 级）：用户拆开 / 拒绝建议的成员名单 → 两两 key 对。
        var excludedKeyPairs = Set<Set<String>>()
        for names in excludedGroups {
            let keys = Set(names.compactMap { Dedupe.merchantKey($0) }).sorted()
            for i in 0..<keys.count {
                for j in (i + 1)..<keys.count {
                    excludedKeyPairs.insert([keys[i], keys[j]])
                }
            }
        }

        // 4. 自动并查集：强互含合并；合并前校验排除对（终态任何组不得同时含被排除的一对）。
        //    确定性语义（Arena 复审 P0-1 落实为规格）：排除约束下的归并不是唯一解，这里定义的是
        //    **按 (keyA, keyB) 字典序的贪心解**——强边枚举自 key 升序集群数组，逐条尝试合并，
        //    被排除挡下的边不重试；输出是输入的确定函数（打乱输入次序结果不变，见单测）。
        let autoIndices = clusters.indices.filter { clusterToManual[$0] == nil }
        var parent = Array(clusters.indices)
        func find(_ i: Int) -> Int {
            var root = i
            while parent[root] != root { root = parent[root] }
            var cur = i
            while parent[cur] != root { let next = parent[cur]; parent[cur] = root; cur = next }
            return root
        }
        var components: [Int: Set<Int>] = [:]   // root → 集群下标集
        for i in clusters.indices { components[i] = [i] }

        var strongPairs: [(Int, Int)] = []
        for i in autoIndices {
            for j in autoIndices where i < j {
                if containment(keyA: clusters[i].key, keyB: clusters[j].key) == .strong {
                    strongPairs.append((i, j))
                }
            }
        }
        // 集群数组按 key 升序，autoIndices 亦然，枚举序即 (keyA, keyB) 字典序——确定性无需再排。
        for (i, j) in strongPairs {
            let ri = find(i), rj = find(j)
            guard ri != rj else { continue }
            let ci = components[ri]!, cj = components[rj]!
            var blocked = false
            for pair in excludedKeyPairs {
                let ends = Array(pair)   // 双向校验，顺序无关
                guard ends.count == 2,
                      let xi = clusterIndexByKey[ends[0]],
                      let yi = clusterIndexByKey[ends[1]] else { continue }
                if (ci.contains(xi) && cj.contains(yi)) || (ci.contains(yi) && cj.contains(xi)) {
                    blocked = true
                    break
                }
            }
            guard !blocked else { continue }
            let (keep, drop) = ri < rj ? (ri, rj) : (rj, ri)
            parent[drop] = keep
            components[keep]!.formUnion(components[drop]!)
            components[drop] = nil
        }

        // 5. 组装：手动组（用户指定主名）+ 自动组（覆盖笔数最多的集群之代表名）。
        var groups: [Group] = []
        var display: [String: String] = [:]

        func membersOf(_ clusterIndices: [Int]) -> [Member] {
            var members: [Member] = []
            for ci in clusterIndices {
                for name in clusters[ci].names {
                    let e = cleaned[name]!
                    members.append(Member(name: name, count: e.count, latestDate: e.latest))
                }
            }
            members.sort { a, b in
                if a.count != b.count { return a.count > b.count }
                if a.latestDate != b.latestDate { return a.latestDate > b.latestDate }
                return a.name < b.name
            }
            return members
        }

        for (mi, canonical) in manualCanonical.enumerated() {
            let attached = clusters.indices.filter { clusterToManual[$0] == mi }
            guard !attached.isEmpty else { continue }
            let members = membersOf(attached)
            if members.count >= 2 {
                groups.append(Group(canonicalName: canonical, members: members,
                                    totalCount: members.reduce(0) { $0 + $1.count },
                                    isManual: true))
            }
            for member in members { display[member.name] = canonical }
        }

        var unitsByRoot: [Int: [Int]] = [:]
        for i in autoIndices { unitsByRoot[find(i), default: []].append(i) }
        for clusterIndices in unitsByRoot.values {
            let cs = clusterIndices.sorted { clusters[$0].key < clusters[$1].key }
            let members = membersOf(cs)
            let winner = cs.min { a, b in
                let ca = clusters[a], cb = clusters[b]
                if ca.totalCount != cb.totalCount { return ca.totalCount > cb.totalCount }
                if ca.latest != cb.latest { return ca.latest > cb.latest }
                return ca.key < cb.key
            }!
            let canonical = clusters[winner].rep
            if members.count >= 2 {
                groups.append(Group(canonicalName: canonical, members: members,
                                    totalCount: members.reduce(0) { $0 + $1.count },
                                    isManual: false))
            }
            for member in members { display[member.name] = canonical }
        }

        groups.sort { a, b in
            if a.totalCount != b.totalCount { return a.totalCount > b.totalCount }
            return a.canonicalName < b.canonicalName
        }

        // 6. 建议合并（低置信）：2 字弱互含 + 模糊相似。手动挂接、已被排除的同组对不进。
        var suggestions: [MergeSuggestion] = []
        for (ai, i) in autoIndices.enumerated() {
            for j in autoIndices[(ai + 1)...] {
                if find(i) == find(j) { continue }
                if excludedKeyPairs.contains([clusters[i].key, clusters[j].key]) { continue }
                let ki = clusters[i].key, kj = clusters[j].key
                let reason: SuggestionReason
                if containment(keyA: ki, keyB: kj) == .weak {
                    reason = .weakContainment
                } else if commonPrefixCount(ki, kj) >= 2,
                          let distance = editDistance(ki, kj, cutoff: 2), distance <= 2 {
                    reason = .similarText
                } else {
                    continue
                }
                let (a, b) = clusters[i].rep < clusters[j].rep ? (clusters[i], clusters[j]) : (clusters[j], clusters[i])
                suggestions.append(MergeSuggestion(nameA: a.rep, nameB: b.rep,
                                                   countA: a.totalCount, countB: b.totalCount,
                                                   reason: reason))
            }
        }
        suggestions.sort { x, y in
            let rx = x.reason == .weakContainment ? 0 : 1
            let ry = y.reason == .weakContainment ? 0 : 1
            if rx != ry { return rx < ry }
            if x.countA + x.countB != y.countA + y.countB { return x.countA + x.countB > y.countA + y.countB }
            if x.nameA != y.nameA { return x.nameA < y.nameA }
            return x.nameB < y.nameB
        }

        return NormalizedMap(groups: groups, displayNameByOriginal: display, suggestions: suggestions)
    }

    // MARK: - 文本相似

    /// 公共前缀长度（字符级）。
    static func commonPrefixCount(_ a: String, _ b: String) -> Int {
        var n = 0
        for (x, y) in zip(a, b) {
            if x == y { n += 1 } else { break }
        }
        return n
    }

    /// 编辑距离（Levenshtein，字符级）；超过 cutoff 提前返回 nil（剪枝）。
    static func editDistance(_ a: String, _ b: String, cutoff: Int) -> Int? {
        let aa = Array(a), bb = Array(b)
        if abs(aa.count - bb.count) > cutoff { return nil }
        var prev = Array(0...bb.count)
        for i in 1...aa.count {
            var current = [i] + Array(repeating: 0, count: bb.count)
            var rowMin = current[0]
            for j in 1...bb.count {
                let cost = aa[i - 1] == bb[j - 1] ? 0 : 1
                current[j] = min(prev[j] + 1, current[j - 1] + 1, prev[j - 1] + cost)
                rowMin = min(rowMin, current[j])
            }
            if rowMin > cutoff { return nil }
            prev = current
        }
        return prev[bb.count]
    }
}
