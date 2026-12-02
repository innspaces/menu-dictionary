import SwiftUI

/// 用相同字号和换行宽度测量原文。到达上限后，编辑器在原位滚动。
struct SourceTextEditor: View {
    @Binding var text: String
    let focus: FocusState<Bool>.Binding
    let maximumHeight: CGFloat
    let highlight: NSRange?
    @State private var measuredHeight: CGFloat = 0

    var body: some View {
        // 零宽字符让空输入和结尾换行也占据一个可编辑的行高。
        Text(verbatim: text + "\u{200B}")
            .lineLimit(10)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measuredHeight = $0 }
            .hidden()
            .accessibilityHidden(true)
            .frame(maxHeight: maximumHeight, alignment: .top)
            .fixedSize(horizontal: false, vertical: true)
            .overlay {
                TextEditor(text: $text)
                    .scrollContentBackground(.hidden)
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicators(measuredHeight > maximumHeight ? .automatic : .never)
                    .focused(focus)
                    .accessibilityLabel("原文")
                    .accessibilityIdentifier("detail.source")
                    .overlay { SourceHighlight(range: highlight).accessibilityHidden(true) }
            }
            .font(.system(size: 18))
            .lineSpacing(4)
    }
}
