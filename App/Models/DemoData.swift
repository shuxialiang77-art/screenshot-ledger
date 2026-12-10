import Foundation
import SwiftData
import LedgerCore

/// DEBUG 演示数据（spec §53）：用于检查 UI / 图表 / 搜索 / 统计 / 暗色模式。Release 不含。
enum DemoData {

    static func insertSampleData(context: ModelContext) {
        // `-resetDemoData`（DEBUG/UI 测试专用）：先清空再播种，保证测试间数据隔离；
        // 不带该参数时幂等：已有账目不重复插入（重复启动 -demoData 不会翻倍）。
        if ProcessInfo.processInfo.arguments.contains("-resetDemoData") {
            clearAll(context: context)
        }
        // 安全可花演示发薪日（Stage 44）：放在账目守卫**之前**——老演示库升级时账目段早退，
        // 但发薪日不是账目数据，仍要补上（幂等）。-payday argv 是显式覆盖（截图审查/UITest），让位。
        if ProcessInfo.processInfo.arguments.contains("-payday") == false {
            UserDefaults.standard.set(10, forKey: PaydaySetting.defaultsKey)
        }
        let cal = RecurringCalendar.current
        func date(_ dayOffset: Int, hour: Int, minute: Int = 0) -> Date {
            cal.date(byAdding: .day, value: dayOffset, to: cal.startOfDay(for: Date()))!
                .addingTimeInterval(TimeInterval(hour * 3600 + minute * 60))
        }

        // 愿望清单演示：一近达成（新手机 85%）、一刚起步（爬山装备 19%）、一已达成未归档
        // （游戏卡带 100%），覆盖首页行式清单三种状态；符号全部取自 WishCreateSheet.symbolChoices。
        let existingWishes = (try? context.fetchCount(FetchDescriptor<Wish>())) ?? 0
        if existingWishes == 0 {
            let phone = Wish(name: "新手机", targetCents: 599_900, symbol: "smartphone",
                             note: "旧机抵扣一部分",
                             deadline: cal.date(byAdding: .day, value: 40, to: cal.startOfDay(for: Date())))
            context.insert(phone)
            let hike = Wish(name: "周末爬山装备", targetCents: 80_000, symbol: "figure.run")
            context.insert(hike)
            let cartridge = Wish(name: "游戏卡带", targetCents: 30_000, symbol: "gamecontroller.fill")
            context.insert(cartridge)
            context.insert(WishDeposit(wishUUID: phone.uuid, amountCents: 200_000,
                                       depositedAt: date(-12, hour: 21), note: "双十一没囤货"))
            context.insert(WishDeposit(wishUUID: phone.uuid, amountCents: 180_000,
                                       depositedAt: date(-5, hour: 20), note: "少打两次车"))
            context.insert(WishDeposit(wishUUID: phone.uuid, amountCents: 130_000,
                                       depositedAt: date(-1, hour: 22)))
            context.insert(WishDeposit(wishUUID: hike.uuid, amountCents: 15_000,
                                       depositedAt: date(-3, hour: 19), note: "没喝奶茶"))
            context.insert(WishDeposit(wishUUID: cartridge.uuid, amountCents: 30_000,
                                       depositedAt: date(-9, hour: 20), note: "一次攒齐"))
        }


        let existing = (try? context.fetchCount(FetchDescriptor<Transaction>())) ?? 0
        guard existing == 0 else { return }

        // 京东原支出（供下方退款关联演示）
        let jdOriginal = Transaction(type: .expense, amountCents: 28_900, categoryName: "购物",
                                     merchant: "京东", transactionDate: date(-16, hour: 21),
                                     source: .screenshotPicker, platform: .alipay,
                                     accountName: SystemAccounts.name(for: .alipay))
        context.insert(jdOriginal)

        let samples: [(Int, Int, Int, TxnType, Int64, String, String?, TxnSource, PayPlatform)] = [
            // (天偏移, 时, 分, 类型, 分, 分类, 商户, 来源, 平台)
            (0, 8, 32, .expense, 1990, "餐饮", "瑞幸咖啡", .screenshotPicker, .alipay),
            (0, 12, 15, .expense, 2850, "交通", "滴滴出行", .screenshotPicker, .wechat),
            (0, 18, 40, .expense, 6800, "订阅", "Apple", .manual, .unknown),
            (-1, 9, 5, .expense, 2390, "餐饮", "肯德基", .screenshotPicker, .wechat),
            (-1, 15, 22, .expense, 8630, "购物", "盒马", .screenshotPicker, .alipay),
            (-2, 11, 0, .expense, 15900, "购物", "优衣库", .manual, .unknown),
            (-2, 20, 30, .expense, 4590, "娱乐", "万达电影", .screenshotPicker, .wechat),
            (-3, 10, 0, .expense, 12000, "人情", "同事婚礼随礼", .manual, .unknown),
            (-4, 7, 45, .expense, 1280, "餐饮", "永和大王", .screenshotPicker, .alipay),
            (-5, 13, 10, .expense, 32500, "数码", "小米之家", .manual, .unknown),
            (-6, 17, 55, .expense, 2990, "交通", "中石化加油", .screenshotPicker, .alipay),
            (-8, 10, 20, .expense, 12800, "旅行", "如家酒店", .manual, .unknown),
            (-12, 9, 0, .expense, 9900, "医疗", "同仁堂药店", .manual, .unknown),
            (-20, 16, 0, .expense, 59900, "居住", "自如房租", .manual, .unknown),
        ]

        for (offset, hour, minute, type, cents, category, merchant, source, platform) in samples {
            // 可报销演示（T5）：海底捞一笔带标记，便于目检徽标与滑动往返。
            // 注意：必须走 init 参数——对未 insert 的 @Model 实例调属性 setter 会让该行插入失败。
            let txn = Transaction(
                type: type,
                amountCents: cents,
                categoryName: category,
                merchant: merchant,
                transactionDate: date(offset, hour: hour, minute: minute),
                source: source,
                platform: platform,
                accountName: SystemAccounts.name(for: platform),
                isReimbursable: merchant == "海底捞")
            context.insert(txn)
        }

        // 专项集合演示（Stage 30，必须排在账目守卫之后：种子自带 2 笔账目，提前插入会让
        // 上面的 existing 守卫误判「已有账目」而跳过全部主演示数据——2026-11-25 全量 UI 测试踩中）。
        // 一场进行中的演唱会（带预算，首页可见）+ 一场早已结束的旅行（结束超 7 天，
        // 只在「全部专项」按年分组里出现）。独立幂等守卫（老演示库升级时补种）。
        let existingCollections = (try? context.fetchCount(FetchDescriptor<SpendingCollection>())) ?? 0
        if existingCollections == 0 {
            let concert = SpendingCollection(name: "火星演唱会", symbol: "music.note", note: "内场票已买",
                                             startDate: date(-4, hour: 9), endDate: date(0, hour: 22),
                                             budgetCents: 250_000)
            context.insert(concert)
            let trip = SpendingCollection(name: "杭州两日游", symbol: "airplane",
                                          startDate: date(-35, hour: 9), endDate: date(-33, hour: 20))
            context.insert(trip)
            context.insert(Transaction(type: .expense, amountCents: 15_800, categoryName: "娱乐",
                                       merchant: "大麦网", transactionDate: date(-4, hour: 10),
                                       source: .manual, collectionUUID: concert.uuid))
            context.insert(Transaction(type: .expense, amountCents: 8_900, categoryName: "购物",
                                       merchant: "演唱会周边", transactionDate: date(-1, hour: 20),
                                       source: .manual, collectionUUID: concert.uuid))
        }

        // 海底捞（可报销演示行）固定放**上月 15 日**：UITest 的「上月」导航锚点不能随运行日期漂移
        // （date(-10) 在每月 11 日起会落回本月，测试「上月未找到海底捞行」的日期地雷，2026-11-11 实测踩中）。
        // 2026-11-18 二次踩雷：「上月同日 + 15 天」会跨月（11-18 → 算出 11-02 落回本月）。
        // 正确做法 = 当月 1 日 − 1 个月 + 14 天，永远精确落在上月 15 日。
        let firstOfThisMonth = cal.date(from: cal.dateComponents([.year, .month], from: Date()))!
        let firstOfLastMonth = cal.date(byAdding: .month, value: -1, to: firstOfThisMonth)!
        let haidilaoDate = firstOfLastMonth.addingTimeInterval(14 * 86_400 + 12 * 3600)
        context.insert(Transaction(
            type: .expense,
            amountCents: 4290,
            categoryName: "餐饮",
            merchant: "海底捞",
            transactionDate: haidilaoDate,
            source: .screenshotPicker,
            platform: .wechat,
            accountName: SystemAccounts.name(for: .wechat),
            isReimbursable: true))

        // 商户归一演示（Stage 42）：海底捞（互含 ≥3 字 → 自动归一，主名=笔数最多的「海底捞」）；
        // 美团/美团外卖（2 字互含 → 只进建议清单，餐饮下钻页出黄色提示条）；永和大王/永和豆浆
        // （前缀+编辑距离 → 建议清单）。覆盖提示条、别名披露、管理页三区各一种样例。
        let normalizeSamples: [(Int, Int, Int, Int64, String)] = [
            (-2, 12, 8, 3800, "海底捞"),
            (-5, 19, 24, 5200, "海底捞"),
            (-7, 18, 42, 4590, "海底捞火锅"),
            (-3, 8, 15, 990, "永和豆浆"),
            (-1, 12, 30, 3550, "美团外卖"),
            (-6, 19, 5, 2980, "美团外卖"),
            (-2, 18, 55, 2400, "美团"),
        ]
        for (offset, hour, minute, cents, merchant) in normalizeSamples {
            context.insert(Transaction(
                type: .expense,
                amountCents: cents,
                categoryName: "餐饮",
                merchant: merchant,
                transactionDate: date(offset, hour: hour, minute: minute),
                source: .screenshotPicker,
                platform: .wechat,
                accountName: SystemAccounts.name(for: .wechat)))
        }

        // 大额不进预算演示（Stage 43）：两笔一次性大额标记 excludeFromBudget。
        // 预算页「已花」不含它们（6000 预算若被计入会直接爆到 290%），统计与排行照常如实计入；
        // 预算页出现「另有 2 笔大额 ¥16,480 未计入预算」提示行。锚定当月 3/5 日，不随运行日漂移。
        let budgetExemptSamples: [(day: Int, cents: Int64, category: String, merchant: String, note: String)] = [
            (3, 1_288_000, "购物", "苏宁易购", "冰箱洗衣机，装修收尾"),
            (5, 360_000, "旅行", "携程旅行", "春节回家的机票"),
        ]
        for sample in budgetExemptSamples {
            context.insert(Transaction(
                type: .expense,
                amountCents: sample.cents,
                categoryName: sample.category,
                merchant: sample.merchant,
                note: sample.note,
                transactionDate: firstOfThisMonth.addingTimeInterval(TimeInterval(sample.day * 86_400 + 15 * 3600)),
                source: .manual,
                excludeFromBudget: true,
                accountName: SystemAccounts.name(for: .unknown)))
        }

        // 安全可花演示（Stage 44）：工资按发薪日锚定本/上周期起点，奖金（旁路默认不计入）
        // 落在本周期内；再补一笔周期内的大额机票（可花明细页「其中大额」演示）。
        // 锚定周期而非相对天数：任何运行日打开都恰好命中当前周期。当天运行时刻可能早于锚点时刻
        //（如发薪日早上 8 点），日期一律钳到 ≤ now，保证「已到账/已发生」语义成立。
        let now = Date()
        if let cycle = SafeToSpend.cycle(payDay: 10, now: now, calendar: cal) {
            let salaryDate = min(max(cycle.start.addingTimeInterval(9 * 3600), cycle.start), now)
            context.insert(Transaction(type: .income, amountCents: 1_200_000, categoryName: "工资",
                                       note: nil, transactionDate: salaryDate,
                                       source: .manual, accountName: "银行卡"))
            let prevMonthFirst = cal.date(byAdding: .month, value: -1,
                                          to: cal.date(from: cal.dateComponents([.year, .month],
                                                                               from: cycle.start))!)!
            let prevPayday = SafeToSpend.paydayDate(inMonthOf: prevMonthFirst, payDay: 10, calendar: cal)
            context.insert(Transaction(type: .income, amountCents: 1_200_000, categoryName: "工资",
                                       note: nil, transactionDate: prevPayday.addingTimeInterval(9 * 3600),
                                       source: .manual, accountName: "银行卡"))
            let bonusDate = min(max(cycle.start, now.addingTimeInterval(-3_600)), now)
            context.insert(Transaction(type: .income, amountCents: 800_000, categoryName: "奖金",
                                       note: "季度奖", transactionDate: bonusDate,
                                       source: .manual, accountName: "银行卡"))
            let bigInCycleDate = min(max(cycle.start.addingTimeInterval(2 * 86_400 + 15 * 3600),
                                         cycle.start.addingTimeInterval(3_600)), now)
            context.insert(Transaction(type: .expense, amountCents: 360_000, categoryName: "旅行",
                                       merchant: "东航", note: "回老家的机票",
                                       transactionDate: bigInCycleDate,
                                       source: .manual, excludeFromBudget: true,
                                       accountName: SystemAccounts.name(for: .unknown)))
        }

        // 转账演示（钱迹对标）：工资卡 → 微信，不计收支只动两端余额
        context.insert(Transaction(type: .transfer, amountCents: 50_000, categoryName: nil,
                                   transactionDate: date(-3, hour: 9), source: .manual,
                                   accountName: "银行卡", toAccountName: "微信"))

        // 退款（关联原支出）：净支出口径演示
        context.insert(Transaction(type: .income, amountCents: 15_000, categoryName: "退款",
                                   merchant: "京东", transactionDate: date(-14, hour: 11),
                                   source: .screenshotPicker, platform: .alipay,
                                   isRefund: true, relatedTransactionId: jdOriginal.uuid,
                                   accountName: SystemAccounts.name(for: .alipay)))
        // 不计入统计：垫付类（统计/预算/日历整体跳过，但仍影响账户余额）
        context.insert(Transaction(type: .expense, amountCents: 20_000, categoryName: "人情",
                                   merchant: "团购接龙", note: "帮同事代付，回款后删除标记",
                                   transactionDate: date(-7, hour: 19), source: .manual,
                                   excludeFromStats: true,
                                   accountName: SystemAccounts.name(for: .unknown)))

        // 本月预算（总 + 分类）演示
        let monthKey = MonthKey.key(for: Date(), calendar: cal)
        context.insert(Budget(monthKey: monthKey, amountCents: 600_000))
        context.insert(Budget(monthKey: monthKey, amountCents: 150_000, categoryName: "餐饮"))

        // 历史月预算演示（2026-12 新版预算页）：给两个月前播种总预算 + 两笔大额支出，
        // 复现「首页切历史月 → 超支横幅 → 预算页看花在哪」的场景。日期锚定该月 1 日 + N 天，
        // 不随运行日漂移；该月另有房租定期账单（effectiveFrom 早于它），合计稳定超支。
        let firstOfDemoPastMonth = cal.date(from: cal.dateComponents(
            [.year, .month],
            from: cal.date(byAdding: .month, value: -2, to: cal.startOfDay(for: Date()))!))!
        let demoPastKey = MonthKey.key(for: firstOfDemoPastMonth, calendar: cal)
        context.insert(Budget(monthKey: demoPastKey, amountCents: 450_000))
        let demoPastSpends: [(dayOffset: Int, cents: Int64, category: String, merchant: String, hour: Int)] = [
            (5, 198_000, "购物", "苏宁易购", 15),
            (18, 145_000, "娱乐", "携程旅行", 20),
        ]
        for spend in demoPastSpends {
            context.insert(Transaction(
                type: .expense,
                amountCents: spend.cents,
                categoryName: spend.category,
                merchant: spend.merchant,
                transactionDate: cal.date(byAdding: .day, value: spend.dayOffset, to: firstOfDemoPastMonth)!
                    .addingTimeInterval(TimeInterval(spend.hour * 3600)),
                source: .manual))
        }

        // 定期账单演示（Stage 17）：房租三个月前就设了（effectiveFrom=startDate，真实引擎补出历史月）；
        // iCloud 上月 15 日设置；健身年卡为暂停态样例。
        let firstOfMonth = cal.date(from: cal.dateComponents([.year, .month], from: cal.startOfDay(for: Date())))!
        let rentStart = cal.date(byAdding: .month, value: -3, to: firstOfMonth)!
        let rent = RecurringBill(name: "房租", amountCents: 260_000, categoryName: "居住",
                                 accountName: "银行卡", frequency: .monthly, dayOfMonth: 1,
                                 startDate: rentStart, effectiveFrom: rentStart)
        context.insert(rent)
        let iCloudStart = cal.date(byAdding: .day, value: 14, to: cal.date(byAdding: .month, value: -1, to: firstOfMonth)!)!
        let subscription = RecurringBill(name: "iCloud", amountCents: 2_100, categoryName: "订阅",
                                         frequency: .monthly, dayOfMonth: 15,
                                         startDate: iCloudStart, effectiveFrom: iCloudStart)
        context.insert(subscription)
        let gym = RecurringBill(name: "健身年卡", amountCents: 30_000, categoryName: "运动",
                                frequency: .yearly, dayOfMonth: 1, month: 8,
                                startDate: firstOfMonth)
        context.insert(gym)
        LedgerStore.RecurringBills.pause(gym)

        // 储蓄计划演示（Stage 18 建，细化轮补目标/银行/实际存入，主计划轮补主/备用方案）：
        // 用户故事「每月存 5000，怎么存收益高」——主计划 3 个月前开始、3 年攒 20 万目标，
        // 已过去的月份各有存入（金额与计划不同），演示执行进度区与曲线「实际 vs 计划」；
        // 另建一个备用方案（3 年锁定）演示情景对比——它基于主计划储蓄池测算，不单独记录存入。
        let planStart = cal.date(byAdding: .month, value: -3, to: firstOfMonth)!
        let demoPlan = SavingsPlan(name: "每月存 5000", monthlyCents: 500_000,
                                   initialCents: 2_000_000,
                                   startDate: planStart, totalMonths: 36,
                                   strategy: .monthlySlip1Y, tier: .stateOwned,
                                   bank: .ccb, targetCents: 20_000_000)
        demoPlan.isPrimary = true
        context.insert(demoPlan)
        let planID = demoPlan.uuid
        context.insert(SavingsContribution(planUUID: planID, amountCents: 500_000,
                                           contributionDate: cal.date(byAdding: .day, value: 9, to: planStart)!,
                                           note: "工资日定存"))
        context.insert(SavingsContribution(planUUID: planID, amountCents: 450_000,
                                           contributionDate: cal.date(byAdding: .month, value: 1, to: planStart)!
                                               .addingTimeInterval(9 * 86_400)))
        context.insert(SavingsContribution(planUUID: planID, amountCents: 650_000,
                                           contributionDate: cal.date(byAdding: .month, value: 2, to: planStart)!
                                               .addingTimeInterval(12 * 86_400),
                                           note: "加班费一起存"))
        let backupPlan = SavingsPlan(name: "备用：3 年锁定", monthlyCents: 500_000,
                                     initialCents: 0,
                                     startDate: firstOfMonth, totalMonths: 36,
                                     strategy: .threeYearLock, tier: .stateOwned,
                                     bank: .ccb, targetCents: 20_000_000)
        backupPlan.isPrimary = false
        context.insert(backupPlan)

        // 心情打卡演示（T6）：近 45 天确定性心情（dayKey 字节求和取模，禁随机），
        // 让年视图 / 打卡条有数据可断言；不带 -resetDemoData 时与既有账目同规则幂等。
        let existingMoods = (try? context.fetchCount(FetchDescriptor<MoodRecord>())) ?? 0
        if existingMoods == 0 {
            let moods = MoodType.allCases
            for dayOffset in -45...(-1) {
                let day = cal.date(byAdding: .day, value: dayOffset, to: cal.startOfDay(for: Date()))!
                guard let dayKey = MoodDayKey.key(for: day, calendar: cal) else { continue }
                // 确定性：dayKey UTF-8 字节求和取模（与运行次数无关，可复现）
                let sum = dayKey.utf8.reduce(0) { $0 + Int($1) }
                context.insert(MoodRecord(dayKey: dayKey, mood: moods[sum % moods.count]))
            }
        }

        LedgerStore.RecurringBills.processDueBills(context: context)
        try? context.save()
    }

    static func clearAll(context: ModelContext) {
        try? context.delete(model: Transaction.self)
        try? context.delete(model: Budget.self)
        try? context.delete(model: MerchantRule.self)
        try? context.delete(model: RecurringBill.self)
        try? context.delete(model: SavingsPlan.self)
        try? context.delete(model: SavingsContribution.self)
        try? context.delete(model: MoodRecord.self)
        try? context.delete(model: Wish.self)
        try? context.delete(model: WishDeposit.self)
        try? context.delete(model: SpendingCollection.self)
        try? context.delete(model: MerchantGroupRule.self)
        try? context.save()
    }

    /// DEBUG 边界数据（Stage 19 Arena R1 P2-3 图表验收）：大金额 / 长分类名 / 足额退款（净支出归零）/
    /// 仅收入月（图表空态）。配合 `-demoDataEdge` 启动参数：先插基础演示数据再叠加边界样本。
    static func insertEdgeCaseData(context: ModelContext) {
        let cal = RecurringCalendar.current
        func date(_ dayOffset: Int, hour: Int) -> Date {
            cal.date(byAdding: .day, value: dayOffset, to: cal.startOfDay(for: Date()))!
                .addingTimeInterval(TimeInterval(hour * 3600))
        }
        // 大金额 + 长分类名：图例 chips / 分类排行 / 金额列不溢出不截断
        context.insert(Transaction(type: .expense, amountCents: 99_999_999,
                                   categoryName: "数码配件与智能设备",
                                   merchant: "官方商城旗舰店",
                                   transactionDate: date(-9, hour: 14),
                                   source: .manual, accountName: "银行卡"))
        // 足额退款：原支出 ¥88 全额退 → 净支出 0（净口径汇总/环形图边界）
        let fullyRefunded = Transaction(type: .expense, amountCents: 8_800, categoryName: "购物",
                                        merchant: "试算商店",
                                        transactionDate: date(-11, hour: 10),
                                        source: .manual, accountName: "微信")
        context.insert(fullyRefunded)
        context.insert(Transaction(type: .income, amountCents: 8_800, categoryName: "退款",
                                   merchant: "试算商店",
                                   transactionDate: date(-10, hour: 10),
                                   source: .manual, isRefund: true,
                                   relatedTransactionId: fullyRefunded.uuid,
                                   accountName: "微信"))
        // 上上个月仅收入（该月支出 = 0 → 图表空态 + 结余为正 + 年览零值月）
        let twoMonthsAgo = cal.date(byAdding: .month, value: -2, to: cal.startOfDay(for: Date()))!
        let comps = cal.dateComponents([.year, .month], from: twoMonthsAgo)
        if let incomeOnly = cal.date(from: DateComponents(year: comps.year ?? 2026,
                                                          month: comps.month ?? 1,
                                                          day: 15, hour: 10)) {
            context.insert(Transaction(type: .income, amountCents: 880_000, categoryName: "奖金",
                                       merchant: "季度奖", transactionDate: incomeOnly,
                                       source: .manual, accountName: "银行卡"))
        }
        try? context.save()
    }
}
