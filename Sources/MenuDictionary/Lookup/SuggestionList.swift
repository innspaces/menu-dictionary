import SwiftUI

/// 显示带单行简义的候选，使用冷蓝色标记键盘选中项。
struct SuggestionList: View {
    static let rowHeight: CGFloat = 40

    private let enterSize: CGFloat = 13

    let entries: [Suggestion]
    let selectedIndex: Int?
    let onSelect: (Suggestion) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.offset) { index, suggestion in
                let isSelected = index == selectedIndex
                Button {
                    onSelect(suggestion)
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(suggestion.entry)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .layoutPriority(1)
                        Text(suggestion.explain)
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.trailing, isSelected ? enterSize + 8 : 0)
                    .help(suggestion.explain)
                    .padding(.horizontal, 9)
                    .frame(height: Self.rowHeight)
                    .contentShape(.rect(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .background(alignment: .top) {
            if let selectedIndex {
                RoundedRectangle(cornerRadius: 8)
                    .fill(AppTheme.accent.opacity(0.17))
                    .frame(height: Self.rowHeight)
                    .overlay(alignment: .trailing) {
                        TablerIcon.enter.sized(enterSize)
                            .foregroundStyle(.secondary)
                            .padding(.trailing, 9)
                    }
                    .offset(y: CGFloat(selectedIndex) * Self.rowHeight)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: selectedIndex)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}
