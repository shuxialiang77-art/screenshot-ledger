import SwiftUI
import LedgerCore

/// 分类五列图标网格 + 关键字搜索 + 无结果新建入口（T2 随手记账）。
/// 直接消费 SwiftData Category；颜色沿用 CategoryStyle 主题化映射。
struct CategoryGridView: View {
    let categories: [Category]
    let kind: TxnType
    let selectedName: String?
    let onSelect: (String) -> Void
    /// 无结果时的新建回调（keyword 已去空白）。
    let onCreate: (String) -> Void

    @Binding var searchText: String
    @FocusState.Binding var searchFocused: Bool

    @Environment(\.appTheme) private var theme

    private let columns = Array(repeating: GridItem(.flexible(), spacing: DS.s2), count: 5)

    private var keyword: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredCategories: [Category] {
        guard !keyword.isEmpty else { return categories }
        return categories.filter { $0.name.localizedCaseInsensitiveContains(keyword) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.s3) {
            searchField

            if filteredCategories.isEmpty {
                if !keyword.isEmpty {
                    Button {
                        searchFocused = false
                        onCreate(keyword)
                    } label: {
                        Label("新建分类“\(keyword)”", systemImage: "plus.circle")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, DS.s3)
                    }
                    .foregroundStyle(theme.palette.brand)
                    .accessibilityIdentifier("manual.category.create")
                } else {
                    Text("暂无分类，可在 设置 → 分类管理 新建。")
                        .font(.footnote)
                        .foregroundStyle(theme.palette.secondaryText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, DS.s4)
                }
            } else {
                grid
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: DS.s2) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(theme.palette.secondaryText)
            TextField("输入关键字或查找项目", text: $searchText)
                .focused($searchFocused)
                .submitLabel(.search)
                .accessibilityIdentifier("manual.category.search")
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .foregroundStyle(theme.palette.secondaryText)
                .accessibilityLabel("清空分类搜索")
            }
        }
        .padding(.horizontal, DS.s3)
        .padding(.vertical, 10)
        .background(
            theme.palette.cardBackground,
            in: RoundedRectangle(cornerRadius: DS.cornerS, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DS.cornerS, style: .continuous)
                .stroke(theme.palette.border.opacity(0.5), lineWidth: 1)
        }
    }

    private var grid: some View {
        LazyVGrid(columns: columns, spacing: DS.s3) {
            ForEach(filteredCategories) { category in
                let isSelected = selectedName == category.name
                let color = CategoryStyle.color(named: category.name, kind: kind)
                Button {
                    searchFocused = false
                    onSelect(category.name)
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: category.symbol)
                            .font(.headline)
                            .foregroundStyle(color)
                            .frame(width: 44, height: 44)
                            .background(color.opacity(0.14), in: Circle())
                            .overlay {
                                Circle().stroke(isSelected ? theme.palette.brand : .clear, lineWidth: 2)
                            }
                        Text(category.name)
                            .font(.caption2)
                            .foregroundStyle(theme.palette.primaryText)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                    }
                    .frame(maxWidth: .infinity, minHeight: 72)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(category.name)
                .accessibilityValue(isSelected ? "已选择" : "未选择")
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                .accessibilityIdentifier("manual.category.\(category.name)")
            }
        }
    }
}
