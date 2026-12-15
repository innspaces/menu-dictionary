import SwiftUI

struct TextTranslationView: View {
    let result: TextTranslation
    let isReadingWindow: Bool
    let onHighlight: (NSRange?) -> Void
    let translate: (String, Bool) async throws -> String?
    var model: LookupModel? = nil
    var pinnedSource: Binding<NSRange?> = .constant(nil)
    var revision = 0
    @State private var pendingClick: NSRange?
    @State private var hovered: NSRange?
    @State private var pairs: [NSRange: NSRange] = [:]
    @State private var checkedLines = false
    @State private var unavailable: NSRange?

    private var locked: NSRange? { pinnedSource.wrappedValue }

    private var requested: NSRange? { pendingClick ?? (locked == nil ? hovered : nil) }

    private var highlightedTarget: NSRange? {
        if let locked { return result.targetRange(forSource: locked, additional: pairs) }
        return hovered.flatMap { pair(for: $0)?.target }
    }

    private func pair(for hovered: NSRange) -> (source: NSRange, target: NSRange)? {
        if let source = result.sentencePairs[hovered] { return (source, hovered) }
        if let only = result.alignment.source.first, case .inPassage(let full) = result.alignment.singleSentenceMatch {
            return (only.range, full)
        }
        if let entry = pairs.first(where: { NSLocationInRange(hovered.location, $0.key) }) {
            return (entry.value, entry.key)
        }
        return nil
    }

    private func click(at offset: Int) {
        guard let range = result.targetRange(at: offset) else { return }
        if let source = pair(for: range)?.source {
            pinnedSource.wrappedValue = locked == source ? nil : source
            pendingClick = nil
        } else {
            // 点击可能早于有道的逐句核对完成，移开鼠标后仍应处理本次点击。
            unavailable = nil
            pendingClick = range
        }
    }

    private var alignmentHint: String? {
        if locked != nil { return highlightedTarget == nil ? "仅锁定原文" : "已锁定" }
        if hovered != nil && unavailable == hovered { return "这句暂无可靠对照" }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !isReadingWindow {
                HStack {
                    TranslationHeading(title: "译文", icon: .language)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    CopyTranslationButton(text: result.translation, showsLabel: false)
                }
            }
            if isReadingWindow {
                PassageTranslationView(text: result.translation, highlight: highlightedTarget, locked: locked != nil, onClick: click)
                    .overlay {
                        TranslationSentenceTracking { offset in
                            hovered = offset.flatMap(result.targetRange(at:))
                        }
                        .accessibilityHidden(true)
                    }
            } else {
                ScrollView {
                    Text(result.translation)
                        .font(.system(size: 18)).lineSpacing(4)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(isReadingWindow ? 0 : 8)
        .preference(key: AlignmentHintKey.self, value: alignmentHint)
        .onChange(of: hovered.flatMap { pair(for: $0)?.source }) { _, range in onHighlight(range) }
        .onChange(of: pairs) {
            model?.rememberPairs(pairs, revision: revision)
            if let pendingClick, let pair = pair(for: pendingClick) {
                pinnedSource.wrappedValue = pair.source
                self.pendingClick = nil
            }
        }
        .onDisappear { onHighlight(nil) }
        .task(id: requested) {
            guard let hovered = requested, pair(for: hovered) == nil else { return }
            unavailable = nil
            defer {
                if !Task.isCancelled, pendingClick == hovered, pair(for: hovered) == nil { pendingClick = nil }
            }
            do {
                try await Task.sleep(for: .milliseconds(100))
                if !checkedLines {
                    let lines = try? await translate(result.alignment.lineSeparatedSource, false)
                    try Task.checkCancellation()
                    if let lines {
                        checkedLines = true
                        if let matches = result.alignment.contextualMatches(lines: lines) {
                            for sentence in result.alignment.source {
                                if case .inPassage(let target) = matches[sentence.text] {
                                    pairs[target] = sentence.range
                                }
                            }
                            return
                        }
                    }
                }
                // 整段没有给出可靠对应时，只用能唯一回译到原文的句子。
                let reverse = SentenceAlignment(source: result.translation, translation: result.source)
                guard let sentence = reverse.sentence(at: hovered.location) else { return }
                let backTranslation = try await translate(sentence.text, true)
                try Task.checkCancellation()
                if let backTranslation, case .inPassage(let source) = reverse.match(backTranslation, for: sentence) {
                    pairs[hovered] = source
                } else {
                    unavailable = hovered
                }
            } catch {
                if !Task.isCancelled { unavailable = hovered }
            }
        }
    }
}

/// 逐句对照状态来自阅读区，标题栏不随每份译文重建。
struct AlignmentHintKey: PreferenceKey {
    static let defaultValue: String? = nil
    static func reduce(value: inout String?, nextValue: () -> String?) {
        value = nextValue() ?? value
    }
}

struct CopyTranslationButton: View {
    let text: String
    let showsLabel: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lastCopy: UUID?

    var body: some View {
        Button {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            if pasteboard.setString(text, forType: .string) { lastCopy = UUID() }
        } label: {
            HStack(spacing: 5) {
                ZStack {
                    if lastCopy != nil {
                        TablerIcon.checked.sized(15).foregroundStyle(AppTheme.accent)
                            .transition(.opacity.combined(with: .scale(scale: 0.85)))
                    } else {
                        TablerIcon.copy.sized(15).transition(.opacity)
                    }
                }
                if showsLabel {
                    Text(lastCopy == nil ? "复制" : "已复制")
                        .frame(minWidth: 40)
                        .contentTransition(.opacity)
                }
            }
        }
        .buttonStyle(.borderless)
        .foregroundStyle(showsLabel ? AppTheme.accentText : .secondary)
        .frame(minWidth: 26, minHeight: 26)
        .help(lastCopy == nil ? "复制译文" : "已复制译文")
        .accessibilityLabel(lastCopy == nil ? "复制译文" : "已复制译文")
        .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: lastCopy != nil)
        .task(id: lastCopy) {
            guard lastCopy != nil else { return }
            do {
                try await Task.sleep(for: .seconds(1))
                lastCopy = nil
            } catch {}
        }
    }
}
