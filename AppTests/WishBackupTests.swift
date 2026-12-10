import XCTest
@testable import Ledger
import LedgerCore
import SwiftData
import SwiftUI

/// 愿望清单（v9）：备份往返 + 旧版（无 wishes 键）兼容 + 孤儿省入防护 + 级联删除。
final class WishBackupTests: XCTestCase {

    private var container: ModelContainer!
    private var context: ModelContext!

    override func setUpWithError() throws {
        container = try LedgerStore.makeInMemoryContainer()
        context = ModelContext(container)
    }

    override func tearDownWithError() throws {
        container = nil
        context = nil
    }

    private func makeWish(name: String = "新手机", target: Int64 = 599_900,
                          archived: Bool = false) -> Wish {
        let wish = Wish(name: name, targetCents: target, symbol: "smartphone",
                        note: "旧机抵扣", deadline: nil)
        if archived { wish.archivedAt = Date() }
        context.insert(wish)
        return wish
    }

    // MARK: 往返

    func testV9RoundTripWishesAndDeposits() throws {
        let wish = makeWish()
        let other = makeWish(name: "爬山装备", target: 80_000)
        other.archivedAt = Date()
        context.insert(WishDeposit(wishUUID: wish.uuid, amountCents: 200_000,
                                   depositedAt: Date(), note: "没打车"))
        context.insert(WishDeposit(wishUUID: wish.uuid, amountCents: 150_000,
                                   depositedAt: Date()))
        try? context.save()

        let wishes = (try? context.fetch(FetchDescriptor<Wish>())) ?? []
        let deposits = (try? context.fetch(FetchDescriptor<WishDeposit>())) ?? []
        let url = BackupStore.export(transactions: [], budgets: [], rules: [], accounts: [],
                                     wishes: wishes, wishDeposits: deposits)
        let backup = BackupStore.decode(try Data(contentsOf: url!))
        XCTAssertNotNil(backup)
        XCTAssertEqual(backup?.formatVersion, BackupStore.formatVersion)
        XCTAssertEqual(backup?.wishes?.count, 2)
        XCTAssertEqual(backup?.wishDeposits?.count, 2)
        XCTAssertNotNil(backup?.wishes?.first { $0.archivedAt != nil }, "归档时间必须进备份")

        // 摘要行带愿望口径
        XCTAssertTrue(BackupStore.summary(of: backup!).contains("愿望"))

        // 恢复到空库 → 全部回来，归档态保留
        let otherContainer = try LedgerStore.makeInMemoryContainer()
        let otherContext = ModelContext(otherContainer)
        BackupStore.restore(backup!, context: otherContext)
        let restoredWishes = (try? otherContext.fetch(FetchDescriptor<Wish>())) ?? []
        let restoredDeposits = (try? otherContext.fetch(FetchDescriptor<WishDeposit>())) ?? []
        XCTAssertEqual(restoredWishes.count, 2)
        XCTAssertEqual(restoredDeposits.count, 2)
        XCTAssertEqual(restoredWishes.first { $0.name == "新手机" }?.targetCents, 599_900)
        XCTAssertEqual(restoredWishes.first { $0.name == "爬山装备" }?.archivedAt?.timeIntervalSince1970 ?? 0 > 0,
                       true, "归档态必须还原")
    }

    // MARK: 旧版兼容

    func testV8BackupWithoutWishKeyDecodesNilAndPreservesExisting() throws {
        context.insert(makeWish())
        try? context.save()

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        struct V8Shape: Codable {
            var formatVersion: Int
            var exportedAt: Date
            var transactions: [String]
            var budgets: [String]
            var merchantRules: [String]
        }
        let v8JSON = try encoder.encode(V8Shape(formatVersion: 8, exportedAt: Date(),
                                                transactions: [], budgets: [], merchantRules: []))
        let backup = BackupStore.decode(v8JSON)
        XCTAssertNotNil(backup, "v8 备份必须仍可解码")
        XCTAssertNil(backup?.wishes, "v8 备份无 wishes 键")
        XCTAssertNil(backup?.wishDeposits)
        XCTAssertFalse(BackupStore.summary(of: backup!).contains("愿望"))

        BackupStore.restore(backup!, context: context)
        let after = (try? context.fetchCount(FetchDescriptor<Wish>())) ?? 0
        XCTAssertEqual(after, 1, "v8 导入不得动现有愿望")
    }

    // MARK: 合并与孤儿防护

    func testRestoreMergesByUUIDAndSkipsOrphanDeposits() throws {
        let wish = makeWish(target: 100_000)
        try? context.save()

        let url = BackupStore.export(transactions: [], budgets: [], rules: [], accounts: [])
        var backup = BackupStore.decode(try Data(contentsOf: url!))!
        backup.wishes = [BackupStore.WishDTO(uuid: wish.uuid, name: "新手机（改名）",
                                             targetCents: 200_000, symbol: nil, note: nil,
                                             deadline: nil, createdAt: Date(), updatedAt: Date(),
                                             archivedAt: nil)]
        let orphan = UUID()
        backup.wishDeposits = [
            // 挂在已存在愿望上 → 合并
            BackupStore.WishDepositDTO(uuid: UUID(), wishUUID: wish.uuid, amountCents: 50_000,
                                       depositedAt: Date(), note: nil, createdAt: Date()),
            // 挂在备份外不存在的愿望上 → 孤儿，跳过
            BackupStore.WishDepositDTO(uuid: orphan, wishUUID: UUID(), amountCents: 1,
                                       depositedAt: Date(), note: nil, createdAt: Date()),
        ]
        BackupStore.restore(backup, context: context)

        let wishes = (try? context.fetch(FetchDescriptor<Wish>())) ?? []
        let deposits = (try? context.fetch(FetchDescriptor<WishDeposit>())) ?? []
        XCTAssertEqual(wishes.count, 1, "同 uuid 合并不新增")
        XCTAssertEqual(wishes.first?.name, "新手机（改名）")
        XCTAssertEqual(wishes.first?.targetCents, 200_000)
        XCTAssertEqual(deposits.count, 1, "孤儿省入必须被跳过")
        XCTAssertEqual(deposits.first?.amountCents, 50_000)
    }

    // MARK: 级联删除

    func testDeleteWishCascadesDeposits() {
        let wish = makeWish()
        context.insert(WishDeposit(wishUUID: wish.uuid, amountCents: 10_000,
                                   depositedAt: Date()))
        context.insert(WishDeposit(wishUUID: wish.uuid, amountCents: 20_000,
                                   depositedAt: Date()))
        let survivor = makeWish(name: "别的愿望", target: 1_000)
        context.insert(WishDeposit(wishUUID: survivor.uuid, amountCents: 500,
                                   depositedAt: Date()))
        try? context.save()

        WishStore.deleteWish(wish, context: context)
        try? context.save()

        let wishes = (try? context.fetch(FetchDescriptor<Wish>())) ?? []
        let deposits = (try? context.fetch(FetchDescriptor<WishDeposit>())) ?? []
        XCTAssertEqual(wishes.map(\.name), ["别的愿望"])
        XCTAssertEqual(deposits.count, 1)
        XCTAssertEqual(deposits.first?.amountCents, 500)
    }

    // MARK: 汇总口径

    func testWishStoreSummaryFollowsWishMath() {
        let wish = makeWish(target: 10_000)
        context.insert(WishDeposit(wishUUID: wish.uuid, amountCents: 6_000,
                                   depositedAt: Date()))
        context.insert(WishDeposit(wishUUID: wish.uuid, amountCents: 6_000,
                                   depositedAt: Date()))
        let deposits = WishStore.deposits(of: wish.uuid, context: context)
        let summary = WishStore.summary(of: wish, deposits: deposits)
        XCTAssertTrue(summary.isAchieved)
        XCTAssertEqual(summary.progress, 1.0, accuracy: 1e-9)
    }

    /// Arena R1「符号验证」：愿望视图引用的 SF Symbol 必须在目标系统真实存在。
    func testWishSFSymbolsExistOnTargetSystem() {
        for name in WishCreateSheet.symbolChoices + ["star.fill"] {
            XCTAssertNotNil(UIImage(systemName: name), "SF Symbol 不存在: \(name)")
        }
    }
}
