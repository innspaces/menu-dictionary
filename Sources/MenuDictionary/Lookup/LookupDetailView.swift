import SwiftUI

/// 编辑区与阅读区共享左右边距，调整窗口高度时两块内容仍可分别滚动。
struct LookupDetailView: View {
    let model: LookupModel
    @State private var draft: String
    @FocusState private var editorFocused: Bool
    @Environment(\.displayScale) private var scale

    init(model: LookupModel) {
        self.model = model
        _draft = State(initialValue: model.query)
    }

    private var trimmedDraft: String {
        draft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        GeometryReader { area in
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 12) {
                    TranslationHeading(title: "原文", icon: .alignLeft)
                        .font(.headline)

                    SourceTextEditor(
                        text: $draft,
                        focus: $editorFocused,
                        maximumHeight: min(172, area.size.height * 0.34)
                    )
                    .padding(.horizontal, -5)

                    HStack(spacing: 8) {
                        Spacer()
                        Button("清空") {
                            draft = ""
                            model.cancel()
                            editorFocused = true
                        }
                        .buttonStyle(.bordered)
                        .disabled(draft.isEmpty)

                        Button("查询") { model.lookUp(trimmedDraft) }
                            .buttonStyle(.borderedProminent)
                            .keyboardShortcut(.return, modifiers: .command)
                            .help("查询（⌘↩）")
                            .disabled(trimmedDraft.isEmpty)
                    }
                    .controlSize(.large)
                    .buttonBorderShape(.roundedRectangle(radius: 8))
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .background(.quaternary.opacity(0.38), in: .rect(cornerRadius: 16))
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 1 / scale)
                        .allowsHitTesting(false)
                }

                ZStack(alignment: .topLeading) {
                    Color.clear
                    if !trimmedDraft.isEmpty, model.query == trimmedDraft, model.hasDisplayContent {
                        LookupResponseView(model: model, isReadingWindow: true)
                    } else {
                        TranslationHeading(title: "译文", icon: .language)
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .padding(.horizontal, 22)
            .padding(.top, 4)
            .padding(.bottom, 22)
        }
        .tint(AppTheme.accent)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { if draft.isEmpty { editorFocused = true } }
        .onChange(of: trimmedDraft) { _, text in
            model.editMainWindowQuery(text) {
                (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() == true
            }
        }
    }
}
