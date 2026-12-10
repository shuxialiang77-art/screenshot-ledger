import Foundation
import SwiftData
import LedgerCore

/// 商户归一视图装配（Stage 42，docs/05 §3）：把 SwiftData 账目与映射规则转成
/// `MerchantNormalizer`（LedgerCore 纯函数）的输入，产出 UI 直接消费的归一视图。
/// 归一绝不改写原始账目——这里只做「读 + 算」，所有写路径都在 `LedgerStore.Merchants`。
enum MerchantNormalization {

    /// 归一视图（App 层值类型）。
    struct Snapshot {
        let map: MerchantNormalizer.NormalizedMap
        /// 归一显示名 → 组内全部原始名（下钻反查用；单名恒等自身）。
        let originalsByDisplay: [String: Set<String>]

        /// 原始商户名的归一显示名（nil 透传；映射缺失时维持原始名）。
        func displayName(for original: String?) -> String? {
            guard let original else { return nil }
            return map.displayNameByOriginal[original] ?? original
        }

        /// 该归一显示名在组内是否并入了别名（行下披露「已含别名」用）。
        func aliasNames(forDisplay display: String) -> [String] {
            let originals = (originalsByDisplay[display] ?? []).subtracting([display])
            return originals.sorted { $0 < $1 }
        }

        /// 与给定显示名相关的建议（统计页提示条：只提醒本页商户名参与的对）。
        func suggestions(relatedTo displays: Set<String>) -> [MerchantNormalizer.MergeSuggestion] {
            map.suggestions.filter { displays.contains($0.nameA) || displays.contains($0.nameB) }
        }
    }

    /// 全部账目的唯一商户名概况（count 口径 = 全部账目笔数，只影响主名选举与建议排序）。
    static func usages(from transactions: [Transaction]) -> [MerchantNormalizer.Usage] {
        var byName: [String: (count: Int, latest: Date)] = [:]
        for txn in transactions {
            guard let name = txn.merchant, let key = Dedupe.merchantKey(name), !key.isEmpty else { continue }
            var entry = byName[name] ?? (0, .distantPast)
            entry.count += 1
            entry.latest = max(entry.latest, txn.transactionDate)
            byName[name] = entry
        }
        return byName.map { MerchantNormalizer.Usage(name: $0.key, count: $0.value.count,
                                                     latestDate: $0.value.latest) }
    }

    /// 构建归一视图。
    static func build(transactions: [Transaction], rules: [MerchantGroupRule]) -> Snapshot {
        let manualGroups = rules.filter { $0.kind == .merge }
            .map { MerchantNormalizer.ManualGroup(canonicalName: $0.canonicalName,
                                                  memberNames: $0.memberNames) }
        let excludedGroups = rules.filter { $0.kind == .split }.map(\.memberNames)
        return build(usages: usages(from: transactions),
                     manualGroups: manualGroups, excludedGroups: excludedGroups)
    }

    /// 纯函数薄包装（测试可用值类型直调）。
    static func build(usages: [MerchantNormalizer.Usage],
                      manualGroups: [MerchantNormalizer.ManualGroup],
                      excludedGroups: [[String]]) -> Snapshot {
        let map = MerchantNormalizer.build(usages: usages, manualGroups: manualGroups,
                                           excludedGroups: excludedGroups)
        var originalsByDisplay: [String: Set<String>] = [:]
        for (original, display) in map.displayNameByOriginal {
            originalsByDisplay[display, default: []].insert(original)
        }
        return Snapshot(map: map, originalsByDisplay: originalsByDisplay)
    }
}
