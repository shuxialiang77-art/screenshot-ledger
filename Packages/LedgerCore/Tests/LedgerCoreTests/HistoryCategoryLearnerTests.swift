import XCTest
@testable import LedgerCore

/// 历史明细模糊学习（Stage 40）：精确/互含/备注命中、90 天窗、采纳门槛、平分取最近。
final class HistoryCategoryLearnerTests: XCTestCase {

    /// 固定基准时刻（只做相对天数运算，值本身无意义）。
    private var now: Date { Date(timeIntervalSince1970: 1_765_171_200) }

    private func cand(_ merchant: String? = nil, note: String? = nil, category: String?,
                      daysAgo: Double = 1) -> HistoryCategoryLearner.Candidate {
        HistoryCategoryLearner.Candidate(merchant: merchant, note: note, category: category,
                                         date: now.addingTimeInterval(-daysAgo * 86400))
    }

    private func suggest(_ query: String, _ candidates: [HistoryCategoryLearner.Candidate]) -> String? {
        HistoryCategoryLearner.suggestCategory(query: query, candidates: candidates, now: now)
    }

    func testExactMerchantHit() {
        XCTAssertEqual(suggest("辣子鸡拌面", [cand("辣子鸡拌面", category: "餐饮")]), "餐饮")
    }

    /// 互含双向：历史商户包含输入；输入包含历史商户（先记过简称）。
    func testContainmentBothDirections() {
        XCTAssertEqual(suggest("辣子鸡拌面", [cand("老王辣子鸡拌面大王", category: "餐饮")]), "餐饮")
        XCTAssertEqual(suggest("辣子鸡拌面加蛋", [cand("辣子鸡拌面", category: "餐饮")]), "餐饮")
    }

    /// 短互含（重叠片段仅 2 字）是弱信号：单条不足以推荐，两条才达门槛
    /// （Arena 复审 2026-12-08 P0-2：防「美团」连上「美团买菜」这类短前缀误判）。
    /// 片段 ≥3 字仍是明确互含，单条可采纳（「星巴克」↔「星巴克臻选店」）。
    func testShortOverlapContainmentNeedsSecondHit() {
        XCTAssertNil(suggest("美团", [cand("美团买菜", category: "购物")]))
        XCTAssertEqual(suggest("美团", [
            cand("美团买菜", category: "购物", daysAgo: 3),
            cand("美团买菜", category: "购物", daysAgo: 10),
        ]), "购物")
        XCTAssertEqual(suggest("星巴克", [cand("星巴克臻选店", category: "餐饮")]), "餐饮")
    }

    /// 备注命中是弱信号：单条不足以推荐，两条叠加才达门槛。
    func testNoteHitNeedsTwo() {
        XCTAssertNil(suggest("辣子鸡拌面", [
            cand("楼下小店", note: "和同事吃辣子鸡拌面", category: "餐饮"),
        ]))
        XCTAssertEqual(suggest("辣子鸡拌面", [
            cand("楼下小店", note: "和同事吃辣子鸡拌面", category: "餐饮"),
            cand("楼下小店", note: "又点辣子鸡拌面", category: "餐饮"),
        ]), "餐饮")
    }

    /// 与商户学习规则同窗：90 天内有效，超窗不再自动套用。
    func testWindowExpiry() {
        XCTAssertEqual(suggest("辣子鸡拌面", [cand("辣子鸡拌面", category: "餐饮", daysAgo: 90)]), "餐饮")
        XCTAssertNil(suggest("辣子鸡拌面", [cand("辣子鸡拌面", category: "餐饮", daysAgo: 91)]))
    }

    /// 单字查询拒绝（「面」太泛，误连面大）。
    func testShortQueryRejected() {
        XCTAssertNil(suggest("面", [cand("牛肉面", category: "餐饮")]))
    }

    /// 同分取最近一次使用。
    func testTieBreakByRecency() {
        XCTAssertEqual(suggest("辣子鸡拌面", [
            cand("辣子鸡拌面外卖", category: "餐饮", daysAgo: 10),
            cand("辣子鸡拌面团购", category: "娱乐", daysAgo: 2),
        ]), "娱乐")
    }

    /// 分数优先于新近：两条互含（4 分）胜过一条精确（3 分）。
    func testPrefersHigherScore() {
        XCTAssertEqual(suggest("辣子鸡拌面", [
            cand("辣子鸡拌面", category: "餐饮", daysAgo: 5),
            cand("辣子鸡拌面二号店", category: "餐饮", daysAgo: 6),
            cand("辣子鸡拌面", category: "购物", daysAgo: 1),
        ]), "餐饮")
    }

    /// 无相关历史 / 分类为空的记录不参与。
    func testNoMatchOrEmptyCategory() {
        XCTAssertNil(suggest("辣子鸡拌面", [cand("瑞幸咖啡", category: "餐饮")]))
        XCTAssertNil(suggest("辣子鸡拌面", [cand("辣子鸡拌面", category: nil)]))
        XCTAssertNil(suggest("", [cand("辣子鸡拌面", category: "餐饮")]))
    }
}
