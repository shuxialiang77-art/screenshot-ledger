import Foundation
import SwiftData
import CryptoKit
import LedgerCore

/// 账单导入服务（T7）。
///
/// [Engineering Decision] 解析与落库都走**隔离 ModelContext**（自建、后台）：
/// 不触碰主 context 的未保存变更；批量 insert + 一次 save，失败 rollback 只影响导入本身
/// （Arena 方案 §六.5：避免对共享 context 直接 rollback 丢其他页面的未保存更改）。
/// 查重三层：①contentHash（行规范哈希，强）②Dedupe.fingerprint（平台|金额|商户|分钟，弱，
/// 与截图链路同口径）③文件内 seen 集合（同一文件重复行）。预览只标记，导入时全部重查。
enum ImportService {

    // MARK: 结果类型

    struct ImportPreview: Sendable {
        let summary: BillImporter.BillImportSummary
        /// 强重复：行规范哈希命中现有账目，或文件内完全相同（可信，自动跳过）
        let strongFlags: [Bool]
        /// 弱重复：Dedupe.fingerprint（平台|金额|商户|分钟）命中——可能同分钟同商户同金额的
        /// 两笔合法交易（Arena R1 §1），预览以「疑似重复」标识，导入时同样跳过但语义不同
        let weakFlags: [Bool]
        /// 预计可导入数（非强重复且非弱重复）
        var importableCount: Int {
            zip(strongFlags, weakFlags).filter { !$0 && !$1 }.count
        }
    }

    struct Outcome: Sendable {
        let imported: Int
        let duplicates: Int   // 数据库重复 + 文件内重复（不含解析阶段跳过行）
        let parseSkipped: Int
    }

    enum ImportError: LocalizedError {
        case readFailed
        case saveFailed
        case timeout

        var errorDescription: String? {
            switch self {
            case .readFailed: return "文件读取失败，请重新选择文件再试。"
            case .saveFailed: return "导入没有保存成功，请重试；若反复失败请检查手机存储空间。"
            case .timeout: return "解析时间过长已自动停止，请尝试拆分文件后重试。"
            }
        }
    }

    // MARK: 平台映射（弱指纹口径与截图链路一致）

    static func platform(for source: BillImporter.BillSource) -> PayPlatform {
        switch source {
        case .wechat: return .wechat
        case .alipay: return .alipay
        case .qianji, .icost: return .unknown
        }
    }

    /// 行收支语义 → 覆盖核对方向域（arena 复审采纳④：收入行不覆盖支出账目）。
    static func typeDomain(for kind: BillImporter.ImportedKind) -> TxnType {
        switch kind {
        case .income: return .income
        case .transfer: return .transfer
        case .expense, .ignored: return .expense
        }
    }

    /// 行规范哈希：来源|分钟时间|金额|商户key|商品|备注 的 SHA-256。
    /// 同一文件重复导入 → 全部强命中；不含截图（截图 contentHash 是文件哈希，语义不同不冲突）。
    /// 解析行/可编辑行两个重载共用同一口径（编辑后哈希随之变化）。

    /// 存量账目的弱指纹（现场计算）：手动记账链路不写 fingerprint 列，
    /// 导入查重对这类账目按 平台|金额|商户key|分钟 现场补算——
    /// 「用户已手工记过的账」再从账单导入时能被识别为重复（口径与截图链路一致）。
    static func fingerprint(of txn: Transaction, calendar: Calendar) -> String {
        if let stored = txn.fingerprint { return stored }
        return Dedupe.fingerprint(platform: txn.platform, amountCents: txn.amountCents,
                                  merchantKey: txn.merchantKey, date: txn.transactionDate,
                                  calendar: calendar)
    }

    // MARK: 解析 + 预览查重

    /// 后台解析并做预览查重。`shouldCancel` 注入 Task.isCancelled，逐行检查真取消。
    /// [Engineering Decision] 解析在**调用方任务内联执行**（不包 Task.detached）：
    /// detached 不继承取消信号，包一层会让 shouldCancel 永远 false（真取消失效）。
    /// 调用方（ImportView）用 Task.detached 发起，本函数因此天然运行在后台。
    static func parseAndMark(data: Data,
                             source: BillImporter.BillSource,
                             container: ModelContainer,
                             calendar: Calendar = BillImporter.fixedCalendar,
                             shouldCancel: @escaping @Sendable () -> Bool = { false }) async throws -> ImportPreview {
        let summary = try BillImporter.parse(data: data, source: source, calendar: calendar, shouldCancel: shouldCancel)

        // 隔离 context 只读现有指纹集（大批量一次 fetch，不做逐行查询）
        let context = ModelContext(container)
        var descriptor = FetchDescriptor<Transaction>()
        descriptor.fetchLimit = 0
        let txns = try context.fetch(descriptor)
        var hashes = Set<String>(), fingerprints = Set<String>()
        for txn in txns {
            if let h = txn.contentHash { hashes.insert(h) }
            fingerprints.insert(fingerprint(of: txn, calendar: calendar))
        }

        var seenHashes = Set<String>()
        var strongFlags: [Bool] = []
        var weakFlags: [Bool] = []
        let platform = platform(for: source)
        for row in summary.rows {
            let hash = contentHash(for: row, calendar: calendar)
            let fp = Dedupe.fingerprint(platform: platform, amountCents: row.amountCents,
                                        merchantKey: Dedupe.merchantKey(row.merchant),
                                        date: row.date, calendar: calendar)
            let isIntra = seenHashes.contains(hash)
            let isStrong = hashes.contains(hash) || isIntra
            let isWeak = !isStrong && fingerprints.contains(fp)
            seenHashes.insert(hash)
            strongFlags.append(isStrong)
            weakFlags.append(isWeak)
        }
        return ImportPreview(summary: summary, strongFlags: strongFlags, weakFlags: weakFlags)
    }

    // MARK: 预览行编辑（Stage 28：解析错误的兜底——预览可编辑/添加/删除）

    /// 预览阶段的可编辑行（值类型副本）。编辑后内容哈希/弱指纹随之变化，
    /// 查重标记由 `recomputeFlags` 重算；手动添加行 `sourceIndex == nil`。
    struct EditableRow: Identifiable, Equatable, Sendable {
        let id: UUID
        let sourceIndex: Int?
        var kind: BillImporter.ImportedKind
        var amountCents: Int64
        var date: Date
        var merchant: String?
        var item: String?
        var note: String?
        var accountName: String?
        var toAccountName: String?
        var sourceCategoryName: String?
        /// 用户手选分类（优先于 ImportCategoryMapper 自动映射）
        var categoryOverride: String?
        let source: BillImporter.BillSource
        let physicalLine: Int
        /// 大额不进预算（Stage 43）：编辑页可勾，仅支出行落库生效（收入/转账无预算语义）。
        var excludeFromBudget: Bool = false

        var isAdded: Bool { sourceIndex == nil }

        /// 落库用分类：手选优先，否则按来源分类名自动映射（与截图链路同一套映射表）
        func resolvedCategory() -> String? {
            if let categoryOverride { return categoryOverride }
            return ImportCategoryMapper.map(sourceCategoryName, kind: kind)
        }
    }

    /// 解析结果 → 可编辑行（顺序保持，id 稳定生成）。
    static func editableRows(from summary: BillImporter.BillImportSummary) -> [EditableRow] {
        summary.rows.map { row in
            EditableRow(id: UUID(), sourceIndex: row.id, kind: row.kind, amountCents: row.amountCents,
                        date: row.date, merchant: row.merchant, item: row.item, note: row.note,
                        accountName: row.accountName, toAccountName: row.toAccountName,
                        sourceCategoryName: row.sourceCategoryName, categoryOverride: nil,
                        source: row.source, physicalLine: row.physicalLine)
        }
    }

    /// 新建手动添加行（日期默认现在、金额待填）。
    static func newEditableRow(source: BillImporter.BillSource, date: Date) -> EditableRow {
        EditableRow(id: UUID(), sourceIndex: nil, kind: .expense, amountCents: 0, date: date,
                    merchant: nil, item: nil, note: nil, accountName: nil, toAccountName: nil,
                    sourceCategoryName: nil, categoryOverride: nil, source: source, physicalLine: 0)
    }

    /// 行内容哈希核心（来源|分钟|金额|商户key|商品|备注 的 SHA-256，与落库列同一口径）。
    static func contentHash(source: BillImporter.BillSource, amountCents: Int64, date: Date,
                            merchant: String?, item: String?, note: String?, calendar: Calendar) -> String {
        let minute = Dedupe.fingerprint(platform: .unknown, amountCents: amountCents,
                                        merchantKey: nil, date: date, calendar: calendar)
        let canonical = "import|\(source.rawValue)|\(minute)|\(amountCents)|"
            + (Dedupe.merchantKey(merchant) ?? "-") + "|"
            + (item ?? "-") + "|"
            + (note ?? "-")
        let digest = SHA256.hash(data: Data(canonical.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func contentHash(for row: BillImporter.ImportedBillRow, calendar: Calendar) -> String {
        contentHash(source: row.source, amountCents: row.amountCents, date: row.date,
                    merchant: row.merchant, item: row.item, note: row.note, calendar: calendar)
    }

    static func contentHash(for row: EditableRow, calendar: Calendar) -> String {
        contentHash(source: row.source, amountCents: row.amountCents, date: row.date,
                    merchant: row.merchant, item: row.item, note: row.note, calendar: calendar)
    }

    /// 编辑/添加/删除后重算查重标记（强=内容哈希命中库内或文件内已见；弱=指纹疑似）。
    /// 在调用方后台任务中执行（ModelContext 非主线程隔离）。
    static func recomputeFlags(rows: [EditableRow],
                               container: ModelContainer,
                               calendar: Calendar = BillImporter.fixedCalendar) throws -> (strong: [Bool], weak: [Bool]) {
        try reconcileFlagsAndCoverage(rows: rows, container: container,
                                      dismissedSourceIndices: [], calendar: calendar).flags
    }

    // MARK: 覆盖核对（Stage 41，docs/05 §2）

    /// 覆盖核对 + 查重标记一次算齐（同一份账本快照，两次消费）。
    ///
    /// - `flags`：既有强/弱重复标记（徽标用，口径不变）。
    /// - `coverage`：覆盖核对三元（覆盖行 / 疑似缺失候选 / 方向二「账本另有 N 笔」汇总）。
    ///   候选按用户拍板逐笔确认后走 `commit(rows:)`；**覆盖行不进提交集**——
    ///   覆盖判定的时间窗（±5 分钟）比 commit 的精确分钟去重宽，混入会产生重复落账。
    /// - `dismissedSourceIndices`：对账会话内记忆（用户删除/跳过行的来源行号），
    ///   复跑同账单时这些行不再进候选；映射为当前行位后传给纯函数。
    struct ReconcileResult: Sendable {
        let flags: (strong: [Bool], weak: [Bool])
        let coverage: CoverageCheck.Report
    }

    static func reconcileFlagsAndCoverage(rows: [EditableRow],
                                          container: ModelContainer,
                                          dismissedSourceIndices: Set<Int>,
                                          calendar: Calendar = BillImporter.fixedCalendar) throws -> ReconcileResult {
        let context = ModelContext(container)
        var descriptor = FetchDescriptor<Transaction>()
        descriptor.fetchLimit = 0
        let txns = try context.fetch(descriptor)
        var hashes = Set<String>(), fingerprints = Set<String>()
        for txn in txns {
            if let h = txn.contentHash { hashes.insert(h) }
            fingerprints.insert(fingerprint(of: txn, calendar: calendar))
        }
        var seenHashes = Set<String>()
        var strong: [Bool] = [], weak: [Bool] = []
        for row in rows {
            let hash = contentHash(for: row, calendar: calendar)
            let fp = Dedupe.fingerprint(platform: platform(for: row.source), amountCents: row.amountCents,
                                        merchantKey: Dedupe.merchantKey(row.merchant),
                                        date: row.date, calendar: calendar)
            let isIntra = seenHashes.contains(hash)
            let isStrong = hashes.contains(hash) || isIntra
            let isWeak = !isStrong && fingerprints.contains(fp)
            seenHashes.insert(hash)
            strong.append(isStrong)
            weak.append(isWeak)
        }

        // 覆盖核对：账本快照 + 账单行（行位即行 id，与预览数组对齐）
        let entries = txns.enumerated().map { index, txn in
            CoverageCheck.LedgerEntry(
                id: index, type: txn.type, platform: txn.platform,
                amountCents: txn.amountCents,
                merchantKey: txn.merchantKey ?? Dedupe.merchantKey(txn.merchant),
                contentHash: txn.contentHash, date: txn.transactionDate,
                excludeFromStats: txn.excludeFromStats ?? false)
        }
        let lines = rows.enumerated().map { position, row in
            CoverageCheck.BillLine(id: position, platform: platform(for: row.source),
                                   amountCents: row.amountCents, merchant: row.merchant,
                                   contentHash: contentHash(for: row, calendar: calendar),
                                   date: row.date,
                                   typeDomain: typeDomain(for: row.kind))
        }
        let dismissedLines = Set(rows.indices.filter { position in
            rows[position].sourceIndex.map { dismissedSourceIndices.contains($0) } ?? false
        })
        let billPlatform = rows.first.map { platform(for: $0.source) } ?? .unknown
        let coverage = CoverageCheck.check(billLines: lines, ledger: entries,
                                           billPlatform: billPlatform,
                                           dismissedLineIDs: dismissedLines)
        return ReconcileResult(flags: (strong, weak), coverage: coverage)
    }

    // MARK: 落库（可编辑行）

    /// 确认导入（可编辑行）：隔离 context 重查（预览后库可能变化，编辑后哈希也已变化）
    /// → 批量 insert → 一次 save → 失败回滚。分类 = 手选优先，否则自动映射。
    @discardableResult
    static func commit(rows: [EditableRow],
                       skippedCount: Int,
                       container: ModelContainer,
                       calendar: Calendar = BillImporter.fixedCalendar,
                       shouldCancel: @escaping @Sendable () -> Bool = { false }) async throws -> Outcome {
        // 内联在调用方任务里（不包 Task.detached，取消信号才能传入；调用方用 Task.detached 发起）
        let context = ModelContext(container)
        var descriptor = FetchDescriptor<Transaction>()
        descriptor.fetchLimit = 0
        let txns = try context.fetch(descriptor)
        var hashes = Set<String>(), fingerprints = Set<String>()
        for txn in txns {
            if let h = txn.contentHash { hashes.insert(h) }
            fingerprints.insert(fingerprint(of: txn, calendar: calendar))
        }

        var seen = Set<String>()
        var imported = 0
        var duplicates = 0
        for row in rows {
            if shouldCancel() { context.rollback(); throw CancellationError() }
            let hash = contentHash(for: row, calendar: calendar)
            let fp = Dedupe.fingerprint(platform: platform(for: row.source), amountCents: row.amountCents,
                                        merchantKey: Dedupe.merchantKey(row.merchant),
                                        date: row.date, calendar: calendar)
            // 文件内重复用 seen 强哈希（弱指纹会同分钟同额误杀合法交易，不用于文件内去重）
            let isIntra = seen.contains(hash)
            let isDb = hashes.contains(hash) || fingerprints.contains(fp)
            if isIntra || isDb {
                duplicates += 1
                continue
            }
            seen.insert(hash)
            hashes.insert(hash)
            fingerprints.insert(fp)

            let type: TxnType = (row.kind == .income) ? .income
                : (row.kind == .transfer) ? .transfer : .expense
            let txn = Transaction(
                type: type,
                amountCents: row.amountCents,
                categoryName: row.resolvedCategory(),
                merchant: row.merchant,
                note: [row.item, row.note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "｜"),
                transactionDate: row.date,
                source: .imported,
                platform: platform(for: row.source),
                excludeFromStats: row.kind == .ignored,
                excludeFromBudget: type == .expense && row.excludeFromBudget,
                accountName: row.accountName,
                toAccountName: row.toAccountName)
            txn.contentHash = hash
            txn.fingerprint = fp
            context.insert(txn)
            imported += 1
        }
        do {
            try context.save()
            return Outcome(imported: imported, duplicates: duplicates, parseSkipped: skippedCount)
        } catch {
            context.rollback()
            throw ImportError.saveFailed
        }
    }

    /// 旧入口兼容：解析结果直接提交（未编辑）。UI 走 commit(rows:)。
    @discardableResult
    static func commit(preview: ImportPreview,
                       container: ModelContainer,
                       calendar: Calendar = BillImporter.fixedCalendar,
                       shouldCancel: @escaping @Sendable () -> Bool = { false }) async throws -> Outcome {
        try await commit(rows: editableRows(from: preview.summary),
                         skippedCount: preview.summary.skipped.count,
                         container: container, calendar: calendar, shouldCancel: shouldCancel)
    }
}
