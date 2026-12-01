import SwiftUI

/// 显示带单行简义的候选，使用冷蓝色标记键盘选中项。
struct SuggestionList: View {
    static let rowHeight: CGFloat = 40

    let entries: [Suggestion]
    let selectedIndex: Int?
    let onSelect: (Suggestion) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.offset) { index, suggestion in
                let isSelected = index == selectedIndex
                Button {
                    onSelect(suggestion)
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(suggestion.entry)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .layoutPriority(1)
                        Text(suggestion.explain)
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if isSelected {
                            TablerIcon.enter.sized(13)
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                    }
                    .padding(.horizontal, 9)
                    .frame(height: Self.rowHeight)
                    .background(
                        isSelected ? AppTheme.accent.opacity(0.17) : Color.clear,
                        in: .rect(cornerRadius: 8)
                    )
                    .contentShape(.rect(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}
