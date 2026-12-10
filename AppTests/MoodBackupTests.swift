import XCTest
@testable import Ledger
import LedgerCore
import SwiftData
import SwiftUI

/// T6 心情打卡：备份 v8 往返 + 旧版（无 moodRecords 键）兼容 + MoodStore upsert 幂等。
final class MoodBackupTests: XCTestCase {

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

    // MARK: MoodStore

    func testUpsertIsOneRecordPerDayAndOverwrites() {
        let key = MoodDayKey.key(for: Date(), calendar: .current)!
        XCTAssertTrue(LedgerStore.MoodStore.upsert(dayKey: key, mood: .happy, context: context))
        XCTAssertTrue(LedgerStore.MoodStore.upsert(dayKey: key, mood: .tired, context: context))
        let all = (try? context.fetch(FetchDescriptor<MoodRecord>())) ?? []
        XCTAssertEqual(all.count, 1, "同一天重复打卡应覆盖而非新增")
        XCTAssertEqual(all.first?.mood, .tired)
    }

    func testUpsertRejectsInvalidDayKey() {
        XCTAssertFalse(LedgerStore.MoodStore.upsert(dayKey: "2026-02-30", mood: .happy, context: context))
        XCTAssertFalse(LedgerStore.MoodStore.upsert(dayKey: "not-a-key", mood: .happy, context: context))
    }

    func testRecordsInYearSortedAndFiltered() {
        context.insert(MoodRecord(dayKey: "2026-05-01", mood: .happy))
        context.insert(MoodRecord(dayKey: "2026-01-02", mood: .calm))
        context.insert(MoodRecord(dayKey: "2025-12-31", mood: .sad))
        try? context.save()
        let records = LedgerStore.MoodStore.records(inYear: 2026, context: context)
        XCTAssertEqual(records.map(\.dayKey), ["2026-01-02", "2026-05-01"])
    }

    func testDeleteRemovesRecord() {
        let key = "2026-11-10"
        LedgerStore.MoodStore.upsert(dayKey: key, mood: .happy, context: context)
        LedgerStore.MoodStore.delete(dayKey: key, context: context)
        XCTAssertNil(LedgerStore.MoodStore.record(forDay: key, context: context))
    }

    // MARK: 备份 v8

    func testV8RoundTripMoodRecords() throws {
        context.insert(MoodRecord(dayKey: "2026-11-10", mood: .happy))
        context.insert(MoodRecord(dayKey: "2026-11-09", mood: .sad))
        try? context.save()
        let exported = (try? context.fetch(FetchDescriptor<MoodRecord>())) ?? []

        let url = BackupStore.export(transactions: [], budgets: [], rules: [],
                                     accounts: [], moodRecords: exported)
        XCTAssertNotNil(url)
        let data = try Data(contentsOf: url!)

        let restored = BackupStore.decode(data)
        XCTAssertNotNil(restored)
        XCTAssertEqual(restored?.formatVersion, BackupStore.formatVersion, "格式版本随数据升版（v13 安全可花；v12 大额不进预算；v11 商户归一映射）")
        XCTAssertEqual(restored?.moodRecords?.count, 2)
        XCTAssertEqual(restored?.moodRecords?.map(\.dayKey).sorted(),
                       ["2026-11-09", "2026-11-10"])

        // 恢复到空库 → 心情两条都回来
        let other = try LedgerStore.makeInMemoryContainer()
        let otherContext = ModelContext(other)
        BackupStore.restore(restored!, context: otherContext)
        let records = LedgerStore.MoodStore.records(inYear: 2026, context: otherContext)
        XCTAssertEqual(records.count, 2)
        XCTAssertEqual(records.first { $0.dayKey == "2026-11-10" }?.mood, .happy)
    }

    func testV7BackupWithoutMoodKeyDecodesToEmptyAndRestoresNothing() throws {
        // 构造 v7 形态 JSON：formatVersion=7、无 moodRecords 键（旧备份真实形态）
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        struct V7Shape: Codable {
            var formatVersion: Int
            var exportedAt: Date
            var transactions: [String]   // 空数组即可
            var budgets: [String]
            var merchantRules: [String]
        }
        let v7JSON = try encoder.encode(V7Shape(formatVersion: 7, exportedAt: Date(),
                                                transactions: [], budgets: [], merchantRules: []))
        let backup = BackupStore.decode(v7JSON)
        XCTAssertNotNil(backup, "v7 备份必须仍可解码")
        XCTAssertNil(backup?.moodRecords, "v7 备份无 moodRecords 键")
        XCTAssertEqual(BackupStore.summary(of: backup!).contains("心情"), false)

        let before = (try? context.fetchCount(FetchDescriptor<MoodRecord>())) ?? 0
        BackupStore.restore(backup!, context: context)
        let after = (try? context.fetchCount(FetchDescriptor<MoodRecord>())) ?? 0
        XCTAssertEqual(before, after)
    }

    func testRestoreSkipsInvalidMoodData() throws {
        // 脏数据防护：非法 dayKey / 未知 moodRaw 不落库，不中断合法条目
        let valid = BackupStore.MoodDTO(dayKey: "2026-11-10", moodRaw: "happy",
                                        createdAt: Date(), updatedAt: Date())
        let badKey = BackupStore.MoodDTO(dayKey: "2026-02-30", moodRaw: "happy",
                                         createdAt: Date(), updatedAt: Date())
        let badMood = BackupStore.MoodDTO(dayKey: "2026-11-09", moodRaw: "ecstatic",
                                          createdAt: Date(), updatedAt: Date())
        let url = BackupStore.export(transactions: [], budgets: [], rules: [], accounts: [])
        let backup = BackupStore.decode(try Data(contentsOf: url!))!
        var withMoods = backup
        withMoods.moodRecords = [valid, badKey, badMood]

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let reencoded = try encoder.encode(withMoods)
        // formatVersion 已是 8（export 产物），重新解码恢复
        let decoded = BackupStore.decode(reencoded)!
        BackupStore.restore(decoded, context: context)
        let records = (try? context.fetch(FetchDescriptor<MoodRecord>())) ?? []
        XCTAssertEqual(records.map(\.dayKey), ["2026-11-10"], "只落合法条目")
    }

    func testRestoreMergesByDayKeyOverwrite() throws {
        context.insert(MoodRecord(dayKey: "2026-11-10", mood: .calm))
        try? context.save()
        let dto = BackupStore.MoodDTO(dayKey: "2026-11-10", moodRaw: "happy",
                                      createdAt: Date(), updatedAt: Date())
        let url = BackupStore.export(transactions: [], budgets: [], rules: [], accounts: [])
        var backup = BackupStore.decode(try Data(contentsOf: url!))!
        backup.moodRecords = [dto]
        BackupStore.restore(backup, context: context)
        let records = (try? context.fetch(FetchDescriptor<MoodRecord>())) ?? []
        XCTAssertEqual(records.count, 1, "同 dayKey 合并，不新增")
        XCTAssertEqual(records.first?.mood, .happy, "备份心情覆盖现有")
    }

    /// Arena R1：同一备份内出现重复 dayKey → 按顺序后者胜出（与打卡覆盖语义一致），不崩不重。
    func testRestoreSameBackupDuplicateDayKeyLastWins() throws {
        let first = BackupStore.MoodDTO(dayKey: "2026-11-10", moodRaw: "happy",
                                        createdAt: Date(), updatedAt: Date())
        let second = BackupStore.MoodDTO(dayKey: "2026-11-10", moodRaw: "sad",
                                         createdAt: Date(), updatedAt: Date())
        let url = BackupStore.export(transactions: [], budgets: [], rules: [], accounts: [])
        var backup = BackupStore.decode(try Data(contentsOf: url!))!
        backup.moodRecords = [first, second]
        BackupStore.restore(backup, context: context)
        let records = (try? context.fetch(FetchDescriptor<MoodRecord>())) ?? []
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records.first?.mood, .sad)
    }

    /// Arena R1：v7 形态备份（无 moodRecords 键）导入已有心情的库 → 心情原样保留（nil=跳过不误删）。
    func testV7ImportPreservesExistingMoods() throws {
        context.insert(MoodRecord(dayKey: "2026-11-10", mood: .happy))
        try? context.save()

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        struct V7Shape: Codable {
            var formatVersion: Int
            var exportedAt: Date
            var transactions: [String]
            var budgets: [String]
            var merchantRules: [String]
        }
        let v7JSON = try encoder.encode(V7Shape(formatVersion: 7, exportedAt: Date(),
                                                transactions: [], budgets: [], merchantRules: []))
        let backup = BackupStore.decode(v7JSON)!
        BackupStore.restore(backup, context: context)
        let records = (try? context.fetch(FetchDescriptor<MoodRecord>())) ?? []
        XCTAssertEqual(records.count, 1, "v7 导入不得动现有心情")
        XCTAssertEqual(records.first?.mood, .happy)
    }

    /// 年查询边界：1970 与 9999 两端闭区间都能命中（9999 无"下一年"问题，上界即当年 12-31）。
    func testRecordsInYearBoundaryYears() {
        context.insert(MoodRecord(dayKey: "1970-01-01", mood: .happy))
        context.insert(MoodRecord(dayKey: "9999-12-31", mood: .sad))
        context.insert(MoodRecord(dayKey: "1969-12-31", mood: .calm)) // 范围外（理论脏数据）
        try? context.save()
        XCTAssertEqual(LedgerStore.MoodStore.records(inYear: 1970, context: context).map(\.dayKey), ["1970-01-01"])
        XCTAssertEqual(LedgerStore.MoodStore.records(inYear: 9999, context: context).map(\.dayKey), ["9999-12-31"])
    }

    /// Arena R1「符号验证结论不成立」：在目标系统用 UIImage(systemName:) 逐一验证
    /// 心情 5 符号 + 新增视图用到的全部符号，编译通过≠字符串符号存在。
    func testMoodSFSymbolsExistOnTargetSystem() {
        let moodSymbols = MoodType.allCases.map(\.symbolName)
        for name in moodSymbols {
            XCTAssertNotNil(UIImage(systemName: name), "SF Symbol 不存在: \(name)")
        }
        // 年视图入口/导航/关闭 + 分享（本功能新增视图引用的符号）
        for name in ["face.smiling", "chevron.left", "chevron.right", "xmark", "square.and.arrow.up"] {
            XCTAssertNotNil(UIImage(systemName: name), "SF Symbol 不存在: \(name)")
        }
    }

    /// Arena R1「分享票面需实测」：真实走 ImageRenderer 渲染年视图分享票面，
    /// 断言非 nil、有尺寸、按 360 宽与 scale 3 出图（验证失败路径之外的完整渲染链路）。
    @MainActor
    func testSharePaperRendersCompleteImage() throws {
        let container = try LedgerStore.makeInMemoryContainer()
        let context = ModelContext(container)
        context.insert(MoodRecord(dayKey: "2026-11-10", mood: .happy))
        try? context.save()

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let records = LedgerStore.MoodStore.records(inYear: 2026, context: context)
        let entries = records.compactMap { record in
            MoodType.parse(record.moodRaw).map { MoodEntry(dayKey: record.dayKey, mood: $0) }
        }
        let grids = try XCTUnwrap(MoodCalendarGrid.months(inYear: 2026, calendar: cal, entries: entries))
        XCTAssertEqual(grids.count, 12)

        let theme = ThemeContext(selection: .parchment,
                                 palette: AppTheme.parchment.palette(for: .light))
        let paper = MoodYearSharePaperView(year: 2026, grids: grids, calendar: cal)
            .environment(\.appTheme, theme)
        let renderer = ImageRenderer(content: paper)
        renderer.scale = 3
        renderer.proposedSize = ProposedViewSize(width: 360, height: nil)
        let image = try XCTUnwrap(renderer.uiImage, "分享票面渲染失败（App 线程外/环境缺失等）")
        XCTAssertGreaterThan(image.size.width, 300)
        XCTAssertGreaterThan(image.size.height, 300)
    }
}
