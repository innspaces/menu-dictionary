import SwiftUI

/// 两个窗口共享词条、译文和错误操作，自动适应所在容器的阅读宽度。
struct LookupResponseView: View {
    let model: LookupModel
    let content: LookupModel.Content
    var isReadingWindow: Bool
    var onHighlight: (NSRange?) -> Void

    init(model: LookupModel, isReadingWindow: Bool = false, onHighlight: @escaping (NSRange?) -> Void = { _ in }) {
        self.model = model
        self.content = model.content
        self.isReadingWindow = isReadingWindow
        self.onHighlight = onHighlight
    }

    var body: some View {
        switch content {
        case .result(.definition(let definition)):
            DefinitionView(definition: definition, isReadingWindow: isReadingWindow)
                .id(definition.word)
        case .result(.translation(let translation)):
            TextTranslationView(result: translation, isReadingWindow: isReadingWindow, onHighlight: onHighlight, translate: model.sentenceTranslation)
                .id(translation.source)
        case .empty(let message):
            Text(message)
                .font(isReadingWindow ? .callout : .system(size: 14))
                .foregroundStyle(.secondary)
                .padding(8)
        case .failed(_, let message):
            HStack {
                Text(message)
                Button("重试", action: model.retry)
                    .controlSize(.small)
            }
            .font(isReadingWindow ? .callout : .system(size: 14))
            .padding(8)
        case .menu, .idle, .suggestions:
            EmptyView()
        }
    }
}
