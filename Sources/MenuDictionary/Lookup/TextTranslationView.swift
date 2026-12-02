import SwiftUI

struct TextTranslationView: View {
    let result: TextTranslation
    let isReadingWindow: Bool
    let sourceOffset: Int?
    let translate: (String) async throws -> String?
    @State private var matches: [String: SentenceAlignment.Match] = [:]
    @State private var checkedLines = false
    @State private var unavailable: Int?

    private var sentence: PassageSentence? {
        isReadingWindow ? result.alignment.sentence(at: sourceOffset) : nil
    }

    private var match: SentenceAlignment.Match? {
        guard let sentence else { return nil }
        return result.alignment.singleSentenceMatch ?? matches[sentence.text]
    }

    private var highlight: NSRange? {
        if case let .inPassage(range) = match { return range }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isReadingWindow ? 14 : 8) {
            HStack {
                TranslationHeading(title: "译文", icon: .language)
                    .font(isReadingWindow ? .headline : .system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
                if let sentence, result.alignment.source.count > 1,
                   let index = result.alignment.source.firstIndex(where: { $0.range == sentence.range }) {
                    Text("原文第 \(index + 1) 句")
                        .font(.caption).foregroundStyle(.secondary)
                } else if isReadingWindow, result.alignment.source.count > 1 {
                    Text("指向原文中的句子查看对照").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                CopyTranslationButton(text: result.translation, showsLabel: isReadingWindow)
            }
            if isReadingWindow {
                if case let .separate(text) = match {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("单句译文").font(.caption.weight(.semibold)).foregroundStyle(AppTheme.accent)
                        ScrollView { Text(verbatim: text).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }
                            .scrollBounceBehavior(.basedOnSize)
                            .frame(maxHeight: 78)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(8)
                    .background(AppTheme.accent.opacity(0.08), in: .rect(cornerRadius: 8))
                } else if let sentence, unavailable == sentence.range.location {
                    Text("暂时无法获取这句的单句译文").font(.callout).foregroundStyle(.secondary)
                }
                PassageTranslationView(text: result.translation, highlight: highlight)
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
        .task(id: sentence?.range.location) {
            unavailable = nil
            guard let sentence, match == nil else { return }
            do {
                // 短暂停留后才查询；掠过多句或换了原文会取消旧任务。
                try await Task.sleep(for: .milliseconds(240))
                if !checkedLines {
                    let lines = try? await translate(result.alignment.lineSeparatedSource)
                    try Task.checkCancellation()
                    checkedLines = true
                    if let lines, let pairs = result.alignment.contextualMatches(lines: lines) {
                        matches = pairs
                        return
                    }
                }
                let translation = try await translate(sentence.text)
                try Task.checkCancellation()
                if let translation {
                    matches[sentence.text] = result.alignment.match(translation, for: sentence)
                } else {
                    unavailable = sentence.range.location
                }
            } catch {
                if !Task.isCancelled { unavailable = sentence.range.location }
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
