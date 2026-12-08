import SwiftUI

/// 编辑区与阅读区共享左右边距，调整窗口高度时两块内容仍可分别滚动。
struct LookupDetailView: View {
    let model: LookupModel
    @State private var draft: String
    @State private var sourceHighlight: NSRange?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var editorFocused: Bool
    @Environment(\.displayScale) private var scale

    init(model: LookupModel) {
        self.model = model
        _draft = State(initialValue: model.query)
    }

    private var trimmedDraft: String {
        draft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var visibleResultKey: String? {
        guard !trimmedDraft.isEmpty, case .result = model.content else { return nil }
        return model.resultQuery
    }

    private var editorHighlight: NSRange? {
        guard visibleResultKey == trimmedDraft, let sourceHighlight,
              let start = draft.firstIndex(where: { !$0.isWhitespace }) else { return nil }
        return NSRange(location: start.utf16Offset(in: draft) + sourceHighlight.location, length: sourceHighlight.length)
    }

    var body: some View {
        GeometryReader { area in
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        TranslationHeading(title: "原文", icon: .alignLeft).font(.headline)
                        LanguageMenu(model: model, side: .source)
                        Spacer()
                        EngineMenu().frame(maxWidth: 280, alignment: .trailing)
                    }

                    SourceTextEditor(
                        text: $draft,
                        focus: $editorFocused,
                        maximumHeight: min(172, area.size.height * 0.34),
                        highlight: editorHighlight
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

                        Button("查询") { model.refresh(trimmedDraft) }
                            .buttonStyle(.borderedProminent)
                            .keyboardShortcut(.return, modifiers: .command)
                            .help("重新请求并更新缓存（⌘↩）")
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
                    if let key = visibleResultKey {
                        let current = key == trimmedDraft
                        LookupResponseView(model: model, isReadingWindow: true) { range in
                            if key == visibleResultKey { sourceHighlight = range }
                        }
                            .id(model.resultRevision)
                            .disabled(!current)
                            .allowsHitTesting(current)
                            .accessibilityHidden(!current)
                            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 4)), removal: .opacity))
                    } else if !trimmedDraft.isEmpty, model.query == trimmedDraft, model.hasDisplayContent {
                        LookupResponseView(model: model, isReadingWindow: true)
                    } else {
                        TargetHeading(model: model)
                    }
                }
                .animation(reduceMotion || trimmedDraft.isEmpty ? nil : .easeOut(duration: 0.17), value: visibleResultKey)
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
        .onChange(of: model.resultRevision) { sourceHighlight = nil }
        .onChange(of: model.sourceOverride) { sourceHighlight = nil }
        .onChange(of: model.target) { sourceHighlight = nil }
        .onChange(of: model.engines.revision) { _, _ in
            sourceHighlight = nil
            model.engineChanged(model.engines.refreshDraft ? trimmedDraft : "")
        }
        .onChange(of: trimmedDraft) { _, text in
            sourceHighlight = nil
            model.editMainWindowQuery(text) {
                (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() == true
            }
        }
    }
}
