import SwiftUI

// MARK: - 小票 / 收据样式组件（竞品图 2「复古牛皮纸」账单详情视觉）

/// 顶部平直、底部锯齿撕裂边的小票外形。
struct ReceiptShape: Shape {
    var toothWidth: CGFloat = 12
    var toothDepth: CGFloat = 7

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard rect.width > 0, rect.height > 0 else { return path }

        let depth = min(max(toothDepth, 0), rect.height)
        let width = max(toothWidth, 2)
        let count = max(1, Int(ceil(rect.width / width)))
        let actualWidth = rect.width / CGFloat(count)
        let baseY = rect.maxY - depth

        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: baseY))

        for index in (0..<count).reversed() {
            let right = rect.minX + CGFloat(index + 1) * actualWidth
            let left = rect.minX + CGFloat(index) * actualWidth
            let middle = (left + right) / 2
            path.addLine(to: CGPoint(x: middle, y: rect.maxY))
            path.addLine(to: CGPoint(x: left, y: baseY))
        }

        path.closeSubpath()
        return path
    }
}

/// 虚线分隔线（小票行间）。
struct ReceiptDivider: View {
    let color: Color

    var body: some View {
        Rectangle()
            .fill(.clear)
            .frame(height: 1)
            .overlay {
                DashedLine()
                    .stroke(color, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            .accessibilityHidden(true)
    }
}

private struct DashedLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}

/// 纯装饰条形码（固定宽度序列，不编码真实数据，VoiceOver 不可见）。
struct ReceiptBarcodeDecoration: View {
    let color: Color

    private let widths: [CGFloat] = [
        2, 1, 3, 1, 2, 4, 1, 2, 1, 3,
        2, 1, 4, 1, 2, 3, 1, 2, 4, 1,
    ]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(widths.indices, id: \.self) { index in
                Rectangle()
                    .fill(color)
                    .frame(width: widths[index])
            }
        }
        .frame(height: 32)
        .accessibilityHidden(true)
    }
}

/// 小票票面容器：米白票面 + 锯齿底边 + 细描边。内容颜色由调用方用
/// theme.palette.receiptInk 指定（票面在深色模式下仍保持浅色，不能继承页面文字色）。
struct ReceiptSurface<Content: View>: View {
    @Environment(\.appTheme) private var theme
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 30)
            .background {
                ReceiptShape()
                    .fill(theme.palette.receiptBackground)
                    .shadow(color: .black.opacity(0.12), radius: 8, x: 0, y: 4)
            }
            .overlay {
                ReceiptShape()
                    .stroke(theme.palette.receiptRule.opacity(0.6), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}
