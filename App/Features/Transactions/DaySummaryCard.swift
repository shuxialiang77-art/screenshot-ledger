import SwiftUI
import LedgerCore

/// 当日汇总卡（选中某日时替换原「只看 X」文字条）：总笔数 / 总收入 / 总支出 / 当日结余。
/// 2×2 而非一行四格：窄屏 + 大 Dynamic Type 下四列金额必截断；「查看整月」沿用
/// txn.dayFilter.clear（UITest 依赖，Stage 22 空态恢复入口）。
/// 金额全部走 MoneyFormatter；支出不着色、收入主题 income 色、负结余不着红（项目规则）。
struct DaySummaryCard: View {
    @Environment(\.appTheme) private var theme
    let day: Date
    let aggregate: DayAggregate?
    /// 点「查看整月」：清除日过滤、回整月流水。
    let onShowWholeMonth: () -> Void

    private var count: Int { aggregate?.count ?? 0 }
    private var incomeCents: Int64 { aggregate?.incomeCents ?? 0 }
    private var expenseCents: Int64 { aggregate?.expenseCents ?? 0 }
    /// 结余 = 收入 − 支出（Int64 分；两数均来自已聚合的正数，相减不会溢出）。
    private var netCents: Int64 { incomeCents - expenseCents }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.s2) {
            HStack(spacing: DS.s2) {
                Image(systemName: "line.3.horizontal.decrease.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(theme.palette.brand)
                Text("只看 \(TxnDisplay.dayTitle(for: day))")
                    .font(.footnote.weight(.medium))
                    .lineLimit(1)
                Spacer(minLength: DS.s2)
                Button("查看整月") { onShowWholeMonth() }
                    .font(.footnote.weight(.medium))
                    .buttonStyle(.borderless) // List 行内按钮默认样式会整行接管点击
                    .accessibilityIdentifier("txn.dayFilter.clear")
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())],
                      spacing: DS.s1) {
                metric("总笔数", "\(count) 笔", color: .primary)
                metric("总收入", MoneyFormatter.string(cents: incomeCents), color: theme.palette.income)
                metric("总支出", MoneyFormatter.string(cents: expenseCents), color: .primary)
                metric("当日结余", MoneyFormatter.signed(cents: netCents), color: .primary)
            }
        }
        .padding(DS.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themeCard(radius: DS.cornerS)
        .accessibilityElement(children: .contain)
    }

    private func metric(_ title: String, _ value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title) \(value)")
    }
}
