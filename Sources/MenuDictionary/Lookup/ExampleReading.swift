import Foundation
import NaturalLanguage

/// 例句顺序不代表释义顺序。有明确编号时使用编号，否则仅在双语文字能唯一匹配时关联。
struct ExampleReading: Identifiable {
    let id: Int
    let example: Definition.Example
    let senseIndex: Int?
    let sourceMatch: Range<String.Index>?
    let targetMatch: Range<String.Index>?

    static func readings(for entry: Definition) -> [Self] {
        let chinese = entry.pinyin != nil || entry.word.range(of: #"^\p{Han}+$"#, options: .regularExpression) != nil
        let terms = entry.senses.map { sense in
            sense.translation.components(separatedBy: CharacterSet(charactersIn: "；;，,、"))
                .map(\.trimmed).filter { !$0.isEmpty }.sorted { $0.count > $1.count }
        }
        return entry.examples.enumerated().map { index, example in
            let original = example.sentence
            let translated = example.translation ?? ""
            let direct = example.senseIndex.flatMap { entry.senses.indices.contains($0) ? $0 : nil }
            let headword = match(entry.word, in: chinese ? translated : original)
            let opposite = chinese ? original : translated
            var matches: [Int: Range<String.Index>] = [:]
            if headword != nil || direct != nil {
                for i in terms.indices where direct == nil || direct == i {
                    for term in terms[i] where term.count >= 2 {
                        if let range = match(term, in: opposite) {
                            matches[i] = range
                            break
                        }
                    }
                }
            }
            // 「阳光」中的「光」等单字不能单独判义，需同时满足原句中该词的词性唯一。
            if matches.isEmpty, direct == nil, !chinese, entry.foreignLanguage == nil, let headword,
               let i = englishSense(in: original, range: headword, senses: entry.senses) {
                for term in terms[i] {
                    let stem = term.hasSuffix("的") ? String(term.dropLast()) : term
                    if stem.count == 1, stem.range(of: #"\p{Han}"#, options: .regularExpression) != nil,
                       let range = translated.range(of: stem) {
                        matches[i] = range
                        break
                    }
                }
            }
            let linked = direct ?? (matches.count == 1 ? matches.keys.first : nil)
            let meaning = linked.flatMap { matches[$0] }
            let source = match(example.sourceTerm, in: original) ?? (chinese ? meaning : headword)
            let target = match(example.translatedTerm, in: translated) ?? (chinese ? headword : meaning)
            return Self(id: index, example: example, senseIndex: linked, sourceMatch: source, targetMatch: target)
        }
    }

    private static func englishSense(in sentence: String, range: Range<String.Index>, senses: [Definition.Sense]) -> Int? {
        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        tagger.string = sentence
        tagger.setLanguage(.english, range: sentence.startIndex..<sentence.endIndex)
        let (tag, token) = tagger.tag(at: range.lowerBound, unit: .word, scheme: .lexicalClass)
        guard token == range else { return nil }
        let labels: [String]
        switch tag {
        case .noun: labels = ["n."]
        case .verb: labels = ["v.", "vi.", "vt."]
        case .adjective: labels = ["adj."]
        case .adverb: labels = ["adv."]
        default: return nil
        }
        let indices = senses.indices.filter { labels.contains(senses[$0].partOfSpeech ?? "") }
        return indices.count == 1 ? indices.first : nil
    }

    /// 西文词必须完整出现，避免 light 匹配到 lightning。范围始终来自实际显示的句子。
    private static func match(_ term: String?, in text: String) -> Range<String.Index>? {
        guard let term = term?.trimmed, !term.isEmpty, !text.isEmpty else { return nil }
        if term.range(of: #"\p{Han}|\p{Hiragana}|\p{Katakana}"#, options: .regularExpression) != nil {
            return text.range(of: term)
        }
        let escaped = NSRegularExpression.escapedPattern(for: term)
        let pattern = #"(?<![\p{L}\p{M}\p{N}])"# + escaped + #"(?![\p{L}\p{M}\p{N}])"#
        return text.range(of: pattern, options: [.regularExpression, .caseInsensitive])
    }
}
