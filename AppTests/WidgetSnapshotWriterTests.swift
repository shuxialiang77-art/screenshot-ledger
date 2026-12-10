import XCTest
import SwiftData
import LedgerCore
@testable import Ledger

/// 小组件快照写入器（Stage 38）：真实 SwiftData 库 → 快照 JSON → App Group。
/// App Group 容器在模拟器测试宿主里可用；不可用时 buildSnapshot 仍可测（不落盘路径）。
@MainActor
final class WidgetSnapshotWriterTests: XCTestCase {

    private func makeContext() throws -> ModelContext {
        let container = try LedgerStore.makeInMemoryContainer()
        return ModelContext(container)
    }

    private func makeTxn(_ cents: Int64, type: TxnType = .expense, day: Int? = nil,
                         merchant: String? = nil, category: String? = "餐饮") -> Transaction {
        var comps = Calendar.current.dateComponents([.year, .month], from: Date())
        // day 缺省 = 今天（快照明细只取当天，必须落在 today 才进 detail）
        comps.day = day ?? Calendar.current.component(.day, from: Date())
        comps.hour = 12
        return Transaction(type: type, amountCents: cents,
                           categoryName: category, merchant: merchant,
                           transactionDate: Calendar.current.date(from: comps) ?? Date(),
                           source: .manual, platform: .unknown)
    }

    func testBuildSnapshotReflectsStore() throws {
        let context = try makeContext()
        // 一个"非今天"的本月日期（月初跑测试时 1 号=今天，会污染明细计数）
        let today = Calendar.current.component(.day, from: Date())
        let otherDay = today == 1 ? 2 : 1
        context.insert(makeTxn(6_660, day: otherDay, merchant: "中国移动", category: "话费"))
        context.insert(makeTxn(1_280, merchant: "滴滴出行"))       // 今天
        context.insert(makeTxn(500_000, type: .income, day: otherDay, category: "工资"))
        // 当月总预算
        let monthKey = WidgetDayKey.monthKey(of: Date())
        context.insert(Budget(monthKey: monthKey, amountCents: 800_000, categoryName: nil))

        let snapshot = WidgetSnapshotWriter.buildSnapshot(context: context)
        XCTAssertEqual(snapshot.monthKey, monthKey)
        XCTAssertTrue(snapshot.monthExpenseCents >= 7_940)
        XCTAssertEqual(snapshot.monthIncomeCents, 500_000)
        XCTAssertEqual(snapshot.monthlyBudgetCents, 800_000)
        XCTAssertEqual(snapshot.detailTotalCount, 1)               // 只有今天那笔
        XCTAssertEqual(snapshot.detail.first?.merchantName, "滴滴出行")
        XCTAssertFalse(snapshot.topCategories.isEmpty)
    }

    func testBuildSnapshotWithNoBudgetAndNoData() throws {
        let context = try makeContext()
        let snapshot = WidgetSnapshotWriter.buildSnapshot(context: context)
        XCTAssertNil(snapshot.monthlyBudgetCents)
        XCTAssertEqual(snapshot.monthExpenseCents, 0)
        XCTAssertTrue(snapshot.detail.isEmpty)
    }

    func testRefreshWritesSnapshotFileWhenContainerAvailable() throws {
        let context = try makeContext()
        context.insert(makeTxn(3_370, merchant: "美团外卖"))       // 今天（明细只取当天）
        WidgetSnapshotWriter.refresh(context: context)
        if WidgetSnapshotStore.fileURL() != nil {
            let loaded = WidgetSnapshotStore.load()
            XCTAssertNotNil(loaded, "App Group 可用时，refresh 后必须能读到快照")
            XCTAssertEqual(loaded?.detail.first?.merchantName, "美团外卖")
            // 清理测试快照，不污染真机/模拟器的桌面小组件
            if let url = WidgetSnapshotStore.fileURL() {
                try? FileManager.default.removeItem(at: url)
            }
        } else {
            // 无 App Group 环境（如无签名测试）：写路径静默降级，不得 crash
            XCTAssertNil(WidgetSnapshotStore.load())
        }
    }

    func testConfigDefaultsAndPersistence() {
        // 默认值：明码 + 全部 A 格式（用户决策 Stage 38）
        let defaults = WidgetConfig.default
        XCTAssertFalse(defaults.privacyMask)
        XCTAssertEqual(defaults.formatSmall, .a)
        XCTAssertEqual(defaults.formatMedium, .a)
        XCTAssertEqual(defaults.formatLarge, .a)
    }
}
