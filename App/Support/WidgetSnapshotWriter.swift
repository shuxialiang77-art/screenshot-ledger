import Foundation
import SwiftData
import WidgetKit
import LedgerCore

/// 主 App → 小组件的快照刷新（Stage 38）。
///
/// 时机（写快照很便宜，宁多勿少）：
/// - 回前台 / 冷启动（补完定期账单后，见 MainTabView）
/// - 退后台（本次会话所有写路径的兜底——不在 58 处 save 各挂钩子）
/// - 快捷指令意图落账后（App 可能只在后台执行意图）
/// - `-demoData` 播种后（DEBUG）
///
/// 小组件端自己的 Timeline：零点重拉（今日/昨日翻篇）+ 翻篇未更新每小时重试。
@MainActor
enum WidgetSnapshotWriter {

    /// 全量重建快照 → 原子写入 App Group → 请求系统刷新全部小组件 Timeline。
    static func refresh(context: ModelContext, now: Date = Date()) {
        syncConfigTheme()
        WidgetSnapshotStore.write(buildSnapshot(context: context, now: now))
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// 把主 App 当前主题（@AppStorage "selectedAppTheme"）同步进小组件配置。
    /// 主题存在主 App 的 defaults，小组件进程读不到，必须经 App Group 的 WidgetConfig 传递；
    /// 挂在每次快照刷新兜底（换主题 → 退后台 → 小组件即换肤）。
    static func syncConfigTheme() {
        var config = WidgetConfigStore.load()
        let theme = UserDefaults.standard.string(forKey: "selectedAppTheme") ?? "clean"
        guard config.theme != theme else { return }
        config.theme = theme
        WidgetConfigStore.save(config)
    }

    /// 只构建不落盘（设置页实时预览用，渲染的就是小组件本体视图）。
    static func buildSnapshot(context: ModelContext, now: Date = Date()) -> WidgetSnapshot {
        let calendar = Calendar.current
        let entries = ((try? context.fetch(
            FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.transactionDate)]))
        ) ?? []).map(\.ledgerEntry)

        let comps = calendar.dateComponents([.year, .month], from: now)
        let monthKey = WidgetDayKey.monthKey(year: comps.year ?? 2026, month: comps.month ?? 1)
        var descriptor = FetchDescriptor<Budget>(
            predicate: #Predicate { $0.monthKey == monthKey && $0.categoryName == nil })
        descriptor.fetchLimit = 1
        let monthlyBudget = (try? context.fetch(descriptor))?.first

        return WidgetSnapshotBuilder.build(
            entries: entries,
            monthlyBudgetCents: monthlyBudget?.amountCents,
            now: now,
            calendar: calendar,
            netExpenseMode: optionalBool("netExpenseMode", default: true),
            weekStartMonday: optionalBool("weekStartMonday", default: true),
            customRangeStart: customRangeStart,
            customRangeEnd: customRangeEnd)
    }

    /// 收支页自定义区间（Stage 35 @AppStorage，epoch 秒）。键不存在 → nil（组件 C 显示引导态）。
    /// 结束早于开始时对齐统计页语义（dayRange 内部会交换）。
    private static var customRangeStart: Date? {
        guard let start = optionalDouble("statsCustomStartAt"), start > 0 else { return nil }
        return Date(timeIntervalSince1970: start)
    }

    private static var customRangeEnd: Date? {
        guard let end = optionalDouble("statsCustomEndAt"), end > 0 else { return nil }
        return Date(timeIntervalSince1970: end)
    }

    private static func optionalDouble(_ key: String) -> Double? {
        UserDefaults.standard.object(forKey: key) as? Double
    }

    /// @AppStorage 同源读法：键不存在时回落到 SwiftUI 侧的默认值
    /// （UserDefaults.bool 对缺省键返回 false，与 @AppStorage(default:) 语义不同，必须区分）。
    private static func optionalBool(_ key: String, default defaultValue: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? defaultValue
    }
}
