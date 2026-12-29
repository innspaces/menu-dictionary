import SwiftUI

/// 查词输入区域，提供清空和提交操作。
struct LookupSearchField: View {
    static let height: CGFloat = 44

    @Binding var query: String
    let focus: FocusState<Bool>.Binding
    let onSubmit: () -> Void
    @State private var selection: TextSelection?
    @State private var selectOnFirstFocus = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 9) {
            TablerIcon.search.sized(17)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            TextField("查词或翻译文本", text: $query, selection: $selection)
                .lineLimit(1)
                .font(.system(size: 17, weight: .medium))
                .textFieldStyle(.plain)
                .disableAutocorrection(true)
                .foregroundStyle(.primary)
                .focused(focus)
                .onChange(of: focus.wrappedValue, initial: true) { _, focused in
                    guard focused, selectOnFirstFocus else { return }
                    selectOnFirstFocus = false
                    if !query.isEmpty { selection = TextSelection(range: query.startIndex..<query.endIndex) }
                }
                .onSubmit { onSubmit() }
                .accessibilityIdentifier("dictionary.search")

            if !query.isEmpty {
                Button {
                    query = ""
                    focus.wrappedValue = true
                } label: {
                    TablerIcon.clear.sized(15)
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 28)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .background { PanelActionCursor() }
                .accessibilityLabel("清空搜索")
            }
        }
        .padding(.horizontal, 11)
        .frame(height: Self.height)
        .background(.primary.opacity(0.035), in: .rect(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(focus.wrappedValue ? AppTheme.accentText.opacity(0.46) : Color.primary.opacity(0.08), lineWidth: 1)
                .shadow(color: AppTheme.accent.opacity(focus.wrappedValue ? 0.25 : 0), radius: 3)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: focus.wrappedValue)
                .allowsHitTesting(false)
        }
    }
}
