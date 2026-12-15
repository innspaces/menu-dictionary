import SwiftUI

/// 在同一滚动区域显示词头、英美发音、释义和双语例句。
struct DefinitionView: View {
    let definition: Definition
    let isReadingWindow: Bool
    private let readings: [ExampleReading]
    private let summaries: [String]
    @State private var selectedSense: Int?
    @State private var expanded = false
    @State private var hoverSense: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var playback = PronunciationPlayer()
    private var bodySize: CGFloat { isReadingWindow ? 17 : 16 }
    private let secondarySize: CGFloat = 15

    init(definition: Definition, isReadingWindow: Bool) {
        self.definition = definition
        self.isReadingWindow = isReadingWindow
        let rows = ExampleReading.readings(for: definition)
        readings = rows
        summaries = definition.senses.enumerated().map { index, sense in
            guard !isReadingWindow, !rows.isEmpty, definition.senses.count > 1 else { return sense.translation }
            let row = rows.first { $0.senseIndex == index }
            let term = row?.targetMatch.flatMap { range in row?.example.translation.map { String($0[range]) } }
            return sense.summary(matching: term)
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView { article }
                .defaultScrollAnchor(.top)
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: selectedSense) {
                    if selectedSense != nil {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                            proxy.scrollTo("examples")
                        }
                    }
                }
        }
        .onDisappear { playback.stop() }
    }

    private var article: some View {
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
                        .foregroundStyle(AppTheme.accentText)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(AppTheme.accent.opacity(0.12), in: Capsule())
                    if let url = YoudaoClient.voice(definition.word, language: language) {
                        PronunciationButton(label: "播放" + language.sourceTitle + "发音", url: url, playback: playback)
                    }
                }
            }
            if let phonetic = definition.sharedPhonetic {
                HStack(spacing: 4) {
                    Text("/\(phonetic)/")
                        .font(.system(size: 16)).foregroundStyle(.secondary)
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    ForEach(definition.pronunciations) { pronunciation in
                        if let url = pronunciation.audioURL {
                            PronunciationButton(label: "播放\(pronunciation.accent.title)式发音",
                                                url: url, playback: playback, accentTitle: pronunciation.accent.title)
                                .fixedSize()
                        }
                    }
                }
            } else if !definition.pronunciations.isEmpty {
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

            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(definition.senses.enumerated()), id: \.offset) { index, sense in
                    senseRow(sense, at: index)
                }
            }

            if summaries != definition.senses.map(\.translation) {
                Button {
                    expanded.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Text(expanded ? "收起释义" : "展开完整释义")
                        Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption2.bold())
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AppTheme.accentText)
                    .frame(maxWidth: .infinity, minHeight: 22)
                    .contentShape(.rect)
                }.buttonStyle(.plain)
            }
            if !readings.isEmpty {
                MenuSeparator()
                examples.id("examples")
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
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 保留独立的发音按钮和文本选区，整行的空白也可用于切换关联例句。
    private func senseRow(_ sense: Definition.Sense, at index: Int) -> some View {
        let isTranslatedTerm = definition.pinyin != nil || sense.audioURL != nil || sense.gloss != nil
        let selectable = definition.senses.count > 1 && readings.contains { $0.senseIndex == index }
        let selected = selectedSense == index
        let row = HStack(alignment: .firstTextBaseline, spacing: 7) {
            if let pos = sense.partOfSpeech, !pos.isEmpty {
                Text(pos)
                    .font(.system(size: isReadingWindow ? 14 : 13, weight: .medium, design: .monospaced))
                    .foregroundStyle(selected ? AppTheme.accentText : .secondary)
                    .frame(minWidth: 34, alignment: .leading)
                    .fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: PronunciationButton.textSpacing) {
                    Text(verbatim: expanded ? sense.translation : summaries[index])
                        .font(isTranslatedTerm ? .system(size: 19, weight: .semibold) : .system(size: bodySize))
                        .lineSpacing(4)
                        .textSelection(.enabled)
                        .allowsHitTesting(!selectable)
                        .fixedSize(horizontal: false, vertical: true)
                    if let url = sense.audioURL {
                        PronunciationButton(label: "播放 \(sense.translation) 的发音", url: url, playback: playback)
                    }
                }
                if let gloss = sense.gloss {
                    Text(verbatim: gloss)
                        .font(.system(size: secondarySize))
                        .foregroundStyle(.secondary)
                        .lineSpacing(3)
                        .textSelection(.enabled)
                        .allowsHitTesting(!selectable)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            if selectable {
                Image(systemName: selected ? "checkmark" : "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(selected ? AppTheme.accentText : .secondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 8)
        .frame(minHeight: selectable ? 40 : 34)
        .background(selected ? AppTheme.selection : .primary.opacity(hoverSense == index ? 0.055 : 0), in: .rect(cornerRadius: 10))
        .contentShape(.rect)
        .padding(.horizontal, -8)

        func toggle() { selectedSense = selected ? nil : index }
        return Group {
            if selectable {
                row.onTapGesture(perform: toggle)
                    .contextMenu {
                        Button("复制释义") {
                            let pasteboard = NSPasteboard.general
                            pasteboard.clearContents()
                            pasteboard.setString(sense.translation, forType: .string)
                        }
                    }
                    .onHover { inside in
                        if inside { hoverSense = index } else if hoverSense == index { hoverSense = nil }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityAction(named: selected ? "显示全部例句" : "只看相关例句", toggle)
                    .help(selected ? "显示全部例句" : "只看相关例句")
            } else {
                row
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
                if selectedSense != nil {
                    Spacer()
                    Button("显示全部") { selectedSense = nil }
                        .font(.system(size: 13)).buttonStyle(.plain).foregroundStyle(AppTheme.accentText)
                }
            }
            ForEach(readings.filter { selectedSense == nil || $0.senseIndex == selectedSense }) { reading in
                ExampleRow(reading: reading, bodySize: bodySize, secondarySize: secondarySize, isReadingWindow: isReadingWindow)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: selectedSense)
    }
}

private struct ExampleRow: View {
    let reading: ExampleReading
    let bodySize: CGFloat
    let secondarySize: CGFloat
    let isReadingWindow: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    private func highlighted(_ text: String, match: Range<String.Index>?) -> Text {
        guard let match else { return Text(verbatim: text) }
        var marked = AttributedString(text[match])
        marked.foregroundColor = AppTheme.accentText
        marked.inlinePresentationIntent = .stronglyEmphasized
        return Text(AttributedString(text[..<match.lowerBound]) + marked + AttributedString(text[match.upperBound...]))
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Capsule()
                .fill(AppTheme.accent)
                .frame(width: hovered ? 3 : 5, height: hovered ? bodySize : 5)
                .frame(width: 5, height: bodySize * 1.2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                highlighted(reading.example.sentence, match: reading.sourceMatch)
                    .font(.system(size: bodySize))
                if let translation = reading.example.translation, !translation.isEmpty {
                    highlighted(translation, match: reading.targetMatch).font(.system(size: secondarySize)).foregroundStyle(.secondary)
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
