import XCTest
@testable import Ledger
import LedgerCore
import SwiftData

/// 商户归一化（Stage 42）：App 层装配（usages/快照）、写入路径（吸收合并/拆开去重）与
/// 备份 v11 往返 + 旧版（无 merchantGroupRules 键）兼容。核心判定在 LedgerCore 已测。
final class MerchantNormalizationTests: XCTestCase {

    private var container: ModelContainer!
    private var context: ModelContext!

    override func setUpWithError() throws {
        container = try LedgerStore.makeInMemoryContainer()
        context = ModelContext(container)
    }

    override func tearDownWithError() throws {
        container = nil
        context = nil
    }

    private func insertExpense(merchant: String?, cents: Int64 = 1000,
                               dayOffset: Int = -1, category: String = "餐饮") -> Transaction {
        let txn = Transaction(type: .expense, amountCents: cents, categoryName: category,
                              merchant: merchant,
                              transactionDate: Calendar.current.date(byAdding: .day, value: dayOffset,
                                                                     to: Date())!,
                              source: .manual)
        context.insert(txn)
        return txn
    }

    /// 备份结构重编码（与 BackupStore.decode 的 iso8601 日期策略配对，漏设会让 decode 返回 nil）。
    private func reencodeISO(_ backup: BackupStore.Backup) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(backup)
    }

    // MARK: 装配层

    func testUsagesAggregatesCountAndLatestPerName() {
        insertExpense(merchant: "海底捞", dayOffset: -5)
        insertExpense(merchant: "海底捞", dayOffset: -1)
        insertExpense(merchant: "海底捞火锅", dayOffset: -2)
        insertExpense(merchant: nil)                    // 无商户不参与
        try? context.save()
        let txns = (try? context.fetch(FetchDescriptor<Transaction>())) ?? []
        let usages = MerchantNormalization.usages(from: txns)
        let haidilao = usages.first { $0.name == "海底捞" }
        XCTAssertEqual(haidilao?.count, 2)
        XCTAssertEqual(usages.count, 2, "nil 商户不产生 usage；同名单笔聚合")
    }

    func testBuildSnapshotMapsDisplayAndOriginals() {
        insertExpense(merchant: "海底捞", dayOffset: -5)
        insertExpense(merchant: "海底捞", dayOffset: -6)
        insertExpense(merchant: "海底捞火锅", dayOffset: -2)
        try? context.save()
        let txns = (try? context.fetch(FetchDescriptor<Transaction>())) ?? []
        let snapshot = MerchantNormalization.build(transactions: txns, rules: [])
        // 互含 ≥3 字自动归一；主名 = 笔数最多者（平局取最近一笔的规则已由 LedgerCore 单测锚定）
        XCTAssertEqual(snapshot.displayName(for: "海底捞火锅"), "海底捞")
        XCTAssertEqual(snapshot.originalsByDisplay["海底捞"], ["海底捞", "海底捞火锅"])
        XCTAssertEqual(snapshot.aliasNames(forDisplay: "海底捞"), ["海底捞火锅"])
        // nil 透传
        XCTAssertNil(snapshot.displayName(for: nil))
    }

    func testBuildSnapshotRespectsSplitRule() {
        insertExpense(merchant: "海底捞", dayOffset: -5)
        insertExpense(merchant: "海底捞火锅", dayOffset: -2)
        let rule = MerchantGroupRule(kind: .split, canonicalName: "",
                                     memberNames: ["海底捞", "海底捞火锅"])
        context.insert(rule)
        try? context.save()
        let txns = (try? context.fetch(FetchDescriptor<Transaction>())) ?? []
        let snapshot = MerchantNormalization.build(transactions: txns, rules: [rule])
        XCTAssertEqual(snapshot.displayName(for: "海底捞火锅"), "海底捞火锅", "拆开后立即还原")
        XCTAssertTrue(snapshot.map.groups.isEmpty)
        XCTAssertTrue(snapshot.map.suggestions.isEmpty, "拆开 = 不再提醒")
    }

    // MARK: 写入路径

    func testMergePersistsRuleAndAbsorbsOverlappingGroups() {
        // 既有组 {美团外卖, 美团平台商户}；新合并把「美团」也并进来 → 吸收成一组
        let old = MerchantGroupRule(kind: .merge, canonicalName: "美团外卖",
                                    memberNames: ["美团外卖", "美团平台商户"])
        context.insert(old)
        try? context.save()

        LedgerStore.Merchants.merge(canonicalName: "美团",
                                    members: ["美团", "美团外卖", "美团平台商户"],
                                    context: context)
        let rules = (try? context.fetch(FetchDescriptor<MerchantGroupRule>())) ?? []
        let merges = rules.filter { $0.kind == .merge }
        XCTAssertEqual(merges.count, 1, "重叠手动组吸收为一组")
        XCTAssertEqual(merges.first?.canonicalName, "美团")
        XCTAssertEqual(Set(merges.first?.memberNames ?? []),
                       ["美团", "美团外卖", "美团平台商户"])
    }

    func testMergeRemovesSupersededSplitRules() {
        let split = MerchantGroupRule(kind: .split, canonicalName: "",
                                      memberNames: ["永和大王", "永和豆浆"])
        context.insert(split)
        try? context.save()
        // 用户改主意：接受建议合并 → 此前的「不再提醒」解除
        LedgerStore.Merchants.merge(canonicalName: "永和大王",
                                    members: ["永和大王", "永和豆浆"], context: context)
        let rules = (try? context.fetch(FetchDescriptor<MerchantGroupRule>())) ?? []
        XCTAssertEqual(rules.filter { $0.kind == .split }.count, 0)
        XCTAssertEqual(rules.filter { $0.kind == .merge }.count, 1)
    }

    /// Arena 复审 P1-1：手动合并只摘除与新组重叠的名字，不得整条删除 split——
    /// 否则「合并 {A,B}」会连 C–D 的拆开记录一起清掉，C/D 下次被自动并回。
    /// 剩余不足 2 个 key（无剩余排除对）时整条删仍是正确语义。
    func testMergeSurgicallyTrimsOverlappingSplitRules() {
        let split = MerchantGroupRule(kind: .split, canonicalName: "",
                                      memberNames: ["海底捞", "海底捞火锅", "永和大王", "永和豆浆"])
        context.insert(split)
        try? context.save()
        // 只合并 {海底捞, 海底捞火锅}；永和系的拆开必须保留
        LedgerStore.Merchants.merge(canonicalName: "海底捞",
                                    members: ["海底捞", "海底捞火锅"], context: context)
        let splits = ((try? context.fetch(FetchDescriptor<MerchantGroupRule>())) ?? [])
            .filter { $0.kind == .split }
        XCTAssertEqual(splits.count, 1, "跨界拆开记录不得整条删除")
        XCTAssertEqual(splits.first?.memberNames, ["永和大王", "永和豆浆"])
    }

    /// Arena 复审 P0-4：脏备份（两个手动组 key 重叠）恢复后不得崩、结果确定——
    /// normalize 按名字序首个手动组挂接（防御性语义），显示映射一致。
    func testDirtyBackupWithOverlappingManualGroupsIsDeterministic() throws {
        let url = BackupStore.export(transactions: [], budgets: [], rules: [], accounts: [])
        var backup = BackupStore.decode(try Data(contentsOf: url!))!
        let kind = MerchantGroupRuleKind.merge.rawValue
        backup.merchantGroupRules = [
            BackupStore.MerchantGroupRuleDTO(uuid: UUID(), kind: kind, canonicalName: "美团A",
                                             memberNames: ["美团", "美团外卖"], createdAt: Date()),
            BackupStore.MerchantGroupRuleDTO(uuid: UUID(), kind: kind, canonicalName: "美团B",
                                             memberNames: ["美团", "美团平台商户"], createdAt: Date()),
        ]
        let decoded = BackupStore.decode(try reencodeISO(backup))!
        BackupStore.restore(decoded, context: context)
        // 两条都落库（按 uuid 合并不删数据）；归一视图防御性取名字序首个
        let rules = (try? context.fetch(FetchDescriptor<MerchantGroupRule>())) ?? []
        XCTAssertEqual(rules.count, 2)
        insertExpense(merchant: "美团", dayOffset: -2)
        insertExpense(merchant: "美团外卖", dayOffset: -1)
        try? context.save()
        let txns = (try? context.fetch(FetchDescriptor<Transaction>())) ?? []
        let snapshot = MerchantNormalization.build(transactions: txns, rules: rules)
        XCTAssertEqual(snapshot.displayName(for: "美团"), "美团A", "重叠 key 防御性取名字序首个，确定性")
        XCTAssertEqual(snapshot.displayName(for: "美团外卖"), "美团A")
    }

    func testMergeRejectsSingleMember() {
        LedgerStore.Merchants.merge(canonicalName: "海底捞", members: ["海底捞"], context: context)
        let rules = (try? context.fetch(FetchDescriptor<MerchantGroupRule>())) ?? []
        XCTAssertTrue(rules.isEmpty, "不足 2 个名字无可归一，不落库")
    }

    func testSplitPersistsAndDedupesSameSet() {
        LedgerStore.Merchants.split(members: ["永和大王", "永和豆浆"], context: context)
        LedgerStore.Merchants.split(members: ["永和豆浆", "永和大王"], context: context)
        let rules = (try? context.fetch(FetchDescriptor<MerchantGroupRule>())) ?? []
        XCTAssertEqual(rules.filter { $0.kind == .split }.count, 1, "同集合不重复落库")
    }

    func testSplitRejectsSameKeyVariants() {
        LedgerStore.Merchants.split(members: ["星巴克(万象城店)", "星巴克(朝阳店)"], context: context)
        let rules = (try? context.fetch(FetchDescriptor<MerchantGroupRule>())) ?? []
        XCTAssertTrue(rules.isEmpty, "同 key 变体本就同一商户，不可拆")
    }

    func testDeleteRuleRemovesMapping() {
        LedgerStore.Merchants.split(members: ["永和大王", "永和豆浆"], context: context)
        let rule = (try? context.fetch(FetchDescriptor<MerchantGroupRule>()))?.first!
        LedgerStore.Merchants.deleteRule(rule!, context: context)
        let rules = (try? context.fetch(FetchDescriptor<MerchantGroupRule>())) ?? []
        XCTAssertTrue(rules.isEmpty)
    }

    // MARK: 备份 v11

    func testV11RoundTripMerchantGroupRules() throws {
        context.insert(MerchantGroupRule(kind: .merge, canonicalName: "美团",
                                         memberNames: ["美团", "美团外卖", "美团平台商户"]))
        context.insert(MerchantGroupRule(kind: .split, canonicalName: "",
                                         memberNames: ["永和大王", "永和豆浆"]))
        try? context.save()
        let exported = (try? context.fetch(FetchDescriptor<MerchantGroupRule>())) ?? []

        let url = BackupStore.export(transactions: [], budgets: [], rules: [], accounts: [],
                                     merchantGroupRules: exported)
        XCTAssertNotNil(url)
        let backup = BackupStore.decode(try Data(contentsOf: url!))
        XCTAssertNotNil(backup)
        XCTAssertEqual(backup?.formatVersion, BackupStore.formatVersion)
        XCTAssertEqual(backup?.merchantGroupRules?.count, 2)
        XCTAssertTrue(BackupStore.summary(of: backup!).contains("商户合并"), "恢复摘要披露映射条数")

        // 恢复到空库 → 映射回来且 kind 语义保留
        let other = try LedgerStore.makeInMemoryContainer()
        let otherContext = ModelContext(other)
        BackupStore.restore(backup!, context: otherContext)
        let rules = (try? otherContext.fetch(FetchDescriptor<MerchantGroupRule>())) ?? []
        XCTAssertEqual(rules.count, 2)
        let mergeRule = rules.first { $0.kind == .merge }
        XCTAssertEqual(mergeRule?.canonicalName, "美团")
        let splitRule = rules.first { $0.kind == .split }
        XCTAssertEqual(splitRule?.memberNames, ["永和大王", "永和豆浆"])
    }

    func testV10BackupWithoutGroupRulesKeepsLocalRules() throws {
        // v10 形态（无 merchantGroupRules 键）导入已有映射的库 → 映射原样保留（nil = 跳过不误删）
        context.insert(MerchantGroupRule(kind: .merge, canonicalName: "美团",
                                         memberNames: ["美团", "美团外卖"]))
        try? context.save()

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        struct V10Shape: Codable {
            var formatVersion: Int
            var exportedAt: Date
            var transactions: [String]
            var budgets: [String]
            var merchantRules: [String]
        }
        let v10JSON = try encoder.encode(V10Shape(formatVersion: 10, exportedAt: Date(),
                                                  transactions: [], budgets: [], merchantRules: []))
        let backup = BackupStore.decode(v10JSON)
        XCTAssertNotNil(backup, "v10 备份必须仍可解码")
        XCTAssertNil(backup?.merchantGroupRules, "v10 备份无映射键")

        BackupStore.restore(backup!, context: context)
        let rules = (try? context.fetch(FetchDescriptor<MerchantGroupRule>())) ?? []
        XCTAssertEqual(rules.count, 1, "旧备份导入不得动现有映射")
        XCTAssertEqual(rules.first?.canonicalName, "美团")
    }

    func testRestoreSkipsUnknownKind() throws {
        let url = BackupStore.export(transactions: [], budgets: [], rules: [], accounts: [])
        var backup = BackupStore.decode(try Data(contentsOf: url!))!
        let good = BackupStore.MerchantGroupRuleDTO(uuid: UUID(), kind: "merge",
                                                    canonicalName: "美团",
                                                    memberNames: ["美团", "美团外卖"],
                                                    createdAt: Date())
        let bad = BackupStore.MerchantGroupRuleDTO(uuid: UUID(), kind: "future-kind",
                                                   canonicalName: "X",
                                                   memberNames: ["A", "B"],
                                                   createdAt: Date())
        backup.merchantGroupRules = [good, bad]
        // 重编码必须带 iso8601 日期策略（BackupStore.decode 用 iso8601 解码；
        // 默认 deferredToDate 会 decode 失败返回 nil → 强解包崩，MoodBackupTests 同款模式）
        let decoded = BackupStore.decode(try reencodeISO(backup))!
        BackupStore.restore(decoded, context: context)
        let rules = (try? context.fetch(FetchDescriptor<MerchantGroupRule>())) ?? []
        XCTAssertEqual(rules.count, 1, "未知 kind 防御性跳过")
        XCTAssertEqual(rules.first?.canonicalName, "美团")
    }
}
