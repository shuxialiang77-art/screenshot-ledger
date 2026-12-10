import Foundation
import SwiftData
import LedgerCore

/// 定期账单统一日历：公历 + Asia/Shanghai。
/// [Engineering Decision] 自然日语义（发生日、幂等 key、月末钳制）若跟随设备时区，用户跨时区旅行
/// 会让同一天产生不同 dayKey，幂等查重失效或重复入账（Arena 复审 P0）。中国无夏令时，
/// 本 App 为单用户简体中文应用，固定北京时间是 Arena 认可的最简稳定方案。
enum RecurringCalendar {
    static let timeZone = TimeZone(identifier: "Asia/Shanghai")!
    static var current: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}

/// 数据容器与种子数据。单容器、无迁移策略起步（SchemaV1）。
enum LedgerStore {

    static func makeContainer() throws -> ModelContainer {
        let schema = Self.schema
        let config = ModelConfiguration(schema: schema)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = ModelContext(container)
        seedIfNeeded(context: context)
        seedAccountsIfNeeded(context: context)
        backfillAccountNames(context: context)
        return container
    }

    /// 测试用内存容器：结构同 makeContainer，不落盘、不种子。
    static func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Self.schema
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [config])
    }

    /// 全部模型。新增 @Model（旧库多一张表）或给旧模型加**可选**列才对轻量迁移安全。
    static var schema: Schema {
        Schema([Transaction.self, Category.self, Budget.self, MerchantRule.self,
                Account.self, RecurringBill.self, SavingsPlan.self,
                SavingsContribution.self, MoodRecord.self, Wish.self, WishDeposit.self,
                SpendingCollection.self, MerchantGroupRule.self])
    }

    /// 首次启动写入系统分类（spec §29）。
    static func seedIfNeeded(context: ModelContext) {
        let descriptor = FetchDescriptor<Category>(predicate: #Predicate { $0.isSystem })
        let existing = (try? context.fetchCount(descriptor)) ?? 0
        guard existing == 0 else { return }
        for seed in SystemCategories.all {
            context.insert(Category(name: seed.name, symbol: seed.symbol,
                                    kind: seed.kind, sortOrder: seed.sortOrder, isSystem: true))
        }
    }

    /// 首次启动写入系统账户（现金/微信/支付宝/银行卡，docs/03 P1-3）。
    static func seedAccountsIfNeeded(context: ModelContext) {
        let descriptor = FetchDescriptor<Account>()
        let existing = (try? context.fetchCount(descriptor)) ?? 0
        guard existing == 0 else { return }
        for seed in SystemAccounts.seeds {
            context.insert(Account(name: seed.name, symbol: seed.symbol,
                                   sortOrder: seed.sortOrder, isSystem: true))
        }
    }

    /// 旧账本一次性回填：账户概念之前的记录按支付平台映射默认账户。
    /// [Engineering Decision] 幂等：UserDefaults 标记只跑一次；此后所有记账路径都会写 accountName。
    static func backfillAccountNames(context: ModelContext, defaults: UserDefaults = .standard) {
        let flag = "accountBackfillV1"
        guard !defaults.bool(forKey: flag) else { return }
        let descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.accountName == nil })
        let pending = (try? context.fetch(descriptor)) ?? []
        for txn in pending {
            txn.accountName = SystemAccounts.name(for: txn.platform)
        }
        if !pending.isEmpty { try? context.save() }
        defaults.set(true, forKey: flag)
    }

    static func categories(kind: TxnType) -> FetchDescriptor<Category> {
        let raw = kind.rawValue
        var descriptor = FetchDescriptor<Category>(
            predicate: #Predicate { $0.kindRaw == raw && !$0.isHidden },
            sortBy: [SortDescriptor(\.sortOrder)])
        descriptor.fetchLimit = 50
        return descriptor
    }

    /// 分类管理页：全部分类（含隐藏），按类型与排序。
    static func allCategories(kind: TxnType) -> FetchDescriptor<Category> {
        let raw = kind.rawValue
        return FetchDescriptor<Category>(
            predicate: #Predicate { $0.kindRaw == raw },
            sortBy: [SortDescriptor(\.sortOrder)])
    }

    /// 账户选择 chips / 资产页：未隐藏账户按排序。
    static func accounts() -> FetchDescriptor<Account> {
        FetchDescriptor<Account>(
            predicate: #Predicate { !$0.isHidden },
            sortBy: [SortDescriptor(\.sortOrder)])
    }

    /// 学习商户分类（确认时调用，spec §28：用户修正 → 记忆）。
    static func learnMerchantRule(merchant: String?, category: String, context: ModelContext) {
        guard let key = Dedupe.merchantKey(merchant) else { return }
        var descriptor = FetchDescriptor<MerchantRule>(
            predicate: #Predicate { $0.merchantKey == key })
        descriptor.fetchLimit = 1
        if let rule = try? context.fetch(descriptor).first {
            if rule.categoryName != category {
                rule.categoryName = category
                rule.hitCount = 1
                rule.updatedAt = Date()
            } else {
                rule.hitCount += 1
                rule.updatedAt = Date()
            }
        } else {
            context.insert(MerchantRule(merchantKey: key, categoryName: category))
        }
    }

    static func learnedCategory(for merchant: String?, context: ModelContext) -> String? {
        guard let key = Dedupe.merchantKey(merchant) else { return nil }
        var descriptor = FetchDescriptor<MerchantRule>(
            predicate: #Predicate { $0.merchantKey == key })
        descriptor.fetchLimit = 1
        guard let rule = try? context.fetch(descriptor).first else { return nil }
        // 90 天衰减（MerchantLearning）：超窗的旧记忆不再自动套用，再次确认即续期。
        guard MerchantLearning.isActive(rule.updatedAt, now: Date()) else { return nil }
        return rule.categoryName
    }

    /// 历史明细模糊学习（Stage 40，快速文字）：精确商户规则未命中时，
    /// 从最近 200 条支出里找商户/备注与输入互含的记录，按 HistoryCategoryLearner 评分取分类。
    /// 评分/门槛/90 天窗都在 LedgerCore（纯逻辑可测）；这里只负责取数。
    static func historyCategoryHint(for query: String, context: ModelContext) -> String? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return nil }
        let expenseRaw = TxnType.expense.rawValue
        var descriptor = FetchDescriptor<Transaction>(
            predicate: #Predicate { $0.typeRaw == expenseRaw })
        descriptor.sortBy = [SortDescriptor(\.transactionDate, order: .reverse)]
        descriptor.fetchLimit = 200
        guard let txns = try? context.fetch(descriptor) else { return nil }
        let candidates = txns.map {
            HistoryCategoryLearner.Candidate(merchant: $0.merchant, note: $0.note,
                                             category: $0.categoryName, date: $0.transactionDate)
        }
        return HistoryCategoryLearner.suggestCategory(query: trimmed, candidates: candidates)
    }

    /// 最近用过的商户（手动记账「最近商户」chips）：按最近一次使用排序，附其常用分类。
    static func recentMerchants(context: ModelContext, limit: Int = 8) -> [(name: String, category: String?)] {
        var descriptor = FetchDescriptor<Transaction>(
            predicate: #Predicate { $0.merchantKey != nil })
        descriptor.sortBy = [SortDescriptor(\.transactionDate, order: .reverse)]
        descriptor.fetchLimit = 200
        guard let txns = try? context.fetch(descriptor) else { return [] }
        var seen = Set<String>()
        var result: [(name: String, category: String?)] = []
        for txn in txns {
            guard let name = txn.merchant, let key = txn.merchantKey, !seen.contains(key) else { continue }
            seen.insert(key)
            result.append((name: name, category: txn.categoryName))
            if result.count >= limit { break }
        }
        return result
    }

    // MARK: - 商户归一映射（Stage 42）

    /// 商户归一映射的写入路径。归一 = 映射表（MerchantGroupRule），绝不改写原始账目。
    enum Merchants {

        /// 落一条手动合并（建议采纳 / 手动新建）。成员若已在既有合并组里，则吸收该组成员
        /// 并删除旧记录（防止同名出现在两个手动组的脏状态）；拆开记录里同 key 的成员解除排除。
        /// 成员去重、主名并入；不足 2 个名字时不落库（无可归一的组）。
        static func merge(canonicalName: String, members: [String], context: ModelContext) {
            let trimmedCanonical = canonicalName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedCanonical.isEmpty else { return }
            var combined = [trimmedCanonical]
            for member in members {
                let name = member.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty, !combined.contains(name) else { continue }
                combined.append(name)
            }
            // 吸收与成员重叠的既有合并组
            let existing = (try? context.fetch(FetchDescriptor<MerchantGroupRule>())) ?? []
            for rule in existing where rule.kind == .merge
                && rule.memberNames.contains(where: { combined.contains($0) }) {
                for name in rule.memberNames where !combined.contains(name) {
                    combined.append(name)
                }
                context.delete(rule)
            }
            // 该组的名字此前若被拆开/拒绝过，视为用户改了主意 → 解除排除。
            // [P1-1 Arena 复审采纳] 只摘除与新组重叠的名字（外科手术式），不能整条删除——
            // 否则「合并 {A,C}」会连 A–D 的拆开记录一起清掉，D 下次被自动并回。
            // 跨界排除无需保留：手动组成员 key 的集群整体退出自动推导，边界对不参与。
            let keys = Set(combined.compactMap { Dedupe.merchantKey($0) })
            for rule in existing where rule.kind == .split
                && rule.memberNames.contains(where: { keys.contains(Dedupe.merchantKey($0) ?? "") }) {
                let remaining = rule.memberNames.filter { !keys.contains(Dedupe.merchantKey($0) ?? "") }
                if Set(remaining.compactMap { Dedupe.merchantKey($0) }).count >= 2 {
                    rule.memberNames = remaining
                } else {
                    context.delete(rule)
                }
            }
            guard combined.count >= 2 else { return }
            context.insert(MerchantGroupRule(kind: .merge, canonicalName: trimmedCanonical,
                                             memberNames: combined))
            try? context.save()
        }

        /// 落一条「拆开 / 不再合并」：自动组拆开传全组名单；拒绝建议传两名。
        /// 与既有 split 记录按成员集合去重（同一组不重复落）。
        static func split(members: [String], context: ModelContext) {
            let names = members
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            guard names.count >= 2 else { return }
            let keys = Set(names.compactMap { Dedupe.merchantKey($0) })
            guard keys.count >= 2 else { return }   // 同 key 变体天然同组，拆不开
            let existing = (try? context.fetch(FetchDescriptor<MerchantGroupRule>())) ?? []
            for rule in existing where rule.kind == .split {
                let ruleKeys = Set(rule.memberNames.compactMap { Dedupe.merchantKey($0) })
                if ruleKeys == keys { return }
            }
            context.insert(MerchantGroupRule(kind: .split, canonicalName: "", memberNames: names))
            try? context.save()
        }

        /// 删除映射（手动组 = 拆开；split 记录删除 = 恢复自动归一/建议）。
        static func deleteRule(_ rule: MerchantGroupRule, context: ModelContext) {
            context.delete(rule)
            try? context.save()
        }
    }

    // MARK: - 预算滚月

    /// 当月没有任何预算时，把最近一个「有预算的历史月」整套（总 + 分类）复制到当月。
    /// 模板语义：用户改当月不影响历史月；历史月即模板。
    static func ensureCurrentMonthBudgets(context: ModelContext, now: Date = Date()) {
        let cal = Calendar.current
        let currentKey = MonthKey.key(for: now, calendar: cal)
        let all = (try? context.fetch(FetchDescriptor<Budget>())) ?? []
        if all.contains(where: { $0.monthKey == currentKey }) { return }
        guard let latestKey = all.map(\.monthKey).filter({ $0 < currentKey }).max() else { return }
        for template in all where template.monthKey == latestKey {
            context.insert(Budget(monthKey: currentKey,
                                  amountCents: template.amountCents,
                                  categoryName: template.categoryName))
        }
        try? context.save()
    }

    /// 弱指纹查重（spec §30）。强指纹（contentHash）同样入口。
    static func findDuplicate(fingerprint: String?, contentHash: String?, context: ModelContext) -> Transaction? {
        if let hash = contentHash {
            var byHash = FetchDescriptor<Transaction>(
                predicate: #Predicate { $0.contentHash == hash })
            byHash.fetchLimit = 1
            if let hit = try? context.fetch(byHash).first { return hit }
        }
        if let fp = fingerprint {
            var byFp = FetchDescriptor<Transaction>(
                predicate: #Predicate { $0.fingerprint == fp })
            byFp.fetchLimit = 1
            if let hit = try? context.fetch(byFp).first { return hit }
        }
        return nil
    }

    // MARK: - 心情打卡（T6）

    /// 按日打卡，每人每天至多一条。写入失败（磁盘满等）返回 false，UI 据实反馈、不做乐观显示。
    ///
    /// [Engineering Decision] 写入口沿用工程既有模式：主线程单 ModelContext 串行写（单机单人），
    /// 不引入隔离 context/队列。save 失败时 rollback() 撤销未落库的 insert/修改（Arena R1：
    /// try? save 失败≠撤销变更，残留变更会污染后续操作的保存）。
    enum MoodStore {

        /// 打卡 / 改主意（覆盖）；对当天已选同一心情时由 UI 决定是否转为删除。
        @discardableResult
        static func upsert(dayKey: String, mood: MoodType, context: ModelContext) -> Bool {
            guard MoodDayKey.parse(dayKey) != nil else { return false }
            var descriptor = FetchDescriptor<MoodRecord>(
                predicate: #Predicate { $0.dayKey == dayKey })
            descriptor.fetchLimit = 1
            if let existing = try? context.fetch(descriptor).first {
                existing.moodRaw = mood.rawValue
                existing.updatedAt = Date()
            } else {
                context.insert(MoodRecord(dayKey: dayKey, mood: mood))
            }
            do {
                try context.save()
                return true
            } catch {
                context.rollback()
                return false
            }
        }

        /// 当天已有记录（流水页打卡条回显）。
        static func record(forDay dayKey: String, context: ModelContext) -> MoodRecord? {
            var descriptor = FetchDescriptor<MoodRecord>(
                predicate: #Predicate { $0.dayKey == dayKey })
            descriptor.fetchLimit = 1
            return try? context.fetch(descriptor).first
        }

        /// 某年全部记录（年视图）；按 dayKey 升序。上下界用「当年首日…当年末日」闭区间，
        /// 9999 年同样成立（四位 dayKey 的最大值即 "9999-12-31"，无需下一年）。
        static func records(inYear year: Int, context: ModelContext) -> [MoodRecord] {
            let lowerBound = String(format: "%04d-01-01", year)
            let upperBound = String(format: "%04d-12-31", year)
            var descriptor = FetchDescriptor<MoodRecord>(
                predicate: #Predicate { $0.dayKey >= lowerBound && $0.dayKey <= upperBound },
                sortBy: [SortDescriptor(\.dayKey)])
            descriptor.fetchLimit = 0
            return (try? context.fetch(descriptor)) ?? []
        }

        /// 取消打卡。删除保存失败同样回滚（残留删除会让 UI 与库不一致）。
        static func delete(dayKey: String, context: ModelContext) {
            if let record = record(forDay: dayKey, context: context) {
                context.delete(record)
                do {
                    try context.save()
                } catch {
                    context.rollback()
                }
            }
        }
    }

    // MARK: - 分类管理级联（docs/03 P0-2）

    enum CategoryCascade {

        /// 该分类名下有多少笔账单。
        static func usageCount(of name: String, context: ModelContext) -> Int {
            var descriptor = FetchDescriptor<Transaction>(
                predicate: #Predicate { $0.categoryName == name })
            descriptor.fetchLimit = 0
            return (try? context.fetchCount(descriptor)) ?? 0
        }

        /// 改名：账单 / 预算 / 商户记忆里的引用级联更新（引用一律存名字）。
        static func rename(from oldName: String, to newName: String, context: ModelContext) {
            var txnDescriptor = FetchDescriptor<Transaction>(
                predicate: #Predicate { $0.categoryName == oldName })
            txnDescriptor.fetchLimit = 0
            for txn in (try? context.fetch(txnDescriptor)) ?? [] {
                txn.categoryName = newName
                txn.updatedAt = Date()
            }
            var budgetDescriptor = FetchDescriptor<Budget>(
                predicate: #Predicate { $0.categoryName == oldName })
            budgetDescriptor.fetchLimit = 0
            for budget in (try? context.fetch(budgetDescriptor)) ?? [] {
                budget.categoryName = newName
            }
            var ruleDescriptor = FetchDescriptor<MerchantRule>(
                predicate: #Predicate { $0.categoryName == oldName })
            ruleDescriptor.fetchLimit = 0
            for rule in (try? context.fetch(ruleDescriptor)) ?? [] {
                rule.categoryName = newName
            }
            try? context.save()
        }

        /// 删除自定义分类（钱迹口径：账单归「其他」）：账单 →「其他」、删该分类预算、商户记忆 →「其他」。
        /// 迁移目标「其他」不存在时由聚合层按 nil→其他兜底，故无需额外建类。
        static func delete(name: String, context: ModelContext) {
            let fallback = SystemCategories.expense.last?.name ?? "其他"
            var txnDescriptor = FetchDescriptor<Transaction>(
                predicate: #Predicate { $0.categoryName == name })
            txnDescriptor.fetchLimit = 0
            for txn in (try? context.fetch(txnDescriptor)) ?? [] {
                txn.categoryName = fallback
                txn.updatedAt = Date()
            }
            var budgetDescriptor = FetchDescriptor<Budget>(
                predicate: #Predicate { $0.categoryName == name })
            budgetDescriptor.fetchLimit = 0
            for budget in (try? context.fetch(budgetDescriptor)) ?? [] {
                context.delete(budget)
            }
            var ruleDescriptor = FetchDescriptor<MerchantRule>(
                predicate: #Predicate { $0.categoryName == name })
            ruleDescriptor.fetchLimit = 0
            for rule in (try? context.fetch(ruleDescriptor)) ?? [] {
                rule.categoryName = fallback
            }
            try? context.save()
        }

        /// 重排：按传入顺序重写 sortOrder（拖动排序持久化）。
        static func persistOrder(_ categories: [Category], context: ModelContext) {
            for (index, category) in categories.enumerated() {
                category.sortOrder = index
            }
            try? context.save()
        }
    }

    enum AccountCascade {

        /// 账户改名：账单两端引用级联更新。
        static func rename(from oldName: String, to newName: String, context: ModelContext) {
            var fromDescriptor = FetchDescriptor<Transaction>(
                predicate: #Predicate { $0.accountName == oldName })
            fromDescriptor.fetchLimit = 0
            for txn in (try? context.fetch(fromDescriptor)) ?? [] {
                txn.accountName = newName
                txn.updatedAt = Date()
            }
            var toDescriptor = FetchDescriptor<Transaction>(
                predicate: #Predicate { $0.toAccountName == oldName })
            toDescriptor.fetchLimit = 0
            for txn in (try? context.fetch(toDescriptor)) ?? [] {
                txn.toAccountName = newName
                txn.updatedAt = Date()
            }
            try? context.save()
        }
    }

    // MARK: - 定期账单（Stage 17）

    enum RecurringBills {

        /// 到期自动入账：App 启动 / 回前台时调用。扫描全部进行中账单，把窗口
        /// [max(effectiveFrom, startDate), 今天] 内缺失的发生日补成交易。
        /// 幂等：已生成（按 recurringBillUUID + 自然日 key 查重）或被用户删除（skippedKeys）的日子直接跳过，
        /// 重复调用、调用失败重试都不会产生重复账目。返回本次新建笔数。
        /// [Engineering Decision] 并发安全：三个触发入口（MainTabView .task / scenePhase / BillsView
        /// onAppear）全部在主线程同步执行本函数（内部无 await），查重与插入之间不存在交错点；
        /// @Environment 的 modelContext 亦为 mainActor 绑定，无需额外串行队列。
        @discardableResult
        static func processDueBills(context: ModelContext, now: Date = Date(),
                                    calendar: Calendar = RecurringCalendar.current) -> Int {
            let activeRaw = BillStatus.active.rawValue
            var descriptor = FetchDescriptor<RecurringBill>(
                predicate: #Predicate { $0.statusRaw == activeRaw })
            descriptor.fetchLimit = 0
            guard let bills = try? context.fetch(descriptor) else { return 0 }
            var created = 0
            for bill in bills {
                created += processBill(bill, context: context, now: now, calendar: calendar)
            }
            if created > 0 {
                // 保存失败（如瞬时磁盘满）不静默吞掉：回滚本次插入并如实返回 0，
                // 下一次触发（回前台/进本页/下次启动）从头重新补账——不会留下半持久化状态，也不会重复。
                do { try context.save() }
                catch { context.rollback(); return 0 }
            }
            return created
        }

        /// 单账单补账。发生日落在过去的按当天入账（补记），今天的按当前时刻入账。
        private static func processBill(_ bill: RecurringBill, context: ModelContext,
                                        now: Date, calendar: Calendar) -> Int {
            let windowStart = calendar.startOfDay(for: max(bill.effectiveFrom, bill.startDate))
            let windowEnd = calendar.startOfDay(for: now)
            guard windowStart <= windowEnd else { return 0 }
            let occurrences = RecurringEngine.occurrences(rule: bill.rule,
                                                          from: windowStart, to: windowEnd,
                                                          calendar: calendar)
            guard !occurrences.isEmpty else { return 0 }

            let billUUID = bill.uuid
            var generated = FetchDescriptor<Transaction>(
                predicate: #Predicate { $0.recurringBillUUID == billUUID })
            generated.fetchLimit = 0
            let existingKeys = Set(((try? context.fetch(generated)) ?? [])
                .compactMap(\.recurringOccurrenceKey))
            let skippedKeys = Set(bill.skippedKeys ?? [])
            let timeOfDay = now.timeIntervalSince(calendar.startOfDay(for: now))

            var created = 0
            for occurrence in occurrences {
                if let end = bill.endDate, occurrence > calendar.startOfDay(for: end) { continue }
                let key = RecurringEngine.dayKey(occurrence, calendar: calendar)
                if existingKeys.contains(key) || skippedKeys.contains(key) { continue }
                context.insert(Transaction(
                    type: .expense,
                    amountCents: bill.amountCents,
                    categoryName: bill.categoryName,
                    note: bill.note,
                    transactionDate: occurrence.addingTimeInterval(timeOfDay),
                    source: .recurring,
                    accountName: bill.accountName,
                    recurringBillUUID: bill.uuid,
                    recurringOccurrenceKey: key,
                    recurringBillName: bill.name))
                created += 1
            }
            return created
        }

        /// 暂停：停发新账，历史保留。
        static func pause(_ bill: RecurringBill, now: Date = Date()) {
            bill.status = .paused
            bill.pausedAt = now
        }

        /// 恢复：从恢复日起继续，暂停期间的缺口不补记（effectiveFrom 重置即窗口前移）。
        static func resume(_ bill: RecurringBill, now: Date = Date()) {
            bill.status = .active
            bill.pausedAt = nil
            bill.effectiveFrom = now
        }

        /// 保存周期结构编辑（周期/扣费日/开始日期变化）：补账窗口前移到当天，
        /// 并清空跳过标记——用户重新保存规则即表达了「按新规则来」的意图，
        /// 此前删除某期留下的 skip 不再拦截（金额/分类等非结构编辑不走这里，删过的期不会复活）。
        static func applyScheduleEdit(_ bill: RecurringBill, now: Date = Date()) {
            bill.effectiveFrom = now
            bill.skippedKeys = nil
            bill.updatedAt = now
        }

        /// 删除自动入账的交易：把该发生日记入 skippedKeys，之后补账不再悄悄重生；
        /// 想恢复该期，在定期账单编辑里保存一次即可（或重建账单）。
        static func deleteTransaction(_ txn: Transaction, context: ModelContext) {
            deleteTransactions([txn], context: context)
        }

        /// 批量删除（T5 长按批量）：skip 簿记 + 删除 + **一次** save，避免逐笔提交的部分成功；
        /// 抛错时调用方 rollback（主上下文只含本次改动，见 TxnSplitSheetView 的同款论证）。
        /// 返回 true = 已持久化。
        @discardableResult
        static func deleteTransactions(_ txns: [Transaction], context: ModelContext) -> Bool {
            for txn in txns {
                if let billUUID = txn.recurringBillUUID, let key = txn.recurringOccurrenceKey {
                    var descriptor = FetchDescriptor<RecurringBill>(
                        predicate: #Predicate { $0.uuid == billUUID })
                    descriptor.fetchLimit = 1
                    if let bill = (try? context.fetch(descriptor))?.first {
                        var keys = Set(bill.skippedKeys ?? [])
                        keys.insert(key)
                        bill.skippedKeys = Array(keys).sorted()
                        bill.updatedAt = Date()
                    }
                }
                context.delete(txn)
            }
            do {
                try context.save()
                return true
            } catch {
                context.rollback()
                return false
            }
        }

        /// 删除账单模板：停止未来自动入账，历史交易全部保留（凭冗余 recurringBillName 仍可溯源）。
        static func deleteBill(_ bill: RecurringBill, context: ModelContext) {
            context.delete(bill)
            try? context.save()
        }

        /// 该账单下已生成的全部自动交易（删除确认 / 编辑页展示用）。
        static func transactions(of bill: RecurringBill, context: ModelContext) -> [Transaction] {
            let billUUID = bill.uuid
            var descriptor = FetchDescriptor<Transaction>(
                predicate: #Predicate { $0.recurringBillUUID == billUUID },
                sortBy: [SortDescriptor(\.transactionDate, order: .reverse)])
            descriptor.fetchLimit = 0
            return (try? context.fetch(descriptor)) ?? []
        }

        /// 展示用「下次入账日」：下界 = max(now, 生效日, 开始日)——与入账窗口同口径，
        /// 开始日期在未来的账单不会显示出早于开始日的"下次"（真机 2026-10-22 反馈修复）；
        /// 结束日期已过的账单返回 nil。
        static func nextDisplayDate(of bill: RecurringBill, now: Date = Date(),
                                    calendar: Calendar = RecurringCalendar.current) -> Date? {
            let lowerBound = max(now, calendar.startOfDay(for: max(bill.effectiveFrom, bill.startDate)))
            guard let next = RecurringEngine.nextOccurrence(rule: bill.rule, onOrAfter: lowerBound,
                                                            calendar: calendar) else { return nil }
            if let end = bill.endDate, next > calendar.startOfDay(for: end) { return nil }
            return next
        }
    }

    // MARK: - 专项集合（Stage 30）

    /// 专项的增删改与账目归类。写入口沿用工程既有模式：主线程单 ModelContext 串行写；
    /// 保存失败一律 rollback 并如实返回，界面不做乐观显示。
    enum Collections {

        /// 日常开销的显示名（不建表，= 没归入专项的支出）。
        static let dailyName = "日常开销"

        /// 全部专项（创建时间正序；展示排序用 CollectionMath.ordered）。
        static func all(context: ModelContext) -> [SpendingCollection] {
            let descriptor = FetchDescriptor<SpendingCollection>(sortBy: [SortDescriptor(\.createdAt)])
            return (try? context.fetch(descriptor)) ?? []
        }

        static func records(context: ModelContext) -> [CollectionMath.Record] {
            all(context: context).map(\.record)
        }

        static func collection(id: UUID, context: ModelContext) -> SpendingCollection? {
            var descriptor = FetchDescriptor<SpendingCollection>(predicate: #Predicate { $0.uuid == id })
            descriptor.fetchLimit = 1
            return (try? context.fetch(descriptor))?.first
        }

        /// 创建。调用方已用 `CollectionDraft.issue` 校验，这里兜底再校验一次。保存失败回滚并返回 nil。
        @discardableResult
        static func create(_ draft: CollectionDraft, context: ModelContext) -> SpendingCollection? {
            guard draft.issue() == nil else { return nil }
            let collection = SpendingCollection(name: draft.trimmedName, symbol: draft.symbol,
                                                note: draft.trimmedNote,
                                                startDate: draft.effectiveStartDate,
                                                endDate: draft.effectiveEndDate,
                                                budgetCents: draft.effectiveBudgetCents)
            context.insert(collection)
            do {
                try context.save()
                return collection
            } catch {
                context.rollback()
                return nil
            }
        }

        /// 编辑保存。改名称 / 日期 / 预算不触碰任何账目的归属（归属是用户确认过的事实）。
        @discardableResult
        static func update(_ collection: SpendingCollection, with draft: CollectionDraft,
                           context: ModelContext) -> Bool {
            guard draft.issue() == nil else { return false }
            collection.name = draft.trimmedName
            collection.symbol = draft.symbol
            collection.note = draft.trimmedNote
            collection.startDate = draft.effectiveStartDate
            collection.endDate = draft.effectiveEndDate
            collection.budgetCents = draft.effectiveBudgetCents
            collection.updatedAt = Date()
            do {
                try context.save()
                return true
            } catch {
                context.rollback()
                return false
            }
        }

        /// 首页显示覆盖：nil = 按日期自动；true = 始终显示；false = 从首页收起。
        @discardableResult
        static func setPinned(_ collection: SpendingCollection, to pinned: Bool?,
                              context: ModelContext) -> Bool {
            collection.pinnedToHome = pinned
            collection.updatedAt = Date()
            do {
                try context.save()
                return true
            } catch {
                context.rollback()
                return false
            }
        }

        /// 删除专项：同一次保存里先解除全部账目的引用（账目回到日常），再删专项。账目一笔不删。
        /// 取不到引用（查询失败）时不删，避免留下指向不存在专项的孤儿引用。
        @discardableResult
        static func delete(_ collection: SpendingCollection, context: ModelContext) -> Bool {
            let id = collection.uuid
            var descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.collectionUUID == id })
            descriptor.fetchLimit = 0
            let referenced: [Transaction]
            do {
                referenced = try context.fetch(descriptor)
            } catch {
                return false
            }
            for txn in referenced {
                txn.collectionUUID = nil
                txn.updatedAt = Date()
            }
            context.delete(collection)
            do {
                try context.save()
                return true
            } catch {
                context.rollback()
                return false
            }
        }

        /// 归入该专项的支出笔数（删除确认文案用）。
        static func expenseCount(of id: UUID, context: ModelContext) -> Int {
            var descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.collectionUUID == id })
            descriptor.fetchLimit = 0
            return ((try? context.fetch(descriptor)) ?? []).filter { $0.type == .expense }.count
        }

        /// 启动自愈（Arena 复审 P1-5）：把指向已不存在专项的账目引用归回日常。
        /// 覆盖一切历史写入入口（含未来导入/备份路径）留下的孤儿引用；返回修复笔数。
        /// [Engineering Decision] 主线程单 ModelContext 串行写（工程既有约定，见 MoodStore 同款论证）：
        /// App 内不存在「长期挂起的未保存编辑」——所有写入口改完即 save，因此本入口与
        /// assign 的 rollback 都只会撤销本次改动（Arena 复审 P0-4 的结论，共享 context 无其他草稿）。
        @discardableResult
        static func repairOrphanReferences(context: ModelContext) -> Int {
            var descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.collectionUUID != nil })
            descriptor.fetchLimit = 0
            guard let referenced = try? context.fetch(descriptor) else { return 0 }
            let known = Set(all(context: context).map(\.uuid))
            var repaired = 0
            for txn in referenced {
                if let id = txn.collectionUUID, !known.contains(id) {
                    txn.collectionUUID = nil
                    txn.updatedAt = Date()
                    repaired += 1
                }
            }
            guard repaired > 0 else { return 0 }
            do {
                try context.save()
                return repaired
            } catch {
                context.rollback()
                return 0
            }
        }

        /// 批量归类（移到专项 / 传 nil 移回日常）。提交时复核：目标专项仍存在（sheet 开着时可能被删）、
        /// 账目未被删除、只有「不计入统计」之外的支出能归类——收入、转账、关联退款、不计入统计的
        /// 一律跳过并如实计数，绝不把它们当成支出写进集合。
        @discardableResult
        static func assign(_ txns: [Transaction], to collectionID: UUID?,
                           context: ModelContext) -> CollectionAssignOutcome {
            if let collectionID, collection(id: collectionID, context: context) == nil {
                return .collectionMissing
            }
            var moved = 0
            var skipped = 0
            for txn in txns {
                guard !txn.isDeleted, txn.type == .expense, !txn.isExcludedFromStats else {
                    skipped += 1
                    continue
                }
                // 已经在目标集合里的原样跳过（既不算移动也不算跳过）
                guard txn.collectionUUID != collectionID else { continue }
                txn.collectionUUID = collectionID
                txn.updatedAt = Date()
                moved += 1
            }
            do {
                try context.save()
                return .saved(moved: moved, skipped: skipped)
            } catch {
                context.rollback()
                return .saveFailed
            }
        }
    }

    // MARK: - 储蓄计划（Stage 18）

    enum SavingsPlans {

        /// 计划列表：新创建的在前。
        static func plans() -> FetchDescriptor<SavingsPlan> {
            FetchDescriptor<SavingsPlan>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        }

        /// 首月锚点：固定日历（RecurringCalendar）当月 1 日。储蓄计划的存储、投影与图表
        /// 全部按月粒度对齐这个锚点，避免时刻分量漂移导致"开始月"不一致。
        static func monthAnchor(_ date: Date, calendar: Calendar = RecurringCalendar.current) -> Date {
            let components = calendar.dateComponents([.year, .month], from: date)
            return calendar.date(from: DateComponents(year: components.year,
                                                      month: components.month, day: 1)) ?? date
        }

        static func delete(_ plan: SavingsPlan, context: ModelContext) {
            // 级联清理实际存入记录（uuid 关联无数据库层联动，必须显式删，避免孤儿记录）。
            let planID = plan.uuid
            let all = (try? context.fetch(FetchDescriptor<SavingsContribution>())) ?? []
            for contribution in all where contribution.planUUID == planID {
                context.delete(contribution)
            }
            context.delete(plan)
            try? context.save()
        }

        /// 某计划的全部存入记录（按存入日新的在前）。
        static func contributions(of planID: UUID, context: ModelContext) -> [SavingsContribution] {
            let all = (try? context.fetch(FetchDescriptor<SavingsContribution>())) ?? []
            return all.filter { $0.planUUID == planID }
                .sorted { $0.contributionDate > $1.contributionDate }
        }

        // MARK: 主计划 / 备用方案 / 储蓄池（主计划轮）

        /// 当前主计划（至多一个；多主/无主由 ensurePrimary 修复）。
        static func primary(context: ModelContext) -> SavingsPlan? {
            let all = (try? context.fetch(plans())) ?? []
            return all.first { $0.isPrimaryPlan }
        }

        /// 备用方案（非主计划），新创建的在前。
        static func backups(context: ModelContext) -> [SavingsPlan] {
            let all = (try? context.fetch(plans())) ?? []
            return all.filter { !$0.isPrimaryPlan }
        }

        /// 全部计划的快照（含各自记录数），供 LedgerCore 迁移/切换纯函数使用。
        static func snapshots(context: ModelContext) -> [SavingsPlanSnapshot] {
            let all = (try? context.fetch(plans())) ?? []
            let records = (try? context.fetch(FetchDescriptor<SavingsContribution>())) ?? []
            var countByPlan: [UUID: Int] = [:]
            for record in records { countByPlan[record.planUUID, default: 0] += 1 }
            return all.map { $0.snapshot(contributionCount: countByPlan[$0.uuid] ?? 0) }
        }

        /// 储蓄池 = 主计划初始本金 + 主计划全部已记录存入（真实投入，不含利息）。无主计划 → 0。
        static func poolCents(context: ModelContext) -> Int64 {
            guard let primary = primary(context: context) else { return 0 }
            return poolCents(of: primary, context: context)
        }

        static func poolCents(of plan: SavingsPlan, context: ModelContext) -> Int64 {
            let entries = contributions(of: plan.uuid, context: context)
                .map { SavingsContributionEntry(date: $0.contributionDate, amountCents: $0.amountCents) }
            return SavingsPoolMath.poolCents(initialCents: plan.initialCents, contributions: entries)
        }

        /// 启动 / 恢复备份后保证「有计划则恰有一个主计划」。幂等；绝不移动资金或记录。
        /// 返回是否成功有改动（保存失败 = false，内存中的动作不落库）。
        @discardableResult
        static func ensurePrimary(context: ModelContext) -> Bool {
            let actions = SavingsPoolMigration.ensurePrimaryActions(plans: snapshots(context: context))
            guard !actions.isEmpty else { return false }
            return apply(actions, context: context)
        }

        /// 用户把备用方案设为主计划：主标记互换，存入记录（= 储蓄池）随主计划转移。
        /// 返回保存是否成功（复审 R2：保存失败时调用方可如实反馈，而不是假装成功）。
        @discardableResult
        static func makePrimary(_ plan: SavingsPlan, context: ModelContext) -> Bool {
            let actions = SavingsPoolMigration.switchPrimaryActions(plans: snapshots(context: context), to: plan.uuid)
            return apply(actions, context: context)
        }

        /// 删除主计划并把储蓄池交给指定备用方案：先切主（记录随之转移），再删旧主（此时它已无记录）。
        /// 存入历史一笔不丢。
        static func deletePrimary(_ plan: SavingsPlan, promoting successor: SavingsPlan, context: ModelContext) {
            guard plan.uuid != successor.uuid else { return }
            makePrimary(successor, context: context)
            delete(plan, context: context)
        }

        /// 用户确认把旧版备用方案自带的独立资金并入主计划（记录改挂主计划，本金转为一条可见记录）。
        @discardableResult
        static func mergeLegacyFunds(of backup: SavingsPlan, context: ModelContext) -> Bool {
            let all = snapshots(context: context)
            guard let primary = all.first(where: \.isPrimary),
                  let backupSnapshot = all.first(where: { $0.id == backup.uuid }) else { return false }
            return apply(SavingsPoolMigration.mergeLegacyFundsActions(backup: backupSnapshot, primary: primary),
                         context: context)
        }

        /// 执行纯函数产出的动作序列（顺序执行，一次保存）。
        /// 复审 R2：保存失败时显式捕获并如实返回 false——动作虽已在内存上下文中生效，
        /// 但未落库；调用方据此反馈失败，后续任一成功保存会把完整动作集一并落库（动作集本身自洽）。
        /// 日志不含任何金额与计划名。
        @discardableResult
        static func apply(_ actions: [SavingsPoolAction], context: ModelContext) -> Bool {
            guard !actions.isEmpty else { return true }
            let all = (try? context.fetch(plans())) ?? []
            let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.uuid, $0) })
            for action in actions {
                switch action {
                case .setPrimary(let id):
                    byID[id]?.isPrimary = true
                    byID[id]?.updatedAt = Date()
                case .clearPrimary(let id):
                    byID[id]?.isPrimary = false
                    byID[id]?.updatedAt = Date()
                case .moveContributions(let from, let to):
                    guard byID[to] != nil else { continue }
                    for record in contributions(of: from, context: context) {
                        record.planUUID = to
                    }
                case .moveInitial(let from, let to):
                    guard let source = byID[from], let targetPlan = byID[to], source.initialCents > 0 else { continue }
                    let (summed, overflow) = targetPlan.initialCents
                        .addingReportingOverflow(source.initialCents)
                    targetPlan.initialCents = overflow ? Int64.max : summed
                    source.initialCents = 0
                    source.updatedAt = Date()
                    targetPlan.updatedAt = Date()
                case .convertInitialToContribution(let planID, let toPrimary, let amount, let date, let note):
                    guard let plan = byID[planID], byID[toPrimary] != nil, amount > 0 else { continue }
                    context.insert(SavingsContribution(planUUID: toPrimary, amountCents: amount,
                                                       contributionDate: date, note: note))
                    plan.initialCents = 0
                    plan.updatedAt = Date()
                }
            }
            do {
                try context.save()
                return true
            } catch {
                NSLog("SavingsPlans.apply save failed: \(String(describing: error))")
                return false
            }
        }
    }
}
