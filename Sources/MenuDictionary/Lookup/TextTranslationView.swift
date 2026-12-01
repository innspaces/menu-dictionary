import SwiftUI

/// 标题和复制按钮停在阅读区顶部，长译文在其下方独立滚动。
struct TextTranslationView: View {
    let result: TextTranslation
    let isReadingWindow: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: isReadingWindow ? 14 : 8) {
            HStack {
                TranslationHeading(title: "译文", icon: .language)
                    .font(isReadingWindow ? .headline : .system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(result.translation, forType: .string)
                } label: {
                    if isReadingWindow {
                        Label { Text("复制") } icon: { TablerIcon.copy.sized(15) }
                    } else {
                        TablerIcon.copy.sized(15)
                    }
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("复制译文")
                .help("复制译文")
            }

            ScrollView {
                Text(result.translation)
                    .font(.system(size: isReadingWindow ? 21 : 18))
                    .lineSpacing(isReadingWindow ? 7 : 4)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .defaultScrollAnchor(.top)
        }
        .padding(isReadingWindow ? 0 : 8)
    }
}
