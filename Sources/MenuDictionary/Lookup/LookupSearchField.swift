import SwiftUI

/// 查词输入区域，提供清空和提交操作。
struct LookupSearchField: View {
    static let height: CGFloat = 44

    @Binding var query: String
    let focus: FocusState<Bool>.Binding
    let historySelectionRevision: Int
    let onSubmit: () -> Void
    @State private var selection: TextSelection?
    @State private var selectOnFirstFocus = true

    var body: some View {
        HStack(spacing: 9) {
            TablerIcon.search.sized(17)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            TextField("查词或翻译文本", text: $query, selection: $selection)
                .font(.system(size: 16, weight: .medium))
                .textFieldStyle(.plain)
                .disableAutocorrection(true)
                .foregroundStyle(.primary)
                .focused(focus)
                .onChange(of: focus.wrappedValue, initial: true) { _, focused in
                    guard focused, selectOnFirstFocus else { return }
                    selectOnFirstFocus = false
                    if !query.isEmpty { selection = TextSelection(range: query.startIndex..<query.endIndex) }
                }
                .onChange(of: historySelectionRevision) {
                    focus.wrappedValue = true
                    selection = TextSelection(range: query.startIndex..<query.endIndex)
                }
                .onSubmit { onSubmit() }
                .help("在菜单或词条详情按 ↑ 回看最近查过的词，按 ↓ 返回")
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
                .accessibilityLabel("清空搜索")
            }
        }
        .padding(.horizontal, 11)
        .frame(height: Self.height)
        .background(.primary.opacity(0.055), in: .rect(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(.primary.opacity(0.075), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }
}
