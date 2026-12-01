import SwiftUI

/// 在同一滚动区域显示词头、英美发音、释义和双语例句。
struct DefinitionView: View {
    let definition: Definition
    let showsHeadword: Bool
    @State private var hoveredAccent: Definition.Pronunciation.Accent?
    @State private var playback = PronunciationPlayer()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if showsHeadword {
                    Text(definition.word)
                        .font(.system(size: 24, weight: .semibold))
                        .textSelection(.enabled)
                }

                if !definition.pronunciations.isEmpty {
                    HStack(spacing: 14) {
                        ForEach(definition.pronunciations) { pronunciation in
                            pronunciationView(pronunciation)
                        }
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                }
                if let pinyin = definition.pinyin, !pinyin.isEmpty {
                    Text(pinyin)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                if let errorMessage = playback.errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                MenuSeparator()

                ForEach(Array(definition.senses.enumerated()), id: \.offset) { _, sense in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if let partOfSpeech = sense.partOfSpeech, !partOfSpeech.isEmpty {
                            Text(partOfSpeech)
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(minWidth: 31, alignment: .leading)
                        }
                        Text(sense.translation)
                            .font(.system(size: 13))
                            .lineSpacing(3)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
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

    /// 音标旁的按钮播放有道提供的对应口音。
    private func pronunciationView(_ pronunciation: Definition.Pronunciation) -> some View {
        HStack(spacing: 4) {
            if let phonetic = pronunciation.phonetic, !phonetic.isEmpty {
                Text("\(pronunciation.accent.title) /\(phonetic)/")
            } else {
                Text(pronunciation.accent.title)
            }
            if let url = pronunciation.audioURL {
                let label = "播放\(pronunciation.accent.title)式发音"
                Button {
                    playback.play(url)
                } label: {
                    let hovered = hoveredAccent == pronunciation.accent
                    TablerIcon.volume.sized(15)
                        .foregroundStyle(hovered ? AppTheme.accent : .secondary)
                        .frame(width: 26, height: 24)
                        .background(AppTheme.accent.opacity(hovered ? 0.14 : 0), in: .rect(cornerRadius: 6))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .onHover { inside in hoveredAccent = inside ? pronunciation.accent : nil }
                .help(label)
                .accessibilityLabel(label)
            }
        }
    }

    /// 将例句原文和译文按组显示，保留文本选择能力。
    private var examples: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("例句")
                .font(.system(size: 13, weight: .semibold))
            ForEach(Array(definition.examples.enumerated()), id: \.offset) { _, example in
                VStack(alignment: .leading, spacing: 4) {
                    Text(example.sentence)
                        .font(.system(size: 13, weight: .medium))
                    if let translation = example.translation, !translation.isEmpty {
                        Text(translation)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
                .lineSpacing(3)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
