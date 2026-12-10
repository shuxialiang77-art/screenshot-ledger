import Foundation
import SwiftData
import LedgerCore

/// JSON 全量备份 / 恢复（优化点 #10）：本机 App 没有云，可恢复的本地备份必须是一等公民。
///
/// 覆盖：Transaction / Budget / MerchantRule / Account（v2 起含账户；分类是系统种子，不备份）。
/// v2 新增：账户清单 + 账目的 accountName / toAccountName。v3 新增：定期账单模板 +
/// 账目的定期溯源字段（Stage 17）。v4 新增：储蓄计划（Stage 18）。v5 新增：计划的具体银行 /
/// 目标金额 + 实际存入记录（储蓄计划细化）。v6 新增：计划的主计划标记 isPrimary（主计划轮）。
/// v7 新增：账目的可报销标记 isReimbursable（T5 账单处理；旧备份无此键 → 解码 nil = false）。
/// v8 新增：心情打卡记录 moodRecords（T6 心情打卡；旧备份无此键 → 解码 nil = 空数组）。
/// v9 新增：愿望清单 wishes + 省入记录 wishDeposits（首页「为愿望攒钱」；旧备份无此键 → nil 跳过）。
/// v10 新增：专项集合 collections + 账目的集合归属 collectionUUID（Stage 30；旧备份无此键 → 不触碰本机现值）。
/// v11 新增：商户归一映射 merchantGroupRules（Stage 42；旧备份无此键 → nil 跳过，本机现值保留）。
/// v12 新增：账目的大额不进预算标记 excludeFromBudget（Stage 43；旧备份无此键 → 不触碰本机现值）。
/// v13 新增：账目的安全可花手动标记 includeInSafeToSpend（Stage 44；旧备份无此键 → 不触碰本机现值）。
/// 恢复策略 = 按 uuid 合并（已有则更新，没有则插入），绝不静默删除用户数据；旧版 v1–v5 备份仍可恢复，
/// 恢复后统一跑 ensurePrimary 保证恰有一个主计划（旧备份无此字段 → 最早创建者为主，不动任何资金）。
enum BackupStore {

    static let formatVersion = 13
    /// 兼容的历史版本集合（v1 = 无账户字段；v2 = 无定期账单；v3 = 无储蓄计划；v4 = 无存入记录；v5 = 无主计划标记）。
    static let supportedVersions: Set<Int> = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13]

    // MARK: - 序列化模型

    struct Backup: Codable {
        var formatVersion: Int
        var exportedAt: Date
        var transactions: [TxnDTO]
        var budgets: [BudgetDTO]
        var merchantRules: [RuleDTO]
        /// v2 起存在；v1 备份没有此键，解码为 nil。
        var accounts: [AccountDTO]?
        /// v3 起存在；旧备份没有此键，解码为 nil。
        var recurringBills: [BillDTO]?
        /// v4 起存在；旧备份没有此键，解码为 nil。
        var savingsPlans: [SavingsPlanDTO]?
        /// v5 起存在；旧备份没有此键，解码为 nil。
        var savingsContributions: [SavingsContributionDTO]?
        /// v8 起存在：心情打卡记录；旧备份没有此键，解码为 nil = 无心情数据。
        var moodRecords: [MoodDTO]?
        /// v9 起存在：愿望清单 + 省入记录；旧备份没有此键，解码为 nil = 无愿望数据。
        var wishes: [WishDTO]?
        var wishDeposits: [WishDepositDTO]?
        /// v10 起存在：专项集合；旧备份没有此键，解码为 nil。
        var collections: [CollectionDTO]?
        /// v11 起存在：商户归一映射（Stage 42）；旧备份没有此键，解码为 nil。
        var merchantGroupRules: [MerchantGroupRuleDTO]?
    }

    struct MerchantGroupRuleDTO: Codable {
        var uuid: UUID
        var kind: String                 // MerchantGroupRuleKind（merge / split）
        var canonicalName: String
        var memberNames: [String]
        var createdAt: Date
    }

    struct CollectionDTO: Codable {
        var uuid: UUID
        var name: String
        var symbol: String?
        var note: String?
        var startDate: Date?
        var endDate: Date?
        var budgetCents: Int64?
        var pinnedToHome: Bool?
        var createdAt: Date
        var updatedAt: Date
    }

    struct WishDTO: Codable {
        var uuid: UUID
        var name: String
        var targetCents: Int64
        var symbol: String?
        var note: String?
        var deadline: Date?
        var createdAt: Date
        var updatedAt: Date
        var archivedAt: Date?
    }

    struct WishDepositDTO: Codable {
        var uuid: UUID
        var wishUUID: UUID
        var amountCents: Int64
        var depositedAt: Date
        var note: String?
        var createdAt: Date
    }

    struct MoodDTO: Codable {
        var dayKey: String          // "yyyy-MM-dd"
        var moodRaw: String         // MoodType
        var createdAt: Date
        var updatedAt: Date
    }

    struct TxnDTO: Codable {
        var uuid: UUID
        var type: String
        var amountCents: Int64
        var categoryName: String?
        var merchant: String?
        var note: String?
        var transactionDate: Date
        var createdAt: Date
        var updatedAt: Date
        var source: String
        var platform: String
        var ocrAmountConfidence: Double?
        var contentHash: String?
        var fingerprint: String?
        var isRefund: Bool
        var excludeFromStats: Bool
        var relatedTransactionId: UUID?
        var accountName: String?
        var toAccountName: String?
        /// v3 起存在；定期账单自动入账的溯源字段，旧备份解码为 nil。
        var recurringBillUUID: UUID?
        var recurringOccurrenceKey: String?
        var recurringBillName: String?
        /// v7 起存在：可报销标记；旧备份解码为 nil = false。
        var isReimbursable: Bool?
        /// v10 起存在：所属专项（nil = 日常）。旧备份没有此键。
        var collectionUUID: UUID?
        /// v12 起存在：大额不进预算标记（Stage 43）。旧备份没有此键 → 解码 nil = 不触碰本机现值。
        var excludeFromBudget: Bool?
        /// v13 起存在：安全可花手动标记（Stage 44，三态：nil 推断 / true 计入 / false 旁路）。
        /// 旧备份没有此键 → 解码 nil = 不触碰本机现值。
        var includeInSafeToSpend: Bool?
    }

    struct BillDTO: Codable {
        var uuid: UUID
        var name: String
        var amountCents: Int64
        var categoryName: String?
        var accountName: String?
        var note: String?
        var frequency: String
        var weekday: Int?
        var dayOfMonth: Int?
        var month: Int?
        var startDate: Date
        var endDate: Date?
        var status: String
        var effectiveFrom: Date
        var skippedKeys: [String]?
        var pausedAt: Date?
        var createdAt: Date
        var updatedAt: Date
    }

    struct SavingsPlanDTO: Codable {
        var uuid: UUID
        var name: String
        var monthlyCents: Int64
        var initialCents: Int64
        var startDate: Date
        var totalMonths: Int
        var strategy: String
        var tier: String
        /// v5 起存在：具体银行（SavingsBank.rawValue）；旧备份解码为 nil → 仍走旧档位。
        var bank: String?
        /// v5 起存在：储蓄目标金额（分）；可选。
        var targetCents: Int64?
        /// 利率快照（Arena R2 P1-6）；旧 v4 备份无此键，解码为 nil → 恢复后按档位重算。
        var demandRateBp: Int?
        var newDepositRateBp: Int?
        var rolloverRateBp: Int?
        /// v6 起存在：主计划标记；旧备份解码为 nil → 恢复后由 ensurePrimary 补齐。
        var isPrimary: Bool?
        var createdAt: Date
        var updatedAt: Date
    }

    /// 实际存入记录（v5）。按 uuid 合并；planUUID 指向不存在的计划时跳过（孤儿防护，Arena 12.2）。
    struct SavingsContributionDTO: Codable {
        var uuid: UUID
        var planUUID: UUID
        var amountCents: Int64
        var contributionDate: Date
        var note: String?
        var createdAt: Date
    }

    struct BudgetDTO: Codable {
        var uuid: UUID
        var monthKey: String
        var amountCents: Int64
        var categoryName: String?
    }

    struct RuleDTO: Codable {
        var merchantKey: String
        var categoryName: String
        var hitCount: Int
        var updatedAt: Date
    }

    struct AccountDTO: Codable {
        var uuid: UUID
        var name: String
        var symbol: String
        var sortOrder: Int
        var isSystem: Bool
        var isHidden: Bool
        var initialBalanceCents: Int64
    }

    // MARK: - 导出

    static func export(transactions: [Transaction], budgets: [Budget], rules: [MerchantRule],
                       accounts: [Account], recurringBills: [RecurringBill] = [],
                       savingsPlans: [SavingsPlan] = [],
                       savingsContributions: [SavingsContribution] = [],
                       moodRecords: [MoodRecord] = [],
                       wishes: [Wish] = [], wishDeposits: [WishDeposit] = [],
                       collections: [SpendingCollection] = [],
                       merchantGroupRules: [MerchantGroupRule] = []) -> URL? {
        let backup = Backup(
            formatVersion: formatVersion,
            exportedAt: Date(),
            transactions: transactions.map { txn in
                TxnDTO(uuid: txn.uuid, type: txn.typeRaw, amountCents: txn.amountCents,
                       categoryName: txn.categoryName, merchant: txn.merchant, note: txn.note,
                       transactionDate: txn.transactionDate, createdAt: txn.createdAt,
                       updatedAt: txn.updatedAt, source: txn.sourceRaw, platform: txn.platformRaw,
                       ocrAmountConfidence: txn.ocrAmountConfidence, contentHash: txn.contentHash,
                       fingerprint: txn.fingerprint, isRefund: txn.isRefund,
                       excludeFromStats: txn.isExcludedFromStats,
                       relatedTransactionId: txn.relatedTransactionId,
                       accountName: txn.accountName, toAccountName: txn.toAccountName,
                       recurringBillUUID: txn.recurringBillUUID,
                       recurringOccurrenceKey: txn.recurringOccurrenceKey,
                       recurringBillName: txn.recurringBillName,
                       isReimbursable: txn.isReimbursable,
                       collectionUUID: txn.collectionUUID,
                       excludeFromBudget: txn.excludeFromBudget,
                       includeInSafeToSpend: txn.includeInSafeToSpend)
            },
            budgets: budgets.map { BudgetDTO(uuid: $0.uuid, monthKey: $0.monthKey,
                                             amountCents: $0.amountCents, categoryName: $0.categoryName) },
            merchantRules: rules.map { RuleDTO(merchantKey: $0.merchantKey, categoryName: $0.categoryName,
                                               hitCount: $0.hitCount, updatedAt: $0.updatedAt) },
            accounts: accounts.map { AccountDTO(uuid: $0.uuid, name: $0.name, symbol: $0.symbol,
                                                sortOrder: $0.sortOrder, isSystem: $0.isSystem,
                                                isHidden: $0.isHidden,
                                                initialBalanceCents: $0.initialBalanceCents) },
            recurringBills: recurringBills.map { bill in
                BillDTO(uuid: bill.uuid, name: bill.name, amountCents: bill.amountCents,
                        categoryName: bill.categoryName, accountName: bill.accountName,
                        note: bill.note, frequency: bill.frequencyRaw,
                        weekday: bill.weekday, dayOfMonth: bill.dayOfMonth, month: bill.month,
                        startDate: bill.startDate, endDate: bill.endDate,
                        status: bill.statusRaw, effectiveFrom: bill.effectiveFrom,
                        skippedKeys: bill.skippedKeys, pausedAt: bill.pausedAt,
                        createdAt: bill.createdAt, updatedAt: bill.updatedAt)
            },
            savingsPlans: savingsPlans.map { plan in
                SavingsPlanDTO(uuid: plan.uuid, name: plan.name,
                               monthlyCents: plan.monthlyCents, initialCents: plan.initialCents,
                               startDate: plan.startDate, totalMonths: plan.totalMonths,
                               strategy: plan.strategyRaw, tier: plan.tierRaw,
                               bank: plan.bankRaw, targetCents: plan.targetCents,
                               demandRateBp: plan.demandRateBpSnapshot,
                               newDepositRateBp: plan.newDepositRateBpSnapshot,
                               rolloverRateBp: plan.rolloverRateBpSnapshot,
                               isPrimary: plan.isPrimary,
                               createdAt: plan.createdAt, updatedAt: plan.updatedAt)
            },
            savingsContributions: savingsContributions.map { contribution in
                SavingsContributionDTO(uuid: contribution.uuid, planUUID: contribution.planUUID,
                                        amountCents: contribution.amountCents,
                                        contributionDate: contribution.contributionDate,
                                        note: contribution.note, createdAt: contribution.createdAt)
            },
            moodRecords: moodRecords.map { record in
                MoodDTO(dayKey: record.dayKey, moodRaw: record.moodRaw,
                        createdAt: record.createdAt, updatedAt: record.updatedAt)
            },
            wishes: wishes.map { wish in
                WishDTO(uuid: wish.uuid, name: wish.name, targetCents: wish.targetCents,
                        symbol: wish.symbol, note: wish.note, deadline: wish.deadline,
                        createdAt: wish.createdAt, updatedAt: wish.updatedAt,
                        archivedAt: wish.archivedAt)
            },
            wishDeposits: wishDeposits.map { deposit in
                WishDepositDTO(uuid: deposit.uuid, wishUUID: deposit.wishUUID,
                               amountCents: deposit.amountCents,
                               depositedAt: deposit.depositedAt,
                               note: deposit.note, createdAt: deposit.createdAt)
            },
            collections: collections.map { collection in
                CollectionDTO(uuid: collection.uuid, name: collection.name,
                              symbol: collection.symbol, note: collection.note,
                              startDate: collection.startDate, endDate: collection.endDate,
                              budgetCents: collection.budgetCents, pinnedToHome: collection.pinnedToHome,
                              createdAt: collection.createdAt, updatedAt: collection.updatedAt)
            },
            merchantGroupRules: merchantGroupRules.map { rule in
                MerchantGroupRuleDTO(uuid: rule.uuid, kind: rule.kindRaw,
                                     canonicalName: rule.canonicalName,
                                     memberNames: rule.memberNames, createdAt: rule.createdAt)
            })

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyyMMdd-HHmm"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("记账备份-\(formatter.string(from: Date())).json")
        do {
            let data = try encoder.encode(backup)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return url
        } catch {
            return nil
        }
    }

    // MARK: - 解析（预览 + 恢复共用）

    static func decode(_ data: Data) -> Backup? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let backup = try? decoder.decode(Backup.self, from: data),
              supportedVersions.contains(backup.formatVersion) else { return nil }
        return backup
    }

    /// 恢复摘要行：「账目 128 笔 · 预算 3 条 · 商户记忆 12 条 · 账户 4 个 · 定期账单 2 条（2026-09-01 导出）」。
    static func summary(of backup: Backup) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        let accountPart = backup.accounts.map { " · 账户 \($0.count) 个" } ?? ""
        let billPart = backup.recurringBills.map { " · 定期账单 \($0.count) 条" } ?? ""
        let planPart = backup.savingsPlans.map { " · 储蓄计划 \($0.count) 个" } ?? ""
        let contributionPart = backup.savingsContributions.map { " · 存入记录 \($0.count) 笔" } ?? ""
        let moodPart = backup.moodRecords.map { " · 心情 \($0.count) 天" } ?? ""
        let wishPart = backup.wishes.map { " · 愿望 \($0.count) 个" } ?? ""
        let wishDepositPart = backup.wishDeposits.map { " · 省入 \($0.count) 笔" } ?? ""
        let collectionPart = backup.collections.flatMap { $0.isEmpty ? nil : " · 专项 \($0.count) 个" } ?? ""
        // 商户归一映射按类披露（Arena 复审 P1-6）：拆开/不再提醒也是用户决策，同样进备份。
        var merchantGroupPart = ""
        if let rules = backup.merchantGroupRules, !rules.isEmpty {
            let merges = rules.filter { $0.kind == MerchantGroupRuleKind.merge.rawValue }.count
            let splits = rules.count - merges
            merchantGroupPart = " · 商户合并 \(merges) 条" + (splits > 0 ? " · 拆开 \(splits) 条" : "")
        }
        return "账目 \(backup.transactions.count) 笔 · 预算 \(backup.budgets.count) 条 · "
            + "商户记忆 \(backup.merchantRules.count) 条\(accountPart)\(billPart)\(planPart)\(contributionPart)\(moodPart)\(wishPart)\(wishDepositPart)\(collectionPart)\(merchantGroupPart)"
            + "（\(formatter.string(from: backup.exportedAt)) 导出）"
    }

    /// 恢复结果。`orphanedCollectionReferences` = 引用了「备份与本机都不存在的专项」而被归回日常的账目数，
    /// 由设置页如实展示（不静默）。`saveFailed` = 最终落库失败（已回滚，库保持原样），调用方必须如实报错
    /// 而不是把内存中的半成品当作已恢复（Arena 复审 P0-3）。
    struct RestoreReport: Equatable {
        var inserted = 0
        var updated = 0
        var orphanedCollectionReferences = 0
        var saveFailed = false
    }

    /// 按 uuid 合并恢复：已存在的整条更新，缺失的插入。返回（新增, 更新）笔数（兼容包装）。
    @discardableResult
    static func restore(_ backup: Backup, context: ModelContext) -> (inserted: Int, updated: Int) {
        let report = restoreReported(backup, context: context)
        return (report.inserted, report.updated)
    }

    @discardableResult
    static func restoreReported(_ backup: Backup, context: ModelContext) -> RestoreReport {
        var inserted = 0, updated = 0

        // v10 起含专项。先合并专项，再合并账目——账目的集合引用才能在后面被正确解析。
        // 旧备份没有此键（nil），跳过即可。
        let existingCollections = (try? context.fetch(FetchDescriptor<SpendingCollection>())) ?? []
        var collectionByUUID = Dictionary(uniqueKeysWithValues: existingCollections.map { ($0.uuid, $0) })
        for dto in backup.collections ?? [] {
            if let collection = collectionByUUID[dto.uuid] {
                collection.name = dto.name
                collection.symbol = dto.symbol
                collection.note = dto.note
                collection.startDate = dto.startDate
                collection.endDate = dto.endDate
                collection.budgetCents = dto.budgetCents
                collection.pinnedToHome = dto.pinnedToHome
                collection.updatedAt = Date()
                updated += 1
            } else {
                let collection = SpendingCollection(id: dto.uuid, name: dto.name, symbol: dto.symbol,
                                                    note: dto.note, startDate: dto.startDate,
                                                    endDate: dto.endDate, budgetCents: dto.budgetCents,
                                                    pinnedToHome: dto.pinnedToHome, createdAt: dto.createdAt)
                collection.updatedAt = dto.updatedAt
                context.insert(collection)
                collectionByUUID[dto.uuid] = collection
                inserted += 1
            }
        }
        let existing = (try? context.fetch(FetchDescriptor<Transaction>())) ?? []
        var byUUID = Dictionary(uniqueKeysWithValues: existing.map { ($0.uuid, $0) })

        for dto in backup.transactions {
            if let txn = byUUID[dto.uuid] {
                txn.typeRaw = dto.type
                txn.amountCents = dto.amountCents
                txn.categoryName = dto.categoryName
                txn.merchant = dto.merchant
                txn.merchantKey = Dedupe.merchantKey(dto.merchant)
                txn.note = dto.note
                txn.transactionDate = dto.transactionDate
                txn.sourceRaw = dto.source
                txn.platformRaw = dto.platform
                txn.ocrAmountConfidence = dto.ocrAmountConfidence
                txn.contentHash = dto.contentHash
                txn.fingerprint = dto.fingerprint
                txn.isRefund = dto.isRefund
                txn.excludeFromStats = dto.excludeFromStats ? true : nil
                txn.relatedTransactionId = dto.relatedTransactionId
                txn.accountName = dto.accountName
                txn.toAccountName = dto.toAccountName
                txn.recurringBillUUID = dto.recurringBillUUID
                txn.recurringOccurrenceKey = dto.recurringOccurrenceKey
                txn.recurringBillName = dto.recurringBillName
                txn.isReimbursable = dto.isReimbursable ?? nil
                // v10 起备份里才有集合归属；v9 及更早的备份没有这个字段 → 保留本机现值，不抹成日常。
                if backup.formatVersion >= 10 { txn.collectionUUID = dto.collectionUUID }
                // v12 起备份里才有大额不进预算标记；更早的备份没有此键 → 保留本机现值，不抹掉标记。
                if backup.formatVersion >= 12 { txn.excludeFromBudget = dto.excludeFromBudget ?? nil }
                // v13 起备份里才有安全可花手动标记；更早的备份没有此键 → 保留本机现值。
                if backup.formatVersion >= 13 { txn.includeInSafeToSpend = dto.includeInSafeToSpend }
                txn.updatedAt = Date()
                updated += 1
            } else {
                let txn = Transaction(id: dto.uuid, type: TxnType(rawValue: dto.type) ?? .expense,
                                      amountCents: dto.amountCents, categoryName: dto.categoryName,
                                      merchant: dto.merchant, note: dto.note,
                                      transactionDate: dto.transactionDate,
                                      source: TxnSource(rawValue: dto.source) ?? .manual,
                                      platform: PayPlatform(rawValue: dto.platform) ?? .unknown,
                                      ocrAmountConfidence: dto.ocrAmountConfidence,
                                      contentHash: dto.contentHash, fingerprint: dto.fingerprint,
                                      isRefund: dto.isRefund, excludeFromStats: dto.excludeFromStats,
                                      excludeFromBudget: dto.excludeFromBudget ?? false,
                                      relatedTransactionId: dto.relatedTransactionId,
                                      accountName: dto.accountName,
                                      toAccountName: dto.toAccountName,
                                      recurringBillUUID: dto.recurringBillUUID,
                                      recurringOccurrenceKey: dto.recurringOccurrenceKey,
                                      recurringBillName: dto.recurringBillName,
                                      isReimbursable: dto.isReimbursable ?? false,
                                      collectionUUID: dto.collectionUUID,
                                      includeInSafeToSpend: dto.includeInSafeToSpend)
                txn.createdAt = dto.createdAt
                context.insert(txn)
                byUUID[dto.uuid] = txn
                inserted += 1
            }
        }

        let existingBudgets = (try? context.fetch(FetchDescriptor<Budget>())) ?? []
        var budgetByUUID = Dictionary(uniqueKeysWithValues: existingBudgets.map { ($0.uuid, $0) })
        for dto in backup.budgets {
            if let budget = budgetByUUID[dto.uuid] {
                budget.monthKey = dto.monthKey
                budget.amountCents = dto.amountCents
                budget.categoryName = dto.categoryName
                updated += 1
            } else {
                let budget = Budget(id: dto.uuid, monthKey: dto.monthKey,
                                    amountCents: dto.amountCents, categoryName: dto.categoryName)
                context.insert(budget)
                budgetByUUID[dto.uuid] = budget
                inserted += 1
            }
        }

        let existingRules = (try? context.fetch(FetchDescriptor<MerchantRule>())) ?? []
        var ruleByKey = Dictionary(uniqueKeysWithValues: existingRules.map { ($0.merchantKey, $0) })
        for dto in backup.merchantRules {
            if let rule = ruleByKey[dto.merchantKey] {
                rule.categoryName = dto.categoryName
                rule.hitCount = max(rule.hitCount, dto.hitCount)
                rule.updatedAt = max(rule.updatedAt, dto.updatedAt)
                updated += 1
            } else {
                let rule = MerchantRule(merchantKey: dto.merchantKey, categoryName: dto.categoryName,
                                        hitCount: dto.hitCount)
                rule.updatedAt = dto.updatedAt
                context.insert(rule)
                ruleByKey[dto.merchantKey] = rule
                inserted += 1
            }
        }

        // v2 起含账户清单；v1 备份没有，落库时种子账户已存在，无需处理。
        let existingAccounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        var accountByUUID = Dictionary(uniqueKeysWithValues: existingAccounts.map { ($0.uuid, $0) })
        for dto in backup.accounts ?? [] {
            if let account = accountByUUID[dto.uuid] {
                account.name = dto.name
                account.symbol = dto.symbol
                account.sortOrder = dto.sortOrder
                account.isHidden = dto.isHidden
                account.initialBalanceCents = dto.initialBalanceCents
                updated += 1
            } else {
                let account = Account(id: dto.uuid, name: dto.name, symbol: dto.symbol,
                                      sortOrder: dto.sortOrder, isSystem: dto.isSystem,
                                      isHidden: dto.isHidden,
                                      initialBalanceCents: dto.initialBalanceCents)
                context.insert(account)
                accountByUUID[dto.uuid] = account
                inserted += 1
            }
        }

        // v3 起含定期账单模板；旧备份没有此键，跳过即可。
        let existingBills = (try? context.fetch(FetchDescriptor<RecurringBill>())) ?? []
        var billByUUID = Dictionary(uniqueKeysWithValues: existingBills.map { ($0.uuid, $0) })
        for dto in backup.recurringBills ?? [] {
            if let bill = billByUUID[dto.uuid] {
                bill.name = dto.name
                bill.amountCents = dto.amountCents
                bill.categoryName = dto.categoryName
                bill.accountName = dto.accountName
                bill.note = dto.note
                bill.frequencyRaw = dto.frequency
                bill.weekday = dto.weekday
                bill.dayOfMonth = dto.dayOfMonth
                bill.month = dto.month
                bill.startDate = dto.startDate
                bill.endDate = dto.endDate
                bill.statusRaw = dto.status
                bill.effectiveFrom = dto.effectiveFrom
                bill.skippedKeys = dto.skippedKeys
                bill.pausedAt = dto.pausedAt
                bill.updatedAt = Date()
                updated += 1
            } else {
                let bill = RecurringBill(id: dto.uuid, name: dto.name, amountCents: dto.amountCents,
                                         categoryName: dto.categoryName, accountName: dto.accountName,
                                         note: dto.note,
                                         frequency: BillFrequency(rawValue: dto.frequency) ?? .monthly,
                                         weekday: dto.weekday, dayOfMonth: dto.dayOfMonth,
                                         month: dto.month, startDate: dto.startDate,
                                         endDate: dto.endDate, effectiveFrom: dto.effectiveFrom)
                bill.statusRaw = dto.status
                bill.skippedKeys = dto.skippedKeys
                bill.pausedAt = dto.pausedAt
                bill.createdAt = dto.createdAt
                context.insert(bill)
                billByUUID[dto.uuid] = bill
                inserted += 1
            }
        }

        // v4 起含储蓄计划；旧备份没有此键，跳过即可。计划是纯规划数据，恢复不影响任何账目。
        let existingPlans = (try? context.fetch(FetchDescriptor<SavingsPlan>())) ?? []
        var planByUUID = Dictionary(uniqueKeysWithValues: existingPlans.map { ($0.uuid, $0) })
        for dto in backup.savingsPlans ?? [] {
            if let plan = planByUUID[dto.uuid] {
                plan.name = dto.name
                plan.monthlyCents = dto.monthlyCents
                plan.initialCents = dto.initialCents
                plan.startDate = dto.startDate
                plan.totalMonths = dto.totalMonths
                plan.strategyRaw = dto.strategy
                plan.tierRaw = dto.tier
                plan.bankRaw = dto.bank
                plan.targetCents = dto.targetCents
                plan.demandRateBpSnapshot = dto.demandRateBp
                plan.newDepositRateBpSnapshot = dto.newDepositRateBp
                plan.rolloverRateBpSnapshot = dto.rolloverRateBp
                // v6 字段：旧备份为 nil 时保留库内现值（不把已有主标记抹掉）。
                if let isPrimary = dto.isPrimary { plan.isPrimary = isPrimary }
                plan.updatedAt = Date()
                updated += 1
            } else {
                let plan = SavingsPlan(id: dto.uuid, name: dto.name,
                                       monthlyCents: dto.monthlyCents, initialCents: dto.initialCents,
                                       startDate: dto.startDate, totalMonths: dto.totalMonths,
                                       strategy: SavingsStrategyKind(rawValue: dto.strategy) ?? .monthlySlip1Y,
                                       tier: BankTier(rawValue: dto.tier) ?? .stateOwned,
                                       bank: dto.bank.flatMap(SavingsBank.init(rawValue:)),
                                       targetCents: dto.targetCents)
                // 备份里的快照优先（历史计划可复现）；旧备份无快照则保留 init 按档位算的值。
                if let demand = dto.demandRateBp { plan.demandRateBpSnapshot = demand }
                if let newBp = dto.newDepositRateBp { plan.newDepositRateBpSnapshot = newBp }
                if let rollBp = dto.rolloverRateBp { plan.rolloverRateBpSnapshot = rollBp }
                plan.isPrimary = dto.isPrimary
                plan.createdAt = dto.createdAt
                context.insert(plan)
                planByUUID[dto.uuid] = plan
                inserted += 1
            }
        }

        // v5 起含实际存入记录；旧备份没有此键，跳过。孤儿防护：计划（本备份或库中）不存在则跳过，
        // 避免恢复出挂在不存在计划上的记录（Arena 12.2）。
        let existingContributions = (try? context.fetch(FetchDescriptor<SavingsContribution>())) ?? []
        var contributionByUUID = Dictionary(uniqueKeysWithValues: existingContributions.map { ($0.uuid, $0) })
        for dto in backup.savingsContributions ?? [] where planByUUID[dto.planUUID] != nil {
            if let contribution = contributionByUUID[dto.uuid] {
                contribution.amountCents = dto.amountCents
                contribution.contributionDate = dto.contributionDate
                contribution.note = dto.note
                updated += 1
            } else {
                let contribution = SavingsContribution(id: dto.uuid, planUUID: dto.planUUID,
                                                        amountCents: dto.amountCents,
                                                        contributionDate: dto.contributionDate,
                                                        note: dto.note)
                contribution.createdAt = dto.createdAt
                context.insert(contribution)
                contributionByUUID[dto.uuid] = contribution
                inserted += 1
            }
        }

        // v8 起含心情打卡；旧备份没有此键（nil），跳过即可——不因解码默认空数组而误删/误并。
        // 合并语义：按自然键 dayKey（每人每天一条），已有则覆盖心情；无效 dayKey / 未知 moodRaw 跳过。
        for dto in backup.moodRecords ?? [] {
            guard MoodDayKey.parse(dto.dayKey) != nil, let mood = MoodType.parse(dto.moodRaw) else { continue }
            if let existing = LedgerStore.MoodStore.record(forDay: dto.dayKey, context: context) {
                existing.moodRaw = dto.moodRaw
                existing.updatedAt = dto.updatedAt
                updated += 1
            } else {
                let record = MoodRecord(dayKey: dto.dayKey, mood: mood)
                record.createdAt = dto.createdAt
                record.updatedAt = dto.updatedAt
                context.insert(record)
                inserted += 1
            }
        }

        // v9 起含愿望清单；旧备份没有此键（nil），跳过即可。按 uuid 合并，全字段覆盖。
        let existingWishes = (try? context.fetch(FetchDescriptor<Wish>())) ?? []
        var wishByUUID = Dictionary(uniqueKeysWithValues: existingWishes.map { ($0.uuid, $0) })
        for dto in backup.wishes ?? [] {
            if let wish = wishByUUID[dto.uuid] {
                wish.name = dto.name
                wish.targetCents = dto.targetCents
                wish.symbol = dto.symbol
                wish.note = dto.note
                wish.deadline = dto.deadline
                wish.archivedAt = dto.archivedAt
                wish.updatedAt = Date()
                updated += 1
            } else {
                let wish = Wish(id: dto.uuid, name: dto.name, targetCents: dto.targetCents,
                                symbol: dto.symbol, note: dto.note, deadline: dto.deadline)
                wish.createdAt = dto.createdAt
                wish.updatedAt = dto.updatedAt
                wish.archivedAt = dto.archivedAt
                context.insert(wish)
                wishByUUID[dto.uuid] = wish
                inserted += 1
            }
        }

        // v9 起含省入记录；孤儿防护同 SavingsContribution：愿望（本备份或库中）不存在则跳过。
        let existingDeposits = (try? context.fetch(FetchDescriptor<WishDeposit>())) ?? []
        var wishDepositByUUID = Dictionary(uniqueKeysWithValues: existingDeposits.map { ($0.uuid, $0) })
        for dto in backup.wishDeposits ?? [] where wishByUUID[dto.wishUUID] != nil {
            if let deposit = wishDepositByUUID[dto.uuid] {
                deposit.amountCents = dto.amountCents
                deposit.depositedAt = dto.depositedAt
                deposit.note = dto.note
                updated += 1
            } else {
                let deposit = WishDeposit(id: dto.uuid, wishUUID: dto.wishUUID,
                                          amountCents: dto.amountCents,
                                          depositedAt: dto.depositedAt, note: dto.note)
                deposit.createdAt = dto.createdAt
                context.insert(deposit)
                wishDepositByUUID[dto.uuid] = deposit
                inserted += 1
            }
        }

        // v11 起含商户归一映射；旧备份没有此键（nil），跳过即可——不因解码默认空数组而误删本机映射。
        // 按 uuid 合并（同项目惯例）；未知 kind 防御性跳过。
        let existingGroupRules = (try? context.fetch(FetchDescriptor<MerchantGroupRule>())) ?? []
        var groupRuleByUUID = Dictionary(uniqueKeysWithValues: existingGroupRules.map { ($0.uuid, $0) })
        for dto in backup.merchantGroupRules ?? [] {
            guard MerchantGroupRuleKind(rawValue: dto.kind) != nil else { continue }
            if let rule = groupRuleByUUID[dto.uuid] {
                rule.kindRaw = dto.kind
                rule.canonicalName = dto.canonicalName
                rule.memberNames = dto.memberNames
                updated += 1
            } else {
                let rule = MerchantGroupRule(id: dto.uuid,
                                             kind: MerchantGroupRuleKind(rawValue: dto.kind) ?? .merge,
                                             canonicalName: dto.canonicalName,
                                             memberNames: dto.memberNames)
                rule.createdAt = dto.createdAt
                context.insert(rule)
                groupRuleByUUID[dto.uuid] = rule
                inserted += 1
            }
        }

        // 孤儿防护：v10 备份里的账目可能引用「备份与本机都不存在」的专项（不完整或被改过的备份文件）。
        // 引用解析不到 = 这笔账没有可归的专项 → 归回日常并如实计数上报；账目本身绝不丢弃。
        var orphaned = 0
        if backup.formatVersion >= 10 {
            let known = Set(collectionByUUID.keys)
            var descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.collectionUUID != nil })
            descriptor.fetchLimit = 0
            for txn in (try? context.fetch(descriptor)) ?? [] {
                if let id = txn.collectionUUID, !known.contains(id) {
                    txn.collectionUUID = nil
                    orphaned += 1
                }
            }
        }

        // 一次 save = 一个可回滚单元（Arena 复审 P0-3）：失败时 rollback，内存半成品不落库，
        // 调用方据 failed 如实报错；绝不返回「已恢复 N 条」的假成功。
        do {
            try context.save()
        } catch {
            context.rollback()
            return RestoreReport(inserted: 0, updated: 0,
                                 orphanedCollectionReferences: 0, saveFailed: true)
        }
        // 主计划轮：恢复后保证恰有一个主计划（多设备备份合并出多主 → 留最早；旧备份无字段 → 最早为主）。
        LedgerStore.SavingsPlans.ensurePrimary(context: context)
        return RestoreReport(inserted: inserted, updated: updated,
                             orphanedCollectionReferences: orphaned)
    }
}
