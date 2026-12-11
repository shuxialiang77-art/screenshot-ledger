import SwiftUI
import UIKit

/// 自定义数字键盘（T2 随手记账）：金额不再弹系统键盘。
/// 布局 = 左侧 3 列键块（C/DEL/.、7-9、4-6、1-3、0）+ 右列通高「完成」主按钮。
struct MoneyKeypadView: View {
    @Binding var input: MoneyInputState
    let canComplete: Bool
    let onComplete: () -> Void
    /// 完成键的 accessibilityIdentifier（不同页面区分查询；默认保持 manual.complete）。
    var completeIdentifier: String = "manual.complete"
    /// 完成键文字（A12，2026-12-11 交互审查：同名不同义——手动页「完成」= 保存落账，
    /// 拆分页同名却只是收起键盘。拆分页传「收起」如实表达动作）。
    var completeTitle: String = "完成"

    @Environment(\.appTheme) private var theme

    private enum Key: Equatable {
        case digit(Int), decimal, delete, clear, empty

        var title: String {
            switch self {
            case .digit(let v): String(v)
            case .decimal: "."
            case .delete: "DEL"
            case .clear: "C"
            case .empty: ""
            }
        }

        var accessibilityLabel: String {
            switch self {
            case .digit(let v): String(v)
            case .decimal: "小数点"
            case .delete: "退格"
            case .clear: "清空"
            case .empty: ""
            }
        }

        var identifier: String {
            switch self {
            case .digit(let v): "manual.key.\(v)"
            case .decimal: "manual.key.decimal"
            case .delete: "manual.key.delete"
            case .clear: "manual.key.clear"
            case .empty: "manual.key.empty"
            }
        }
    }

    private let rows: [[Key]] = [
        [.clear, .delete, .decimal],
        [.digit(7), .digit(8), .digit(9)],
        [.digit(4), .digit(5), .digit(6)],
        [.digit(1), .digit(2), .digit(3)],
        [.empty, .digit(0), .empty],
    ]

    /// 左块高度 = 5 行键 × 48 + 4 个间距；「完成」列与它等高（safeAreaInset 会提议全高，
    /// 按钮若用 maxHeight: .infinity 会把整个页面吃掉）。
    private let blockHeight: CGFloat = 5 * 48 + 4 * DS.s2

    var body: some View {
        HStack(spacing: DS.s2) {
            VStack(spacing: DS.s2) {
                ForEach(rows.indices, id: \.self) { rowIndex in
                    HStack(spacing: DS.s2) {
                        ForEach(rows[rowIndex].indices, id: \.self) { columnIndex in
                            keyView(rows[rowIndex][columnIndex])
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)

            Button {
                feedback()
                onComplete()
            } label: {
                Text(completeTitle)
                    .font(.headline)
                    .foregroundStyle(theme.palette.onBrand)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(KeySurfaceStyle(background: theme.palette.brand, disabled: !canComplete))
            .disabled(!canComplete)
            .accessibilityLabel(completeTitle)
            .accessibilityIdentifier(completeIdentifier)
            .frame(width: 76)
        }
        .frame(height: blockHeight)
        .padding(.horizontal, DS.s3)
        .padding(.vertical, DS.s2)
        .background(theme.palette.elevatedBackground)
    }

    @ViewBuilder
    private func keyView(_ key: Key) -> some View {
        if key == .empty {
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .accessibilityHidden(true)
        } else {
            Button {
                feedback()
                perform(key)
            } label: {
                Text(key.title)
                    .font(.title3.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(theme.palette.primaryText)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(KeySurfaceStyle(background: theme.palette.cardBackground, disabled: false))
            .accessibilityLabel(key.accessibilityLabel)
            .accessibilityIdentifier(key.identifier)
        }
    }

    private func perform(_ key: Key) {
        switch key {
        case .digit(let value): input.appendDigit(value)
        case .decimal: input.appendDecimalPoint()
        case .delete: input.deleteBackward()
        case .clear: input.clear()
        case .empty: break
        }
    }

    private func feedback() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

private struct KeySurfaceStyle: ButtonStyle {
    let background: Color
    let disabled: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                background.opacity(disabled ? 0.45 : (configuration.isPressed ? 0.68 : 1)),
                in: RoundedRectangle(cornerRadius: DS.cornerS, style: .continuous))
    }
}
