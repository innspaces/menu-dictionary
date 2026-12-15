import SwiftUI

/// 单词和释义各占一行，回车标记只占用单词行，移动选区不会挤压简义。
struct SuggestionList: View {
    static let rowHeight: CGFloat = 58
    private static let enterSize: CGFloat = 15
    private static let rowInset: CGFloat = 10

    let entries: [Suggestion]
    let selectedIndex: Int?
    let onSelect: (Suggestion) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered: Int?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.offset) { index, suggestion in
                let selected = index == selectedIndex
                Button {
                    onSelect(suggestion)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: suggestion.entry)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(selected ? AppTheme.accentText : .primary)
                            .lineLimit(1)
                            .padding(.trailing, Self.enterSize + 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        let meanings = suggestion.briefMeanings
                        ViewThatFits(in: .horizontal) {
                            Text(verbatim: suggestion.explain).fixedSize()
                            if meanings.count == 2 {
                                Text(verbatim: meanings.joined(separator: "；")).fixedSize()
                            }
                            Text(verbatim: meanings.first ?? suggestion.explain)
                        }
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    }
                    .padding(.horizontal, Self.rowInset)
                    .frame(height: Self.rowHeight)
                    .contentShape(.rect)
                    .background(.primary.opacity(hovered == index && !selected ? 0.05 : 0), in: .rect(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .id(index)
                .onHover { inside in
                    if inside { hovered = index } else if hovered == index { hovered = nil }
                }
                .help(suggestion.entry + "\n" + suggestion.explain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: selected)
            }
        }
        .background(alignment: .top) {
            if let selectedIndex {
                // 整个列表共用一个回车图标，随选中背景一起移动，连续按键时不再逐行淡入淡出。
                RoundedRectangle(cornerRadius: 10)
                    .fill(AppTheme.selection)
                    .frame(height: Self.rowHeight)
                    .overlay(alignment: .trailing) {
                        TablerIcon.enter.sized(Self.enterSize)
                            .foregroundStyle(AppTheme.accentText)
                            .padding(.trailing, Self.rowInset)
                            .padding(.bottom, 20) // 为下方简义和行距留出空间，对齐单词行。
                    }
                    .offset(y: CGFloat(selectedIndex) * Self.rowHeight)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: selectedIndex)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}
