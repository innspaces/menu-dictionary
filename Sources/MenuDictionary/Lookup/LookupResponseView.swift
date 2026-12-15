import SwiftUI

/// 两个窗口共享词条、译文和错误操作，自动适应所在容器的阅读宽度。
struct LookupResponseView: View {
    let model: LookupModel
    let content: LookupModel.Content
    var isReadingWindow: Bool
    @Binding var pinnedSource: NSRange?
    var onHighlight: (NSRange?) -> Void

    init(model: LookupModel, isReadingWindow: Bool = false, pinnedSource: Binding<NSRange?> = .constant(nil),
         onHighlight: @escaping (NSRange?) -> Void = { _ in }) {
        self.model = model
        self.content = model.content
        self.isReadingWindow = isReadingWindow
        _pinnedSource = pinnedSource
        self.onHighlight = onHighlight
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.usedYoudaoFallback {
                Text("本次使用有道").font(.caption).foregroundStyle(.secondary)
            }
            response
        }
    }

    @ViewBuilder private var response: some View {
        switch content {
        case .translating(let preview):
            TranslationProgress(preview: preview)
        case .result(.definition(let definition)):
            DefinitionView(definition: definition, isReadingWindow: isReadingWindow)
                .id(definition.word)
        case .result(.translation(let translation)):
            TextTranslationView(result: translation, isReadingWindow: isReadingWindow, onHighlight: onHighlight,
                                translate: model.sentenceTranslation, model: isReadingWindow ? model : nil,
                                pinnedSource: $pinnedSource, revision: model.resultRevision)
                .id(translation.source)
        case .empty(let message):
            Text(message)
                .font(isReadingWindow ? .callout : .system(size: 14))
                .foregroundStyle(.secondary)
                .padding(8)
        case .failed(_, let message):
            VStack(alignment: .leading, spacing: 10) {
                Text(message).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("重试", action: model.retry)
                    if model.failedAI {
                        Button("使用有道重试", action: model.retryWithYoudao)
                            .help("仅本次将原文发送到有道，不改变默认引擎")
                    }
                }.controlSize(.small)
            }
            .font(isReadingWindow ? .callout : .system(size: 14))
            .padding(8)
        case .menu, .idle, .suggestions:
            EmptyView()
        }
    }
}

private struct TranslationProgress: View {
    let preview: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var moving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Capsule().fill(AppTheme.accent.opacity(0.12))
                .overlay {
                    GeometryReader { area in
                        Capsule().fill(AppTheme.accent)
                            .frame(width: area.size.width * 0.34)
                            .offset(x: moving ? area.size.width * 0.66 : 0)
                    }
                }
                .frame(height: 2)
                .accessibilityLabel("正在查询")
                .onAppear {
                    if !reduceMotion {
                        withAnimation(.easeInOut(duration: 0.85).repeatForever(autoreverses: true)) { moving = true }
                    }
                }
            if !preview.isEmpty {
                ScrollView {
                    Text(verbatim: preview).font(.system(size: 19)).lineSpacing(5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }.padding(.vertical, 6)
    }
}
