import SwiftUI
import LedgerCore

/// 首页右上的双动作入口（UI 方案 §3.2）：点按展开「截图 / 手动」，长按直接截图记账。
struct EntryFAB: View {
    var onScreenshot: () -> Void
    var onManual: () -> Void

    @Environment(\.appTheme) private var theme
    @State private var expanded = false

    var body: some View {
        HStack(spacing: DS.s2) {
            if expanded {
                miniButton(symbol: "doc.text.viewfinder", label: "截图") {
                    collapse(); onScreenshot()
                }
                .transition(.scale(scale: 0.6).combined(with: .opacity))
                miniButton(symbol: "square.and.pencil", label: "手动") {
                    collapse(); onManual()
                }
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
            Button {
                if expanded {
                    collapse()
                } else {
                    withAnimation(.spring(duration: 0.35)) { expanded = true }
                    UISelectionFeedbackGenerator().selectionChanged()
                    scheduleAutoCollapse()
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(theme.palette.brand, in: Circle())
                    .rotationEffect(.degrees(expanded ? 45 : 0))
                    .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("add.menu")
            .accessibilityLabel("记一笔")
            .onLongPressGesture(minimumDuration: 0.4) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                collapse()
                onScreenshot()
            }
        }
    }

    private func miniButton(symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(label, systemImage: symbol)
                .font(.footnote.weight(.medium))
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.bordered)
        .tint(theme.palette.brand)
        .accessibilityIdentifier("fab.\(label)")
    }

    private func collapse() {
        withAnimation(.spring(duration: 0.3)) { expanded = false }
    }

    /// 展开后无操作自动收回（UI 方案 §3.2）。
    private func scheduleAutoCollapse() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [expanded] in
            if expanded { collapse() }
        }
    }
}

/// 环比 chip：比上月 +x% / −x%（无上期数据时隐藏）。
/// 口径（2026-12 用户要求）：首页两个模块传「日均环比」（总额 ÷ 有支出记录天数），
/// 用 `init(change:metric:)` 并把 metric 设为「日均」，chip 文案随之带出口径；
/// 原始总额环比仅保留给统计页等区间场景，用 `init(current:previous:)`。
struct ComparisonChip: View {
    let change: Double?
    /// 口径名（如「日均」），插在「比上月」之后；空 = 不说明。
    var metric: String = ""
    /// 对比期名（B2 修复 2026-12-10 交互审查：年档比的是去年，不得硬编码「上月」）。
    var period: String = "上月"

    init(current: Int64, previous: Int64, period: String = "上月") {
        self.change = LedgerAggregator.monthOverMonthPercent(current: current, previous: previous)
        self.period = period
    }

    /// 调用方已算好的环比百分比（如日均口径）；nil 时整个 chip 隐藏。
    init(change: Double?, metric: String = "", period: String = "上月") {
        self.change = change
        self.metric = metric
        self.period = period
    }

    var body: some View {
        if let change {
            let down = change < 0
            Label {
                Text("比\(period)\(metric) \(change >= 0 ? "+" : "")\(String(format: "%.0f", change))%")
            } icon: {
                Image(systemName: down ? "arrow.down.right" : "arrow.up.right")
            }
            .font(.caption.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(down ? Color.green : Color.orange)
            .padding(.horizontal, DS.s2)
            .padding(.vertical, 3)
            .background((down ? Color.green : Color.orange).opacity(0.12), in: Capsule())
        }
    }
}
