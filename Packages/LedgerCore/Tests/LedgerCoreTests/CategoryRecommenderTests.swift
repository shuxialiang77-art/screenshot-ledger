import XCTest
@testable import LedgerCore

final class CategoryRecommenderTests: XCTestCase {

    func testMerchantKeywords() {
        XCTAssertEqual(CategoryRecommender.recommend(type: .expense, merchant: "瑞幸咖啡", contextText: ""), "餐饮")
        XCTAssertEqual(CategoryRecommender.recommend(type: .expense, merchant: "星巴克", contextText: ""), "餐饮")
        XCTAssertEqual(CategoryRecommender.recommend(type: .expense, merchant: "滴滴出行", contextText: ""), "交通")
        XCTAssertEqual(CategoryRecommender.recommend(type: .expense, merchant: "盒马", contextText: ""), "购物")
        XCTAssertEqual(CategoryRecommender.recommend(type: .expense, merchant: "麦当劳", contextText: ""), "餐饮")
    }

    func testContextFallback() {
        XCTAssertEqual(CategoryRecommender.recommend(type: .expense, merchant: nil, contextText: "话费充值"), "订阅")
        XCTAssertEqual(CategoryRecommender.recommend(type: .expense, merchant: nil, contextText: "医院 挂号费"), "医疗")
    }

    func testLearnedCategoryWins() {
        // 用户把「瑞幸」长期归为 其他 的极端情况：学习结果优先
        XCTAssertEqual(CategoryRecommender.recommend(type: .expense, merchant: "瑞幸咖啡", contextText: "", learnedCategory: "其他"), "其他")
    }

    func testIncomeCategories() {
        XCTAssertEqual(CategoryRecommender.recommend(type: .income, merchant: nil, contextText: "工资"), "工资")
        XCTAssertEqual(CategoryRecommender.recommend(type: .income, merchant: nil, contextText: "退款成功"), "退款")
        XCTAssertEqual(CategoryRecommender.recommend(type: .income, merchant: nil, contextText: "年终奖"), "奖金")
    }

    func testFallbackToOther() {
        XCTAssertEqual(CategoryRecommender.recommend(type: .expense, merchant: "无名商户", contextText: "无关键词内容"), "其他")
    }

    /// Stage 40：菜品/主食高频词 + 泛化后缀兜底（用户原话「辣子鸡拌面」→ 餐饮）。
    func testGenericDishWords() {
        XCTAssertEqual(CategoryRecommender.recommend(type: .expense, merchant: "老王辣子鸡拌面", contextText: ""), "餐饮")
        XCTAssertEqual(CategoryRecommender.recommend(type: .expense, merchant: "杨国福麻辣烫", contextText: ""), "餐饮")
        XCTAssertEqual(CategoryRecommender.recommend(type: .expense, merchant: "川渝小面", contextText: ""), "餐饮")   // 后缀兜底（面）
        XCTAssertEqual(CategoryRecommender.recommend(type: .expense, merchant: "阿姨盖浇饭", contextText: ""), "餐饮") // 后缀兜底（饭）
        XCTAssertEqual(CategoryRecommender.recommend(type: .expense, merchant: "皮蛋瘦肉粥", contextText: ""), "餐饮") // 后缀兜底（粥）
    }

    /// 后缀兜底不误伤：主表先行命中照旧；「面膜/面料」不以「面」结尾不命中；
    /// 「奶粉/面粉」由主表归购物；contextText 走主表 contains、不参与后缀兜底。
    func testSuffixRulesDoNotMisfire() {
        XCTAssertEqual(CategoryRecommender.recommend(type: .expense, merchant: "南航机票", contextText: ""), "旅行")
        XCTAssertEqual(CategoryRecommender.recommend(type: .expense, merchant: "景区门票", contextText: ""), "旅行")
        XCTAssertEqual(CategoryRecommender.recommend(type: .expense, merchant: "雅诗兰黛面膜", contextText: ""), "其他")
        XCTAssertEqual(CategoryRecommender.recommend(type: .expense, merchant: "爱他美奶粉", contextText: ""), "购物")
        XCTAssertEqual(CategoryRecommender.recommend(type: .expense, merchant: "金龙鱼面粉", contextText: ""), "购物")
        XCTAssertEqual(CategoryRecommender.recommend(type: .expense, merchant: "无名商户", contextText: "点了碗拌面"), "餐饮")
    }

    func testSystemSeeds() {
        XCTAssertEqual(SystemCategories.expense.count, 12)
        XCTAssertEqual(SystemCategories.income.count, 6)
        XCTAssertNil(SystemCategories.expense.first { $0.symbol.hasPrefix("emoji") })
    }
}
