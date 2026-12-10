import XCTest
@testable import LedgerCore

/// 快速文字解析：口语短句 → 记账草稿（Stage 37）。
/// 基准时间 2026-12-07 21:05:00（周一，上海）——日期语义（裸周X/上周X/N号）全部相对它断言。
final class QuickTextParserTests: XCTestCase {

    // MARK: - 基准

    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return c
    }

    /// 2026-12-07 是周一。
    private var now: Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 21, minute: 5, second: 0))!
    }

    private func date(_ year: Int, _ month: Int, _ day: Int,
                      _ hour: Int = 21, _ minute: Int = 5, _ second: Int = 0) -> Date {
        cal.date(from: DateComponents(year: year, month: month, day: day,
                                      hour: hour, minute: minute, second: second))!
    }

    private func parse(_ text: String,
                       now: Date? = nil,
                       learned: ((String) -> String?)? = nil,
                       expense: Set<String> = [],
                       income: Set<String> = []) -> QuickTextDraft {
        QuickTextParser.parse(text, now: now ?? self.now, calendar: cal,
                              learnedLookup: learned,
                              expenseCategories: expense, incomeCategories: income)
    }

    /// 断言日期的年月日（时刻另测）。
    private func assertDay(_ draft: QuickTextDraft, _ year: Int, _ month: Int, _ day: Int,
                           _ word: String? = nil, file: StaticString = #filePath, line: UInt = #line) {
        let comps = cal.dateComponents([.year, .month, .day], from: draft.date)
        XCTAssertEqual(comps.year, year, "年", file: file, line: line)
        XCTAssertEqual(comps.month, month, "月", file: file, line: line)
        XCTAssertEqual(comps.day, day, "日", file: file, line: line)
        XCTAssertEqual(draft.dateWord, word, "日期词", file: file, line: line)
    }

    /// 断言时刻沿用基准时间（21:05:00）。
    private func assertClockCarried(_ draft: QuickTextDraft,
                                    file: StaticString = #filePath, line: UInt = #line) {
        let comps = cal.dateComponents([.hour, .minute, .second], from: draft.date)
        XCTAssertEqual(comps.hour, 21, file: file, line: line)
        XCTAssertEqual(comps.minute, 5, file: file, line: line)
        XCTAssertEqual(comps.second, 0, file: file, line: line)
    }

    // MARK: - ① 金额

    func testAmountWithMerchantAndCategory() {
        let d = parse("奶茶 15")
        XCTAssertEqual(d.amountCents, 1500)
        XCTAssertEqual(d.merchant, "奶茶")
        XCTAssertEqual(d.category, "餐饮")
        XCTAssertEqual(d.type, .expense)
        XCTAssertNil(d.dateWord)
        XCTAssertEqual(d.date, now)   // 未提日期 = 基准时间
    }

    func testAmountAdjacentNoSpace() {
        XCTAssertEqual(parse("奶茶15").amountCents, 1500)
        XCTAssertEqual(parse("奶茶15").merchant, "奶茶")
    }

    func testCurrencyPrefix() {
        let d = parse("¥15 咖啡")
        XCTAssertEqual(d.amountCents, 1500)
        XCTAssertEqual(d.merchant, "咖啡")
        XCTAssertEqual(d.category, "餐饮")
    }

    func testDecimalAmount() {
        let d = parse("15.5 打车")
        XCTAssertEqual(d.amountCents, 1550)
        XCTAssertEqual(d.category, "交通")
        XCTAssertEqual(d.merchant, "打车")
    }

    func testYuanSuffix() {
        let d = parse("超市 15元")
        XCTAssertEqual(d.amountCents, 1500)
        XCTAssertEqual(d.category, "购物")
    }

    func testGroupingDigits() {
        XCTAssertEqual(parse("京东 1,299.00").amountCents, 129900)
    }

    /// `12.3` 是金额不是日期（只有 `-` 分隔才是日期）。
    func testDecimalIsNotDate() {
        let d = parse("12.3 奶茶")
        XCTAssertEqual(d.amountCents, 1230)
        XCTAssertNil(d.dateWord)
        XCTAssertEqual(d.category, "餐饮")
    }

    /// 三位小数 MoneyParser 拒绝 → 金额 nil，token 仍消费不进商户。
    func testTripleDecimalRejected() {
        let d = parse("奶茶 15.005")
        XCTAssertNil(d.amountCents)
        XCTAssertEqual(d.merchant, "奶茶")
    }

    func testOverCapRejected() {
        XCTAssertNil(parse("100000000").amountCents)   // > ¥99,999,999.99 上限
    }

    /// 带 ¥/元 标记者优先于更靠右的裸数字。
    func testMarkerBeatsRightmost() {
        XCTAssertEqual(parse("奶茶 15 ¥3").amountCents, 300)
    }

    /// 同为裸数字取最右（记账口语金额常在句尾）。
    func testRightmostPlainWins() {
        let d = parse("奶茶 15 水 3")
        XCTAssertEqual(d.amountCents, 300)
        XCTAssertEqual(d.merchant, "奶茶 水")
    }

    /// 量词数字（2人）不作金额、连量词一起消费，残字不进商户。
    func testCounterExcludedAndConsumed() {
        let d = parse("星巴克 2人 58")
        XCTAssertEqual(d.amountCents, 5800)
        XCTAssertEqual(d.merchant, "星巴克")
        XCTAssertEqual(d.category, "餐饮")
    }

    func testCounterZhang() {
        let d = parse("电影 2张 90")
        XCTAssertEqual(d.amountCents, 9000)
        XCTAssertEqual(d.merchant, "电影")
        XCTAssertEqual(d.category, "娱乐")
    }

    func testFullWidthNormalized() {
        XCTAssertEqual(parse("１５ 奶茶").amountCents, 1500)
        XCTAssertEqual(parse("奶茶 ￥15").amountCents, 1500)
    }

    func testAmountOnly() {
        let d = parse("15")
        XCTAssertEqual(d.amountCents, 1500)
        XCTAssertNil(d.merchant)
        XCTAssertNil(d.category)
    }

    // MARK: - ② 相对日期

    func testYesterdayMerchantBrandCategory() {
        let d = parse("昨天霸王茶姬15")
        XCTAssertEqual(d.amountCents, 1500)
        XCTAssertEqual(d.merchant, "霸王茶姬")
        XCTAssertEqual(d.category, "餐饮")   // 品牌词 → 餐饮（用户原话「霸王茶姬是奶茶名称」）
        assertDay(d, 2026, 12, 6, "昨天")    // 周一 12-07 → 昨天 12-06
        assertClockCarried(d)                // 时刻沿用基准（晚上补昨天的账 → 昨天晚上）
    }

    /// Stage 40（用户原话）：菜品/主食短句也要自动识别分类。
    func testDishStapleWordsAutoCategory() {
        let d = parse("辣子鸡拌面 23")
        XCTAssertEqual(d.amountCents, 2300)
        XCTAssertEqual(d.merchant, "辣子鸡拌面")
        XCTAssertEqual(d.category, "餐饮")   // 主表「拌面」命中（即便未命中也有后缀兜底）
        let d2 = parse("昨天霸王茶姬 24")
        XCTAssertEqual(d2.amountCents, 2400)
        XCTAssertEqual(d2.merchant, "霸王茶姬")
        XCTAssertEqual(d2.category, "餐饮")
        assertDay(d2, 2026, 12, 6, "昨天")
    }

    func testQiantian() {
        assertDay(parse("前天 12.5"), 2026, 12, 5, "前天")
        XCTAssertEqual(parse("前天 12.5").amountCents, 1250)
    }

    func testDaqiantian() {
        assertDay(parse("大前天 30"), 2026, 12, 4, "大前天")
    }

    func testToday() {
        assertDay(parse("今天 20"), 2026, 12, 7, "今天")
    }

    func testZuori() {
        assertDay(parse("昨日 55"), 2026, 12, 6, "昨日")
    }

    // MARK: - ③ 星期

    /// 今天周一 12-07：裸「周三」= 最近已过的 12-02。
    func testBareWeekdayMostRecentPast() {
        let d = parse("周三咖啡 28")
        assertDay(d, 2026, 12, 2, "周三")
        XCTAssertEqual(d.category, "餐饮")
        XCTAssertEqual(d.merchant, "咖啡")
    }

    /// 今天就是周三时，裸「周三」= 今天。
    func testBareWeekdayTodayIsSameDay() {
        let wednesday = date(2026, 12, 9, 12, 0, 0)
        let d = parse("周三 20", now: wednesday)
        assertDay(d, 2026, 12, 9, "周三")
    }

    func testLastWeekWeekday() {
        let d = parse("上周三打车 20")
        assertDay(d, 2026, 12, 2, "上周三")   // 本周周三 = 12-09 → 上周 = 12-02
        XCTAssertEqual(d.category, "交通")
    }

    /// 「下周X」是唯一允许的未来日期。
    func testNextWeekWeekdayFutureAllowed() {
        let d = parse("下周三房租 1200")
        assertDay(d, 2026, 12, 16, "下周三")
        XCTAssertEqual(d.category, "居住")
    }

    /// 「本周X」= 本周的 X（字面义，可为未来）。
    func testThisWeekWeekdayLiteral() {
        assertDay(parse("本周五 50"), 2026, 12, 11, "本周五")
    }

    /// 「礼拜天」无前缀 = 裸周日 → 最近已过的（本周日 12-13 在未来 → 上周日 12-06）。
    func testLibaiTian() {
        assertDay(parse("礼拜天 60"), 2026, 12, 6, "礼拜天")
    }

    // MARK: - ④ 绝对日期

    func testMonthDayWithMerchant() {
        let d = parse("12月3日午饭 30")
        assertDay(d, 2026, 12, 3, "12月3日")
        XCTAssertEqual(d.merchant, "午饭")
        XCTAssertEqual(d.category, "餐饮")
        XCTAssertEqual(d.amountCents, 3000)
    }

    func testMonthDayHao() {
        assertDay(parse("11月20号 88"), 2026, 11, 20, "11月20号")
    }

    /// 今年范围内未来 → 回退去年（去年 12 月的账 1 月补记同理）。
    func testMonthDayFutureRollsBackYear() {
        assertDay(parse("12月31日 100"), 2025, 12, 31, "12月31日")
    }

    /// 「N号」：本月 ≤ 今天取本月。
    func testDayOnlyThisMonth() {
        let d = parse("3号水电 120")
        assertDay(d, 2026, 12, 3, "3号")
        XCTAssertEqual(d.category, "居住")
        XCTAssertEqual(d.merchant, "水电")
    }

    /// 「N号」已过本月该日 → 往前一月。
    func testDayOnlyRollsPrevMonth() {
        let second = date(2026, 12, 2, 9, 0, 0)
        let d = parse("3号 20", now: second)
        assertDay(d, 2026, 11, 3, "3号")
    }

    func testExplicitYearDate() {
        let d = parse("2026-12-03 超市 88")
        assertDay(d, 2026, 12, 3, "2026-12-03")
        XCTAssertEqual(d.category, "购物")
    }

    func testShortMonthDay() {
        let d = parse("12-03 话费 50")
        assertDay(d, 2026, 12, 3, "12-03")
        XCTAssertEqual(d.category, "订阅")
    }

    /// 结构性垃圾（13月40日）被消费：不产生日期、不混进商户。
    func testInvalidMonthDayConsumedAsGarbage() {
        let d = parse("13月40日 奶茶 15")
        XCTAssertNil(d.dateWord)
        XCTAssertEqual(d.date, now)
        XCTAssertEqual(d.merchant, "奶茶")
        XCTAssertEqual(d.amountCents, 1500)
    }

    func testFutureExplicitYearRejected() {
        let d = parse("2099-01-01 50")
        XCTAssertNil(d.dateWord)
        XCTAssertEqual(d.date, now)
        XCTAssertEqual(d.amountCents, 5000)
    }

    /// 裸数字日期（15-20）月份非法时不消费，按金额候选处理（右位 20 入账，奶茶保留商户）。
    func testBareNumericDateFallbackToAmount() {
        let d = parse("奶茶 15-20")
        XCTAssertNil(d.dateWord)
        XCTAssertEqual(d.amountCents, 2000)
        XCTAssertEqual(d.merchant, "奶茶")
    }

    // MARK: - ⑤ 收入词

    func testSalaryIncome() {
        let d = parse("工资 8500")
        XCTAssertEqual(d.type, .income)
        XCTAssertEqual(d.amountCents, 850000)
        XCTAssertEqual(d.category, "工资")
        XCTAssertNil(d.merchant)
        XCTAssertEqual(d.incomeWord, "工资")
    }

    func testBonusIncome() {
        let d = parse("奖金 1000")
        XCTAssertEqual(d.type, .income)
        XCTAssertEqual(d.category, "奖金")
    }

    /// 年终奖最长优先，不被「奖金」截胡。
    func testNianzhongjiangBeforeBonus() {
        XCTAssertEqual(parse("年终奖 20000").incomeWord, "年终奖")
    }

    func testBaoxiaoIncome() {
        let d = parse("报销 45")
        XCTAssertEqual(d.type, .income)
        XCTAssertNil(d.category)   // 收入词表无「报销」→ 不强行归类
    }

    func testTuikuanIncome() {
        let d = parse("退款 30")
        XCTAssertEqual(d.type, .income)
        XCTAssertEqual(d.category, "退款")
    }

    /// 「红包」触发收入但收入词表无对应分类 → nil（不误用人情类）。
    func testHongbaoIncomeNoCategory() {
        let d = parse("红包 200")
        XCTAssertEqual(d.type, .income)
        XCTAssertNil(d.category)
    }

    // MARK: - ⑥ 分类推断

    /// 学习规则最高优先（覆盖内置关键词）。
    func testLearnedRuleBeatsKeyword() {
        let d = parse("霸王茶姬 15", learned: { $0 == "霸王茶姬" ? "奶茶单列" : nil })
        XCTAssertEqual(d.category, "奶茶单列")
    }

    /// 分类名直说：整句剩余就是分类名 → 商户留空。
    func testSpokenCategoryExpense() {
        let d = parse("餐饮 30", expense: ["餐饮", "购物"])
        XCTAssertEqual(d.category, "餐饮")
        XCTAssertNil(d.merchant)
    }

    /// 关键词命中但结果非「其他」以外时（无命中）不动分类。
    func testNoKeywordHitLeavesCategoryNil() {
        let d = parse("无所谓的东西 20")
        XCTAssertNil(d.category)
        XCTAssertEqual(d.merchant, "无所谓的东西")
    }

    /// 品牌词表扩充（Stage 37）：茶饮品牌 → 餐饮。
    func testTeaBrandKeywords() {
        for brand in ["茶百道", "古茗", "沪上阿姨", "茶颜悦色"] {
            XCTAssertEqual(parse("\(brand) 15").category, "餐饮", brand)
        }
    }

    // MARK: - ⑦ 商户剥离与空态

    func testStripLeadingVerbs() {
        let d = parse("花了 30 买咖啡")
        XCTAssertEqual(d.amountCents, 3000)
        XCTAssertEqual(d.merchant, "咖啡")
    }

    func testStripTrailingWords() {
        let d = parse("咖啡的钱 20")
        XCTAssertEqual(d.merchant, "咖啡")
    }

    func testNoAmountStillFillsOthers() {
        let d = parse("奶茶")
        XCTAssertNil(d.amountCents)
        XCTAssertEqual(d.merchant, "奶茶")
        XCTAssertEqual(d.category, "餐饮")
    }

    func testEmptyInput() {
        let d = parse("")
        XCTAssertNil(d.amountCents)
        XCTAssertNil(d.merchant)
        XCTAssertNil(d.category)
        XCTAssertNil(d.dateWord)
        XCTAssertEqual(d.type, .expense)
        XCTAssertEqual(d.date, now)
    }

    func testWhitespaceOnlyInput() {
        XCTAssertNil(parse("   ").merchant)
    }

    func testPunctuationTrimmed() {
        XCTAssertEqual(parse("奶茶，15。").merchant, "奶茶")
        XCTAssertEqual(parse("奶茶，15。").amountCents, 1500)
    }

    /// 中文年份形式「2026年12月3日」：monthDay 消费日期、年份数字按计数消费。
    func testChineseYearForm() {
        let d = parse("2026年12月3日 超市 88")
        assertDay(d, 2026, 12, 3, "12月3日")
        XCTAssertEqual(d.amountCents, 8800)
        XCTAssertEqual(d.merchant, "超市")
    }
}
