import SwiftUI

/// 在同一滚动区域显示词头、英美发音、释义和双语例句。
struct DefinitionView: View {
    let definition: Definition
    let isReadingWindow: Bool
    @State private var playback = PronunciationPlayer()
    private var bodySize: CGFloat { isReadingWindow ? 17 : 16 }
    private let secondarySize: CGFloat = 15

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if isReadingWindow {
                    Text(definition.word)
                        .font(.system(size: 24, weight: .semibold))
                        .textSelection(.enabled)
                }

                if let language = definition.foreignLanguage {
                    HStack(spacing: 10) {
                        Text(language.sourceTitle)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(AppTheme.accent)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(AppTheme.accent.opacity(0.12), in: Capsule())
                        if let url = YoudaoClient.voice(definition.word, language: language) {
                            PronunciationButton(label: "播放" + language.sourceTitle + "发音", url: url, playback: playback)
                        }
                    }
                }
                if !definition.pronunciations.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { pronunciations }
                            .fixedSize(horizontal: true, vertical: false)
                        VStack(alignment: .leading, spacing: 2) { pronunciations }
                    }
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                }
                if let pinyin = definition.pinyin, !pinyin.isEmpty {
                    Text("/ \(pinyin) /")
                        .font(.system(size: secondarySize))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .accessibilityLabel("拼音 \(pinyin)")
                }
                if let errorMessage = playback.errorMessage {
                    Text(errorMessage)
                        .font(.system(size: secondarySize))
                        .foregroundStyle(.secondary)
                }

                if definition.pinyin == nil && !definition.pronunciations.isEmpty {
                    MenuSeparator()
                }

                ForEach(Array(definition.senses.enumerated()), id: \.offset) { _, sense in
                    senseRow(sense)
                }

                if !definition.webTranslations.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("网络").foregroundStyle(.secondary)
                            .fixedSize()
                        Text(definition.webTranslations.joined(separator: " · "))
                            .textSelection(.enabled)
                    }
                    .font(.system(size: secondarySize))
                }

                if !definition.phrases.isEmpty {
                    MenuSeparator()
                    Text("常用搭配").font(.system(size: bodySize, weight: .semibold))
                    Text(definition.phrases.joined(separator: "\n")).font(.system(size: secondarySize))
                        .lineSpacing(5).textSelection(.enabled)
                }
                if !definition.examples.isEmpty {
                    MenuSeparator().padding(.top, 3)
                    examples
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .defaultScrollAnchor(.top)
        .onDisappear { playback.stop() }
    }

    /// 汉英译词与播放按钮同排，中文补充释义另起一行。
    private func senseRow(_ sense: Definition.Sense) -> some View {
        let isTranslatedTerm = definition.pinyin != nil || sense.audioURL != nil || sense.gloss != nil
        return VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let partOfSpeech = sense.partOfSpeech, !partOfSpeech.isEmpty {
                    Text(partOfSpeech)
                        .font(.system(size: isReadingWindow ? 14 : 13, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 31, alignment: .leading)
                }
                HStack(spacing: PronunciationButton.textSpacing) {
                    Text(sense.translation)
                        .font(isTranslatedTerm ? .system(size: 19, weight: .semibold) : .system(size: bodySize))
                        .lineSpacing(3)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    if let url = sense.audioURL {
                        PronunciationButton(label: "播放 \(sense.translation) 的发音", url: url, playback: playback)
                    }
                }
            }
            if let gloss = sense.gloss {
                Text(gloss)
                    .font(.system(size: secondarySize))
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 音标旁的按钮播放有道提供的对应口音。
    private var pronunciations: some View {
        ForEach(definition.pronunciations) { pronunciation in
            HStack(spacing: PronunciationButton.textSpacing) {
                if let phonetic = pronunciation.phonetic, !phonetic.isEmpty {
                    Text("\(pronunciation.accent.title) /\(phonetic)/")
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(pronunciation.accent.title)
                }
                if let url = pronunciation.audioURL {
                    PronunciationButton(label: "播放\(pronunciation.accent.title)式发音", url: url, playback: playback)
                }
            }
        }
    }

    /// 将例句原文和译文按组显示，保留文本选择能力。
    private var examples: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Capsule()
                    .fill(AppTheme.accent)
                    .frame(width: 4, height: bodySize)
                    .accessibilityHidden(true)
                Text("例句")
                    .font(.system(size: bodySize, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
            }
            ForEach(Array(definition.examples.enumerated()), id: \.offset) { _, example in
                ExampleRow(example: example, bodySize: bodySize, secondarySize: secondarySize, isReadingWindow: isReadingWindow)
            }
        }
    }
}

private struct ExampleRow: View {
    let example: Definition.Example
    let bodySize: CGFloat
    let secondarySize: CGFloat
    let isReadingWindow: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Capsule()
                .fill(AppTheme.accent)
                .frame(width: hovered ? 3 : 5, height: hovered ? bodySize : 5)
                .frame(width: 5, height: bodySize * 1.2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(example.sentence).font(.system(size: bodySize, weight: .medium))
                if let translation = example.translation, !translation.isEmpty {
                    Text(translation).font(.system(size: secondarySize)).foregroundStyle(.secondary)
                }
            }
            .lineSpacing(3)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if hovered {
                RoundedRectangle(cornerRadius: 6).fill(AppTheme.accent.opacity(0.08)).padding(-4)
            }
        }
        .contentShape(Rectangle())
        .onHover { if isReadingWindow { hovered = $0 } }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hovered)
    }
}
