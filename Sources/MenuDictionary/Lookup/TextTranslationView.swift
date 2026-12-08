import SwiftUI

struct TextTranslationView: View {
    let result: TextTranslation
    let isReadingWindow: Bool
    let onHighlight: (NSRange?) -> Void
    let translate: (String, Bool) async throws -> String?
    var model: LookupModel? = nil
    @State private var hovered: NSRange?
    @State private var pairs: [NSRange: NSRange] = [:]
    @State private var checkedLines = false
    @State private var unavailable: NSRange?

    private var pair: (source: NSRange, target: NSRange)? {
        guard let hovered else { return nil }
        if let source = result.sentencePairs[hovered] { return (source, hovered) }
        if let only = result.alignment.source.first, case .inPassage(let full) = result.alignment.singleSentenceMatch {
            return (only.range, full)
        }
        if let entry = pairs.first(where: { NSLocationInRange(hovered.location, $0.key) }) {
            return (entry.value, entry.key)
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isReadingWindow ? 14 : 8) {
            HStack {
                if let model {
                    TargetHeading(model: model)
                } else {
                    TranslationHeading(title: "译文", icon: .language)
                        .font(isReadingWindow ? .headline : .system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                if isReadingWindow, result.alignment.source.count > 1 {
                    Text(hovered != nil && unavailable == hovered ? "这句暂无可靠对照" : "指向译文查看原文")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                CopyTranslationButton(text: result.translation, showsLabel: isReadingWindow)
            }
            if isReadingWindow {
                PassageTranslationView(text: result.translation, highlight: pair?.target)
                    .overlay {
                        TranslationSentenceTracking { offset in
                            hovered = offset.flatMap { index in
                                if !result.sentencePairs.isEmpty {
                                    return result.sentencePairs.keys.first { NSLocationInRange(index, $0) }
                                }
                                return result.alignment.target.first { NSLocationInRange(index, $0.range) }?.range
                            }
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
        .onChange(of: pair?.source) { _, range in onHighlight(range) }
        .onDisappear { onHighlight(nil) }
        .task(id: hovered) {
            guard let hovered, pair == nil else { return }
            unavailable = nil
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

private struct CopyTranslationButton: View {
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
                if showsLabel { Text("复制") }
            }
        }
        .buttonStyle(.borderless)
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
