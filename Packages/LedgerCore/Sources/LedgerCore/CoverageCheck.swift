import Foundation

/// 账单覆盖核对（docs/05 §2，Stage 41）。
///
/// 官方账单是比对基准，产出「覆盖 / 缺失 / 汇总」三元：
/// - **已覆盖**：账单行能在账本里找到匹配。两层匹配，任一命中即覆盖：
///   ①行内容哈希精确相等（同一账单已导入/已补录的强指纹，App 层以 SHA-256 计算、此处只比字符串）；
///   ②平台|金额|商户 key|收支方向 相等且时间差在容忍窗内——这是既有「精确分钟弱指纹」
///   （`Dedupe.fingerprint`）的严格超集（同一分钟=Δt 0–60s 必然在窗内），并容忍跨零点
///   （23:58 的扣款与次日 00:02 入账的同一笔）。手动账无指纹列时调用方按同组字段现场补算
///   （既有「现场指纹」语义），与本层同一口径，无需特判。
/// - **疑似缺失**：找不到匹配 → 补漏候选。App 层逐笔确认（可编辑）后走既有 commit 落账。
/// - **汇总（方向二）**：账期内账本有而账单没有的该平台支出笔数。用户已拍板「单向补漏 + 一行
///   汇总」：绝不逐笔打扰、绝不自动删改（现金/其他渠道消费属正常）。
///
/// 匹配纪律（arena 复审采纳项，2026-12-10）：
/// - **双边一对一消费**：账单行按稳定源顺序逐条处理；账目只可消费一次；同窗多账目取
///   **时间差最小**者（平局取小 id）——结果稳定可复现，不受集合遍历顺序影响。
/// - **文件内重复行先匹配后折叠**：与更早行同内容哈希的行**先尝试匹配账本**，确无可匹配
///   账目才折叠进覆盖组——真实账单里「同商户连刷两笔同额」若账本也记了两笔，第二行必须命中
///   第二笔账目，而不是被折叠吞掉、把该账目错算进方向二。折叠为覆盖组（而非候选）是因为
///   无账目可匹配时它在 commit 必被文件内去重拦下，列候选只会让「补录 N 笔」虚高。
/// - **收支方向进匹配键**：收入行不覆盖支出账目、转账行只对转账账目（同平台同额同时刻的
///   收/支各计各的）。
/// - 覆盖判定可以比导入去重（精确分钟）宽：**覆盖行不会进入补录提交集**，窗口放宽不会造成
///   重复落账；反过来「缺失」候选必然连精确分钟都不命中，commit 复查也不会误拦。
/// - 部分退款行沿用 Stage 29 口径：解析层已把行金额改写为净额，本模块按净额对净额匹配。
/// - 中性行（收/支「/」）与白名单外状态在解析层已跳过，不会出现在账单行里。
/// - 幂等：补录后复跑，新账目（带内容哈希/字段）自然命中覆盖，缺失数相应减少。
public enum CoverageCheck {

    /// 覆盖匹配依据（UI 据此区分「精确命中」与「时间近似」）。
    public enum MatchKind: String, Equatable, Sendable {
        /// ①行内容哈希精确相等（同一账单复跑/已导入）。
        case contentHash
        /// ②字段+时间窗（含精确分钟指纹相等；窗口内可能对应时间相近的另一笔）。
        case fieldWindow
        /// 文件内重复行折叠（与更早的行同内容哈希且无账目可匹配；commit 必拦）。
        case intraFileDuplicate
    }

    /// 账单行快照（来自解析结果；`contentHash` 由 App 层按行规范哈希预算好传入）。
    public struct BillLine: Equatable, Sendable {
        /// 稳定行标识（对应 `ImportedBillRow.id` / `EditableRow` 的来源行号）。
        public let id: Int
        public let platform: PayPlatform
        /// 恒为正（部分退款行已按净额改写）。
        public let amountCents: Int64
        /// 原始商户/交易对方；模块内经 `Dedupe.merchantKey` 归一后参与匹配。
        public let merchant: String?
        public let contentHash: String?
        public let date: Date
        /// 收支方向域：expense/ignored→.expense、income→.income、transfer→.transfer。
        public let typeDomain: TxnType

        public init(id: Int, platform: PayPlatform, amountCents: Int64,
                    merchant: String?, contentHash: String?, date: Date,
                    typeDomain: TxnType) {
            self.id = id
            self.platform = platform
            self.amountCents = amountCents
            self.merchant = merchant
            self.contentHash = contentHash
            self.date = date
            self.typeDomain = typeDomain
        }
    }

    /// 账本快照条目（值类型，不依赖 SwiftData）。
    public struct LedgerEntry: Equatable, Sendable {
        /// 调用方稳定标识（匹配消费以本 id 记账，模块内只做集合运算）。
        public let id: Int
        public let type: TxnType
        public let platform: PayPlatform
        public let amountCents: Int64
        /// 调用方按 `Dedupe.merchantKey` 口径给出的商户 key（nil = 无商户）。
        public let merchantKey: String?
        public let contentHash: String?
        public let date: Date
        /// 「不计收支」的账目不参与方向二汇总计数（避免零钱理财类噪声抬高 N）。
        public let excludeFromStats: Bool

        public init(id: Int, type: TxnType, platform: PayPlatform, amountCents: Int64,
                    merchantKey: String?, contentHash: String?, date: Date,
                    excludeFromStats: Bool = false) {
            self.id = id
            self.type = type
            self.platform = platform
            self.amountCents = amountCents
            self.merchantKey = merchantKey
            self.contentHash = contentHash
            self.date = date
            self.excludeFromStats = excludeFromStats
        }
    }

    /// 核对结果：已覆盖行 id 集（含匹配依据）/ 疑似缺失（补漏候选）行 id 集 / 方向二汇总计数。
    public struct Report: Equatable, Sendable {
        public let coveredLineIDs: Set<Int>
        public let missingLineIDs: Set<Int>
        /// 「账本另有 N 笔不在本账单内」的 N（0 = 不显示该行）。
        public let ledgerOnlyCount: Int
        /// 已覆盖行的匹配依据（UI 用它区分精确命中与时间近似；未列出的行不在覆盖组）。
        public let coveredMatchKinds: [Int: MatchKind]

        public var coveredCount: Int { coveredLineIDs.count }
        public var missingCount: Int { missingLineIDs.count }

        public init(coveredLineIDs: Set<Int>, missingLineIDs: Set<Int>, ledgerOnlyCount: Int,
                    coveredMatchKinds: [Int: MatchKind] = [:]) {
            self.coveredLineIDs = coveredLineIDs
            self.missingLineIDs = missingLineIDs
            self.ledgerOnlyCount = ledgerOnlyCount
            self.coveredMatchKinds = coveredMatchKinds
        }
    }

    /// 默认时间容忍窗：5 分钟。覆盖「同一分钟」精确指纹与跨零点的支付/入账时刻差。
    /// [Engineering Decision] 支付成功页时刻与账单「交易时间」的实测偏差在分钟级，
    /// 5 分钟足以容忍跨零点扣款又不至于把同店先后两笔小额消费连起来。
    public static let defaultTimeTolerance: TimeInterval = 300

    /// 字段匹配键：平台|金额|商户key|收支方向。
    private struct FieldKey: Hashable {
        let platform: PayPlatform
        let amountCents: Int64
        let merchantKey: String?
        let typeDomain: TxnType
    }

    /// 核对。`dismissedLineIDs` = 对账会话内记忆：用户已删除/跳过的行不再进候选
    /// （但其匹配仍会计入消费，避免同字段兄弟行被误放行）。
    public static func check(billLines: [BillLine],
                             ledger: [LedgerEntry],
                             billPlatform: PayPlatform,
                             dismissedLineIDs: Set<Int> = [],
                             timeTolerance: TimeInterval = defaultTimeTolerance) -> Report {
        // 索引：内容哈希 → 账目下标；字段键 → 账目下标
        var byHash: [String: [Int]] = [:]
        var byField: [FieldKey: [Int]] = [:]
        for (index, entry) in ledger.enumerated() {
            if let hash = entry.contentHash {
                byHash[hash, default: []].append(index)
            }
            let key = FieldKey(platform: entry.platform, amountCents: entry.amountCents,
                               merchantKey: entry.merchantKey, typeDomain: entry.type)
            byField[key, default: []].append(index)
        }

        var consumed = Set<Int>()     // 已被某账单行匹配的账目（一账目只配一行）
        var covered = Set<Int>()
        var missing = Set<Int>()
        var kinds: [Int: MatchKind] = [:]
        var earlierLineHashes = Set<String>()   // 更早行见过的内容哈希（处理完当前行才登记）

        for line in billLines {
            let lineKey = Dedupe.merchantKey(line.merchant)
            let fieldKey = FieldKey(platform: line.platform, amountCents: line.amountCents,
                                    merchantKey: lineKey, typeDomain: line.typeDomain)
            var matched: Int? = nil
            var kind: MatchKind? = nil
            var isFileDup = false
            // ① 行内容哈希精确匹配
            if let hash = line.contentHash {
                isFileDup = earlierLineHashes.contains(hash)
                if let hit = byHash[hash]?.first(where: { !consumed.contains($0) }) {
                    matched = hit
                    kind = .contentHash
                }
            }
            // ② 字段 + 时间窗：同窗多账目取时间差最小（平局取小 id），结果稳定可复现
            if matched == nil, let candidates = byField[fieldKey] {
                let lineDate = line.date
                matched = candidates
                    .filter { !consumed.contains($0)
                        && abs(ledger[$0].date.timeIntervalSince(lineDate)) <= timeTolerance }
                    .min { a, b in
                        let da = abs(ledger[a].date.timeIntervalSince(lineDate))
                        let db = abs(ledger[b].date.timeIntervalSince(lineDate))
                        return da == db ? a < b : da < db
                    }
                if matched != nil { kind = .fieldWindow }
            }
            // ③ 文件内重复行折叠：仅在确无可匹配账目时（有账目则上面已命中）。
            //    折叠为覆盖组而非候选：commit 的文件内去重必拦它，列候选只会虚高「补录 N 笔」。
            if matched == nil, isFileDup {
                covered.insert(line.id)
                kinds[line.id] = .intraFileDuplicate
                if let hash = line.contentHash { earlierLineHashes.insert(hash) }
                continue
            }
            if let entryIndex = matched {
                consumed.insert(entryIndex)
                covered.insert(line.id)
                kinds[line.id] = kind ?? .fieldWindow
            } else if !dismissedLineIDs.contains(line.id) {
                missing.insert(line.id)
            }
            if let hash = line.contentHash { earlierLineHashes.insert(hash) }
        }

        // 方向二（一行汇总）：账期内该平台、账本有而账单没有的支出笔数。
        // 「不计收支」（excludeFromStats）不计入——汇总行安抚的是「漏记恐惧」，
        // 理财/不计收支类条目不该出现在这个数里。
        var ledgerOnlyCount = 0
        if let start = billLines.map(\.date).min() {
            let end = billLines.map(\.date).max() ?? start
            for (index, entry) in ledger.enumerated() where !consumed.contains(index) {
                guard entry.type == .expense,
                      entry.platform == billPlatform,
                      !entry.excludeFromStats,
                      entry.date >= start, entry.date <= end else { continue }
                ledgerOnlyCount += 1
            }
        }

        return Report(coveredLineIDs: covered, missingLineIDs: missing,
                      ledgerOnlyCount: ledgerOnlyCount, coveredMatchKinds: kinds)
    }

    /// 判断该行是否为「与更早的行同内容哈希」的文件内重复（首次出现的同哈希行不算）。
    private static func isFirstSeenDuplicate(hash: String, line: BillLine, billLines: [BillLine]) -> Bool {
        billLines.prefix { $0.id != line.id }.contains { $0.contentHash == hash }
    }
}
