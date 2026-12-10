import XCTest
@testable import LedgerCore

/// 商户归一化单测（docs/05 §3.3 验收清单，Stage 42）。
final class MerchantNormalizerTests: XCTestCase {

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return c
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var comps = DateComponents()
        comps.year = year; comps.month = month; comps.day = day; comps.hour = 12
        return calendar.date(from: comps)!
    }

    private func usage(_ name: String, _ count: Int, _ day: (Int, Int, Int)) -> MerchantNormalizer.Usage {
        MerchantNormalizer.Usage(name: name, count: count, latestDate: date(day.0, day.1, day.2))
    }

    // MARK: 互含阈值（验收：≥3 字采纳 / 2 字弱信号）

    func testContainmentThresholds() {
        // ≥3 字 → 强（自动合并）
        XCTAssertEqual(MerchantNormalizer.containment(between: "海底捞", and: "海底捞火锅"), .strong)
        XCTAssertEqual(MerchantNormalizer.containment(between: "肯德基", and: "肯德基宅急送"), .strong)
        // 2 字 → 弱（不自动合并，进建议）
        XCTAssertEqual(MerchantNormalizer.containment(between: "美团", and: "美团买菜"), .weak)
        XCTAssertEqual(MerchantNormalizer.containment(between: "美团", and: "美团平台商户"), .weak)
        // 1 字 → 不采（单字 contains 噪声）
        XCTAssertEqual(MerchantNormalizer.containment(between: "肯", and: "肯德基"), .none)
        // 无互含
        XCTAssertEqual(MerchantNormalizer.containment(between: "永和大王", and: "永和豆浆"), .none)
        // 同 key（分店括号剥离、空白/大小写差异）→ 强
        XCTAssertEqual(MerchantNormalizer.containment(between: "星巴克(万象城店)", and: "星巴克(朝阳店)"), .strong)
        XCTAssertEqual(MerchantNormalizer.containment(between: "瑞幸咖啡", and: "瑞幸咖啡 APP"), .strong)
        // 空名无 key
        XCTAssertEqual(MerchantNormalizer.containment(between: "   ", and: "海底捞"), .none)
    }

    // MARK: 自动归一（强互含 + 同 key 集群 + 传递闭包）

    func testStrongContainmentAutoMergesAndElectsCanonical() {
        let map = MerchantNormalizer.build(usages: [
            usage("海底捞火锅", 3, (2026, 12, 1)),
            usage("海底捞", 8, (2026, 12, 5)),
        ])
        XCTAssertEqual(map.groups.count, 1)
        let group = map.groups[0]
        XCTAssertFalse(group.isManual)
        XCTAssertEqual(group.canonicalName, "海底捞")   // 覆盖笔数最多者
        XCTAssertEqual(group.members.map(\.name), ["海底捞", "海底捞火锅"])
        XCTAssertEqual(group.totalCount, 11)
        XCTAssertEqual(map.displayNameByOriginal["海底捞火锅"], "海底捞")
    }

    func testSameKeyStoreBranchesMergeUnconditionally() {
        let map = MerchantNormalizer.build(usages: [
            usage("星巴克(万象城店)", 12, (2026, 12, 1)),
            usage("星巴克(朝阳店)", 3, (2026, 12, 4)),
        ])
        XCTAssertEqual(map.groups.count, 1)
        // 主名 = 组内笔数最多的原始名（同 key 兄弟名一并参与选举）
        XCTAssertEqual(map.groups[0].canonicalName, "星巴克(万象城店)")
        XCTAssertEqual(map.groups[0].members.map(\.name), ["星巴克(万象城店)", "星巴克(朝阳店)"])
        XCTAssertEqual(map.displayNameByOriginal["星巴克(朝阳店)"], "星巴克(万象城店)")
        // 同 key 恒不进建议（已是同组）
        XCTAssertTrue(map.suggestions.isEmpty)
    }

    func testTransitiveStrongClosureGroupsThree() {
        // A–X 强、X–B 强，A–B 无直接互含 → 传递闭包三者一组
        let map = MerchantNormalizer.build(usages: [
            usage("海底捞", 5, (2026, 12, 3)),
            usage("海底捞火锅", 3, (2026, 12, 1)),
            usage("海底捞智慧餐厅", 1, (2026, 12, 2)),
        ])
        XCTAssertEqual(map.groups.count, 1)
        XCTAssertEqual(map.groups[0].members.map(\.name),
                       ["海底捞", "海底捞火锅", "海底捞智慧餐厅"])
        XCTAssertEqual(map.groups[0].canonicalName, "海底捞")
    }

    // MARK: 2 字弱互含：不自动合并，进建议清单

    func testWeakContainmentNeverAutoMergesButSuggests() {
        let map = MerchantNormalizer.build(usages: [
            usage("美团", 20, (2026, 12, 3)),
            usage("美团买菜", 6, (2026, 12, 2)),
        ])
        XCTAssertTrue(map.groups.isEmpty)
        XCTAssertEqual(map.displayNameByOriginal["美团买菜"], "美团买菜")   // 未归一
        XCTAssertEqual(map.suggestions.count, 1)
        XCTAssertEqual(map.suggestions[0].reason, .weakContainment)
        XCTAssertEqual(map.suggestions[0].nameA, "美团")
        XCTAssertEqual(map.suggestions[0].nameB, "美团买菜")
        XCTAssertEqual(map.suggestions[0].countA, 20)
        XCTAssertEqual(map.suggestions[0].countB, 6)
    }

    // MARK: 建议不误伤（两家真不同店）

    func testSuggestionsSkipGenuinelyDifferentStores() {
        let map = MerchantNormalizer.build(usages: [
            // 公共前缀 2 字但编辑距离 3（莜面村→酸奶坊）→ 不建议
            usage("西贝莜面村", 4, (2026, 12, 1)),
            usage("西贝酸奶坊", 2, (2026, 12, 2)),
            // 无前缀、无互含 → 不建议、不合并
            usage("小四川火锅", 3, (2026, 12, 3)),
            usage("海底捞", 9, (2026, 12, 4)),
        ])
        XCTAssertTrue(map.groups.isEmpty)
        XCTAssertTrue(map.suggestions.isEmpty)
        XCTAssertEqual(map.displayNameByOriginal["海底捞"], "海底捞")
    }

    func testFuzzySuggestionPrefixPlusEditDistance() {
        let map = MerchantNormalizer.build(usages: [
            usage("永和大王", 4, (2026, 12, 1)),
            usage("永和豆浆", 2, (2026, 12, 2)),
        ])
        XCTAssertEqual(map.suggestions.count, 1)
        XCTAssertEqual(map.suggestions[0].reason, .similarText)
        XCTAssertEqual(map.suggestions[0].nameA, "永和大王")
        XCTAssertEqual(map.suggestions[0].nameB, "永和豆浆")
        XCTAssertTrue(map.groups.isEmpty)
    }

    // MARK: 主名选举平局（验收：平局取最近一笔）

    func testCanonicalElectionTieBreaksByLatestThenName() {
        // 笔数平局 → 取最近一笔
        let map = MerchantNormalizer.build(usages: [
            usage("海底捞", 5, (2026, 11, 20)),
            usage("海底捞火锅", 5, (2026, 12, 2)),
        ])
        XCTAssertEqual(map.groups[0].canonicalName, "海底捞火锅")
        // 再平局 → 名字字典序（确定性兜底）
        let map2 = MerchantNormalizer.build(usages: [
            usage("海底捞", 5, (2026, 12, 2)),
            usage("海底捞火锅", 5, (2026, 12, 2)),
        ])
        XCTAssertEqual(map2.groups[0].canonicalName, "海底捞")
    }

    func testCanonicalElectionUsesClusterTotalNotSingleName() {
        // 「星巴克」key 有两个分店名（12+3=15 笔）压过单名集群「星巴克云选店」(9 笔)
        let map = MerchantNormalizer.build(usages: [
            usage("星巴克(万象城店)", 12, (2026, 12, 1)),
            usage("星巴克(朝阳店)", 3, (2026, 12, 2)),
            usage("星巴克云选店", 9, (2026, 12, 3)),
        ])
        XCTAssertEqual(map.groups.count, 1)
        XCTAssertEqual(map.groups[0].canonicalName, "星巴克(万象城店)")   // 集群合计 15 > 9
        XCTAssertEqual(map.groups[0].members.count, 3)
    }

    // MARK: 拆开还原（验收：拆开映射即时生效、历史统计立即还原）

    func testSplitExcludedPairNeverRegroupsAndSuggestionSuppressed() {
        let usages = [
            usage("海底捞", 8, (2026, 12, 4)),
            usage("海底捞火锅", 3, (2026, 12, 1)),
        ]
        let normal = MerchantNormalizer.build(usages: usages)
        XCTAssertEqual(normal.groups.count, 1)

        let split = MerchantNormalizer.build(usages: usages, excludedGroups: [["海底捞", "海底捞火锅"]])
        XCTAssertTrue(split.groups.isEmpty)
        // 显示名还原
        XCTAssertEqual(split.displayNameByOriginal["海底捞"], "海底捞")
        XCTAssertEqual(split.displayNameByOriginal["海底捞火锅"], "海底捞火锅")
        // 拆开 = 不再合并也不再提醒
        XCTAssertTrue(split.suggestions.isEmpty)
    }

    func testExclusionHoldsAgainstTransitiveBridging() {
        // 拆开 {海底捞, 海底捞火锅} 后，第三个强互含名字桥接不得把两者再连回一组
        let usages = [
            usage("海底捞", 8, (2026, 12, 4)),
            usage("海底捞火锅", 3, (2026, 12, 1)),
            usage("海底捞智慧餐厅", 1, (2026, 12, 2)),
        ]
        let map = MerchantNormalizer.build(usages: usages,
                                           excludedGroups: [["海底捞", "海底捞火锅"]])
        XCTAssertEqual(map.groups.count, 1)
        XCTAssertEqual(map.groups[0].members.map(\.name), ["海底捞", "海底捞智慧餐厅"])
        XCTAssertEqual(map.displayNameByOriginal["海底捞火锅"], "海底捞火锅")
        XCTAssertTrue(map.suggestions.isEmpty)
    }

    // MARK: 手动合并（用户拍板才生效）

    func testManualGroupOverridesAutoAndAbsorbsSameKeyVariants() {
        let map = MerchantNormalizer.build(
            usages: [
                usage("美团", 20, (2026, 12, 3)),
                usage("美团买菜", 6, (2026, 12, 2)),
                usage("美团买菜(龙翔店)", 2, (2026, 12, 1)),
            ],
            manualGroups: [MerchantNormalizer.ManualGroup(canonicalName: "美团",
                                                          memberNames: ["美团", "美团买菜"])])
        XCTAssertEqual(map.groups.count, 1)
        let group = map.groups[0]
        XCTAssertTrue(group.isManual)
        XCTAssertEqual(group.canonicalName, "美团")   // 用户指定，不参与选举
        XCTAssertEqual(group.members.map(\.name), ["美团", "美团买菜", "美团买菜(龙翔店)"])
        XCTAssertEqual(group.totalCount, 28)
        XCTAssertEqual(map.displayNameByOriginal["美团买菜(龙翔店)"], "美团")
        // 手动已覆盖的集群退出建议
        XCTAssertTrue(map.suggestions.isEmpty)
    }

    func testManualGroupCanonicalMissingFromMembersIsStillHonored() {
        let map = MerchantNormalizer.build(
            usages: [
                usage("永和大王", 4, (2026, 12, 1)),
                usage("永和豆浆", 2, (2026, 12, 2)),
            ],
            manualGroups: [MerchantNormalizer.ManualGroup(canonicalName: "永和",
                                                          memberNames: ["永和大王", "永和豆浆"])])
        // 防御：主名不在成员名单里也尊重用户指定的显示名（合并到成员之外的名字）
        XCTAssertEqual(map.groups[0].canonicalName, "永和")
        XCTAssertEqual(map.displayNameByOriginal["永和大王"], "永和")
        XCTAssertEqual(map.displayNameByOriginal["永和豆浆"], "永和")
    }

    // MARK: 空值与占位（验收：「未记商户」占位不参与归一）

    func testUnrecordedPlaceholderAndKeylessNamesExcluded() {
        let map = MerchantNormalizer.build(usages: [
            usage(LedgerAggregator.unrecordedMerchantName, 9, (2026, 12, 1)),
            usage("", 3, (2026, 12, 1)),
            usage("   ", 2, (2026, 12, 1)),
            usage("美团", 4, (2026, 12, 2)),
        ])
        XCTAssertTrue(map.groups.isEmpty)
        XCTAssertTrue(map.suggestions.isEmpty)
        XCTAssertFalse(map.displayNameByOriginal.contains { $0.key == LedgerAggregator.unrecordedMerchantName })
        XCTAssertEqual(map.displayNameByOriginal["美团"], "美团")
    }

    // MARK: 建议排序确定性

    func testSuggestionOrderingIsDeterministic() {
        let map = MerchantNormalizer.build(usages: [
            usage("美团", 20, (2026, 12, 3)),
            usage("美团买菜", 6, (2026, 12, 2)),
            usage("美团跑腿", 4, (2026, 12, 1)),
            usage("永和大王", 4, (2026, 12, 1)),
            usage("永和豆浆", 2, (2026, 12, 2)),
        ])
        // 2 字弱互含在前（合计笔数降序），模糊相似殿后；买菜/跑腿为前缀+编辑距离建议
        XCTAssertEqual(map.suggestions.map { "\($0.nameA)|\($0.nameB)" }, [
            "美团|美团买菜",         // 26
            "美团|美团跑腿",         // 24
            "美团买菜|美团跑腿",     // 10
            "永和大王|永和豆浆",     // similarText 殿后
        ])
    }

    // MARK: Arena 复审采纳项锚点（2026-12-10）

    /// P0-1：输出必须是输入的确定函数——打乱 usages 次序结果不变（并查集边序来自 key 升序集群数组，
    /// 不依赖集合遍历序）。
    func testOutputInvariantUnderInputShuffle() {
        let base = [
            usage("海底捞", 5, (2026, 12, 3)),
            usage("海底捞火锅", 3, (2026, 12, 1)),
            usage("海底捞智慧餐厅", 1, (2026, 12, 2)),
            usage("肯德基", 7, (2026, 12, 4)),
            usage("肯德基宅急送", 2, (2026, 12, 5)),
            usage("永和大王", 4, (2026, 12, 1)),
        ]
        let reference = MerchantNormalizer.build(usages: base)
        let shuffled = MerchantNormalizer.build(usages: base.reversed() + [base[3]])
            // 注意：最后一位是重复项，清洗层会去重合并——单独验证清洗幂等
        XCTAssertEqual(Set(shuffled.displayNameByOriginal.keys), Set(reference.displayNameByOriginal.keys))
        let pureShuffled = MerchantNormalizer.build(usages: base.shuffled())
        XCTAssertEqual(pureShuffled, reference, "打乱输入次序后归一结果必须完全相同")
    }

    /// P0-2：纯括号/纯符号名归一后 key 为空 → 不参与任何互含、集群或建议（只保留原始名）。
    func testParenOnlyNamesAreExcluded() {
        let map = MerchantNormalizer.build(usages: [
            usage("(朝阳店)", 3, (2026, 12, 1)),
            usage("···", 2, (2026, 12, 1)),
            usage("海底捞", 5, (2026, 12, 2)),
        ])
        XCTAssertTrue(map.groups.isEmpty)
        XCTAssertTrue(map.suggestions.isEmpty)
        XCTAssertEqual(map.displayNameByOriginal["海底捞"], "海底捞")
        XCTAssertFalse(map.displayNameByOriginal.contains { $0.key == "(朝阳店)" })
        XCTAssertFalse(map.displayNameByOriginal.contains { $0.key == "···" })
    }

    // MARK: 聚合接入：商户 Top 金额守恒（验收：归一后合计不变）

    func testCategoryDetailAliasMappingConservesAmount() {
        let start = date(2026, 12, 1).addingTimeInterval(-12 * 3600)
        let end = date(2027, 1, 1).addingTimeInterval(-12 * 3600)
        func entry(id: UUID, merchant: String?, cents: Int64, categoryName: String = "餐饮") -> LedgerEntry {
            LedgerEntry(id: id, type: .expense, amountCents: cents,
                        categoryName: categoryName, transactionDate: date(2026, 12, 5),
                        merchantKey: Dedupe.merchantKey(merchant), merchantName: merchant)
        }
        let entries = [
            entry(id: UUID(), merchant: "海底捞", cents: 3000),
            entry(id: UUID(), merchant: "海底捞火锅", cents: 2000),
            entry(id: UUID(), merchant: nil, cents: 1500),
            entry(id: UUID(), merchant: "海底捞火锅", cents: 500, categoryName: "娱乐"),   // 跨分类
        ]
        let normal = MerchantNormalizer.build(usages: [
            usage("海底捞", 2, (2026, 12, 5)),
            usage("海底捞火锅", 1, (2026, 12, 5)),
        ])

        let raw = LedgerAggregator.categoryDetail(of: entries, categoryName: "餐饮",
                                                  from: start, to: end)
        let normalized = LedgerAggregator.categoryDetail(of: entries, categoryName: "餐饮",
                                                         from: start, to: end,
                                                         merchantAliases: normal.displayNameByOriginal)
        // 金额守恒：归一只是分桶改名
        XCTAssertEqual(raw.totalCents, normalized.totalCents)
        let rawSum = raw.topMerchants.reduce(Int64(0)) { $0 + $1.amountCents }
        let normalizedSum = normalized.topMerchants.reduce(Int64(0)) { $0 + $1.amountCents }
        XCTAssertEqual(rawSum, normalizedSum)
        // 归一后：海底捞 5000 一行，未记商户 1500 独立成桶不参与归一
        XCTAssertEqual(normalized.topMerchants.map(\.name), ["海底捞", "未记商户"])
        XCTAssertEqual(normalized.topMerchants.map(\.amountCents), [Int64(5000), Int64(1500)])
    }
}
