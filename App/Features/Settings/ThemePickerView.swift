import SwiftUI

/// 设置 → 外观 → 主题：三选一，点选即时生效（@AppStorage 持久化，ThemeRoot 读取）。
struct ThemePickerView: View {
    @AppStorage("selectedAppTheme") private var selectedThemeRaw = AppTheme.clean.rawValue
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appTheme) private var theme

    var body: some View {
        List {
            Section {
                ForEach(AppTheme.allCases) { option in
                    Button {
                        selectedThemeRaw = option.rawValue
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        HStack(spacing: DS.s3) {
                            ThemePreview(palette: option.palette(for: colorScheme))
                                .frame(width: 72, height: 54)
                                .accessibilityHidden(true)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(option.title)
                                    .font(.headline)
                                    .foregroundStyle(theme.palette.primaryText)
                                Text(option.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(theme.palette.secondaryText)
                            }

                            Spacer()

                            if selectedThemeRaw == option.rawValue {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(theme.palette.brand)
                                    .accessibilityHidden(true)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(option.title)
                    .accessibilityAddTraits(selectedThemeRaw == option.rawValue ? [.isSelected] : [])
                    .listRowBackground(theme.palette.cardBackground)
                }
            } header: {
                Text("外观")
            } footer: {
                Text("主题会立即应用，并跟随系统浅色或深色外观。复古牛皮纸下账单详情会变成小票样式。")
            }
        }
        .scrollContentBackground(.hidden)
        .background { ThemePageBackground() }
        .navigationTitle("主题")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 迷你主题预览缩略图：纯色块模拟（页面底 + 卡片 + 品牌条），不用截图素材。
private struct ThemePreview: View {
    let palette: ThemePalette

    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(palette.pageBackground)
            .overlay {
                VStack(alignment: .leading, spacing: 5) {
                    Capsule()
                        .fill(palette.primaryText)
                        .frame(width: 25, height: 4)
                    RoundedRectangle(cornerRadius: 4)
                        .fill(palette.cardBackground)
                        .overlay {
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(palette.border.opacity(0.7), lineWidth: 0.5)
                        }
                        .frame(height: 18)
                    Capsule()
                        .fill(palette.brand)
                        .frame(width: 30, height: 6)
                }
                .padding(7)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(palette.border.opacity(0.5), lineWidth: 0.5)
            }
    }
}
