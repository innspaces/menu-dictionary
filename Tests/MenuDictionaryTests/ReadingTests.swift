import Foundation
import Testing
@testable import MenuDictionary

private func makeWord(senses: [Definition.Sense], examples: [Definition.Example]) -> Definition {
    Definition(word: "light", pronunciations: [], pinyin: nil, senses: senses, examples: examples, webTranslations: [])
}

@Test func onlyIdenticalPlayableAccentsShareTheirLabel() {
    let uk = Definition.Pronunciation(accent: .british, phonetic: "laɪt", audioURL: YoudaoClient.voice("light", type: 1))
    func phonetic(_ ipa: String?, playable: Bool = true) -> String? {
        let us = Definition.Pronunciation(accent: .american, phonetic: ipa, audioURL: playable ? YoudaoClient.voice("light", type: 2) : nil)
        return Definition(word: "light", pronunciations: [uk, us], pinyin: nil, senses: [], examples: [], webTranslations: []).sharedPhonetic
    }
    #expect(phonetic(" laɪt ") == "laɪt")
    #expect(phonetic(nil) == nil)
    #expect(phonetic("other") == nil)
    #expect(phonetic("laɪt", playable: false) == nil)
}

@Test func examplesLinkByMeaningNotByPosition() throws {
    let word = makeWord(senses: [
        .init(partOfSpeech: "n.", translation: "光，光线", audioURL: nil),
        .init(partOfSpeech: "adj.", translation: "轻的，轻便的", audioURL: nil),
        .init(partOfSpeech: "v.", translation: "点燃，照亮", audioURL: nil)
    ], examples: [
        .init(sentence: "A light breeze was blowing.", translation: "轻风习习。"),
        .init(sentence: "All plants need light and water.", translation: "一切植物都需要阳光和水。"),
        .init(sentence: "⚡ Light the lamp.", translation: "请点燃灯。"),
        .init(sentence: "Lightning lit the lake.", translation: "闪电照亮湖面。"),
        .init(sentence: "Light.", translation: "光线，照亮。"),
        .init(sentence: "No match.", translation: nil)
    ])
    let rows = ExampleReading.readings(for: word)
    #expect(rows.map(\.senseIndex) == [1, 0, 2, nil, nil, nil])
    let source = try #require(rows[2].sourceMatch)
    let target = try #require(rows[2].targetMatch)
    #expect(rows[2].example.sentence[source] == "Light")
    #expect(rows[2].example.translation?[target] == "点燃")
    #expect(rows[3].sourceMatch == nil)
}

@Test func examplesHandleChineseAndExplicitLabels() {
    let chinese = Definition.chinese(word: "轻便", pinyin: "qīng biàn", senses: [
        .init(partOfSpeech: nil, translation: "lightweight", audioURL: nil),
        .init(partOfSpeech: nil, translation: "light", audioURL: nil)
    ], examples: [.init(sentence: "Lightweight luggage.", translation: "轻便的行李。")])
    let rows = ExampleReading.readings(for: chinese)
    #expect(rows[0].senseIndex == 0)
    #expect(rows[0].targetMatch != nil)
    let other = makeWord(senses: [.init(partOfSpeech: "v.", translation: "点燃", audioURL: nil)], examples: [
        .init(sentence: "We lit a candle.", translation: "我们点了蜡烛。", senseIndex: 0, sourceTerm: "lit", translatedTerm: "点"),
        .init(sentence: "Nothing.", translation: nil, senseIndex: 8, sourceTerm: "absent", translatedTerm: "无")
    ])
    let explicit = ExampleReading.readings(for: other)
    #expect(explicit[0].senseIndex == 0 && explicit[0].sourceMatch != nil && explicit[0].targetMatch != nil)
    #expect(explicit[1].senseIndex == nil && explicit[1].sourceMatch == nil && explicit[1].targetMatch == nil)
}

@Test func pinnedSentenceUsesTheSourceRangeAcrossDifferentTranslations() throws {
    let source = "We packed light. The sun rose."
    let sentences = PassageSentence.split(source)
    let first = TextTranslation(source: source, sentences: Array(zip(sentences, ["我们轻装出发。", "太阳升起。"])))
    let second = TextTranslation(source: source, sentences: Array(zip(sentences, ["我们只带了些随身物品。", "天亮了。太阳出来了。"])))
    let pinned = sentences[1].range
    let a = try #require(first.targetRange(forSource: pinned, additional: [:]))
    let b = try #require(second.targetRange(forSource: pinned, additional: [:]))
    #expect(a != b)
    #expect((second.translation as NSString).substring(with: b) == "天亮了。太阳出来了。")
    #expect(second.targetRange(at: NSMaxRange(b) - 1) == b)
    let raw = TextTranslation(source: source, translation: first.translation)
    #expect(raw.targetRange(forSource: pinned, additional: [:]) == nil)
    #expect(raw.targetRange(forSource: pinned, additional: [a: pinned]) == a)
}

@Test func suggestionSummariesKeepIntactMeanings() {
    let candidate = Suggestion(entry: "evaluates", explain: "v. （动词 evaluate 的第三人称单数现在时形式）评估，评价：对质量作判断")
    #expect(candidate.briefMeanings == ["v. 评估，评价"])
    #expect(Suggestion(entry: "light", explain: "n. 光，光线；光源").briefMeanings == ["n. 光，光线", "光源"])
    let long = Suggestion(entry: "lightweight", explain: "n. 轻量级（拳击、柔道、赛艇等按体重分级的比赛级别或运动员）；比通常重量轻的人或东西；无足轻重的人")
    #expect(long.briefMeanings == ["n. 轻量级", "比通常重量轻的人或东西"])
    #expect(long.explain.contains("拳击"))
    let sense = Definition.Sense(partOfSpeech: "adj.", translation: "浅色的，淡色的；采光好的，光线足的；轻的，不重的", audioURL: nil)
    #expect(sense.summary(matching: "轻") == "浅色的；轻的")
    #expect(sense.translation.contains("采光好的"))
}
