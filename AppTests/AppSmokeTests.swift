import XCTest
@testable import Ledger
import LedgerCore
import SwiftData

final class AppSmokeTests: XCTestCase {

    func testMoneyFormatterBridge() {
        XCTAssertEqual(MoneyFormatter.string(cents: 3850), "¥38.50")
    }

    func testTransactionModelInit() {
        let txn = Transaction(type: .expense, amountCents: 1990,
                              categoryName: "餐饮", merchant: "瑞幸咖啡",
                              transactionDate: Date(), source: .screenshotPicker,
                              platform: .alipay)
        XCTAssertEqual(txn.type, .expense)
        XCTAssertEqual(txn.merchantKey, "瑞幸咖啡")
    }

    func testCSVExport() throws {
        let txn = Transaction(type: .income, amountCents: 1_200_000,
                              categoryName: "工资", transactionDate: Date(),
                              source: .manual)
        let transfer = Transaction(type: .transfer, amountCents: 5_000,
                                   categoryName: nil, transactionDate: Date(),
                                   source: .manual, accountName: "银行卡",
                                   toAccountName: "微信")
        let url = CSVExporter.export(transactions: [txn, transfer])
        XCTAssertNotNil(url)
        let raw = try Data(contentsOf: url!)
        // UTF-8 BOM 头（Excel 中文兼容）
        XCTAssertEqual(raw.prefix(3), Data([0xEF, 0xBB, 0xBF]))
        let text = String(data: raw.dropFirst(3), encoding: .utf8) ?? ""
        XCTAssertTrue(text.contains("日期,类型,金额,分类,账户,转账对方账户,商户,备注,来源,支付平台"))
        XCTAssertTrue(text.contains("12000.00"))
        XCTAssertTrue(text.contains("转账"), "转账类型应按中文导出")
        XCTAssertTrue(text.contains("银行卡,微信"), "转账两端账户应成列导出")
    }

    func testContainerCreationAndSeed() throws {
        let container = try LedgerStore.makeContainer()
        let context = ModelContext(container)
        // Ledger.Category：iOS 27 SDK 引入了同名类型，测试 target 需显式限定
        let count = try context.fetchCount(FetchDescriptor<Ledger.Category>())
        XCTAssertEqual(count, SystemCategories.all.count)
    }

    /// Flow E 横幅落账：行式账目解析 + 保存成功 + 同指纹重复拦截 + 金额文本解析（含 ¥ 前缀）。
    func testBannerCommitSavesAndDedupes() throws {
        let schema = Schema([Transaction.self, Ledger.Category.self, Budget.self, MerchantRule.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = ModelContext(container)
        let payload = """
        ¥37.02
        餐饮
        美团

        支出
        wechat
        """
        let fields = try CommitEntryIntent.parsePayload(payload)
        XCTAssertTrue(fields.note.isEmpty)
        XCTAssertEqual(fields.platform, "wechat")
        XCTAssertTrue(fields.type.contains("支出"))

        let message = try CommitEntryIntent.commit(
            amountText: fields.amount, categoryName: fields.category,
            merchant: fields.merchant, note: fields.note, date: fields.date,
            typeText: fields.type, platformRaw: fields.platform, context: context)
        XCTAssertTrue(message.contains("已记账"))
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Transaction>()), 1)

        let saved = try context.fetch(FetchDescriptor<Transaction>()).first
        XCTAssertEqual(saved?.amountCents, 3702)
        XCTAssertEqual(saved?.source, .shortcut)
        XCTAssertEqual(saved?.merchantKey, "美团")

        // 同指纹（金额/商户/平台/日期同）→ 拦截不落账
        let duplicatePayload = """
        37.02
        餐饮
        美团
        老板娘很客气
        支出
        wechat
        """
        let duplicate = try CommitEntryIntent.commit(
            payload: duplicatePayload, context: context)
        XCTAssertTrue(duplicate.contains("已经记过"))
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Transaction>()), 1)
        // 备注含换行：中间行并入备注，末两行仍是类型/平台
        XCTAssertThrowsError(try CommitEntryIntent.commit(
            payload: "没有金额\n餐饮\n\n\n支出\nwechat", context: context))
    }

    /// Flow E 键名契约：「识别截图」输出的 JSON 键必须与「横幅记账」模板
    /// 「获取词典值」的键逐字一致（2026-09-22 真机定位：英文属性名导致横幅全空值）。
    func testParseScreenshotPayloadKeysMatchTemplate() throws {
        let payload = ParseScreenshotIntent.Payload(
            amount: "¥37.02", category: "餐饮", merchant: "美团",
            note: "", type: "支出", platform: "wechat", dateInterval: 0)
        let json = try JSONEncoder().encode(payload)
        let dict = try JSONSerialization.jsonObject(with: json) as? [String: Any]
        let expected = ["金额", "分类", "商户", "备注", "类型", "平台", "时间戳"]
        for key in expected {
            XCTAssertNotNil(dict?[key], "模板取不到键「\(key)」，横幅会显示空值")
        }
        XCTAssertEqual(dict?["金额"] as? String, "¥37.02")
        XCTAssertEqual(dict?["平台"] as? String, "wechat")
    }

    /// 备份 v2 兼容：v1 旧备份（无 accounts 键、账目无账户字段）必须仍可解码并恢复（docs/03 §4）。
    func testV1BackupStillDecodableAndRestorable() throws {
        let v1JSON = """
        {
          "formatVersion": 1,
          "exportedAt": "2026-08-01T00:00:00Z",
          "transactions": [
            {"uuid": "C1A2B3D4-0000-0000-0000-000000000001", "type": "expense",
             "amountCents": 1990, "categoryName": "餐饮", "merchant": "瑞幸", "note": null,
             "transactionDate": "2026-08-02T00:00:00Z", "createdAt": "2026-08-02T00:00:00Z",
             "updatedAt": "2026-08-02T00:00:00Z", "source": "manual", "platform": "alipay",
             "isRefund": false, "excludeFromStats": false}
          ],
          "budgets": [
            {"uuid": "C1A2B3D4-0000-0000-0000-000000000002", "monthKey": "2026-08",
             "amountCents": 100000, "categoryName": "餐饮"}
          ],
          "merchantRules": []
        }
        """
        let backup = try XCTUnwrap(BackupStore.decode(Data(v1JSON.utf8)),
                                   "v1 备份应可解码（supportedVersions 含 1）")
        XCTAssertNil(backup.accounts, "v1 备份不含账户键")
        XCTAssertEqual(backup.transactions.first?.accountName, nil)

        let schema = Schema([Transaction.self, Ledger.Category.self, Budget.self,
                             MerchantRule.self, Account.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = ModelContext(container)
        let result = BackupStore.restore(backup, context: context)
        XCTAssertEqual(result.inserted, 2, "应恢复 1 笔账目 + 1 条预算")
        let restored = try context.fetch(FetchDescriptor<Transaction>()).first
        XCTAssertEqual(restored?.amountCents, 1990)
        XCTAssertEqual(restored?.accountName, nil, "v1 账目无账户字段")
    }

    /// 分类改名/删除级联（docs/03 P0-2）：改名同步账单/预算/商户记忆；删除归「其他」+删预算+记忆改指。
    func testCategoryRenameAndDeleteCascade() throws {
        let schema = Schema([Transaction.self, Ledger.Category.self, Budget.self,
                             MerchantRule.self, Account.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = ModelContext(container)

        let category = Ledger.Category(name: "零食", symbol: "cart.fill",
                                       kind: .expense, sortOrder: 90, isSystem: false)
        context.insert(category)
        context.insert(Transaction(type: .expense, amountCents: 1000, categoryName: "零食",
                                   transactionDate: Date(), source: .manual,
                                   accountName: "现金"))
        context.insert(Budget(monthKey: "2026-09", amountCents: 5000, categoryName: "零食"))
        context.insert(MerchantRule(merchantKey: "全家", categoryName: "零食"))
        try context.save()

        LedgerStore.CategoryCascade.rename(from: "零食", to: "坚果", context: context)
        XCTAssertEqual(try context.fetch(FetchDescriptor<Transaction>()).first?.categoryName, "坚果")
        XCTAssertEqual(try context.fetch(FetchDescriptor<Budget>()).first?.categoryName, "坚果")
        XCTAssertEqual(try context.fetch(FetchDescriptor<MerchantRule>()).first?.categoryName, "坚果")

        LedgerStore.CategoryCascade.delete(name: "坚果", context: context)
        context.delete(category)
        try context.save()
        let txn = try context.fetch(FetchDescriptor<Transaction>()).first
        XCTAssertEqual(txn?.categoryName, "其他", "删除分类后账单应归「其他」")
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Budget>()), 0, "该分类预算应删除")
        XCTAssertEqual(try context.fetch(FetchDescriptor<MerchantRule>()).first?.categoryName, "其他")
    }
}
