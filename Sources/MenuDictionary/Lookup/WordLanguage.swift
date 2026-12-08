import NaturalLanguage

extension PassageLanguage {
    var isForeignDictionary: Bool { supportsYoudao && self != .english && self != .chinese }

    /// 英汉词典也收录带明确语种标记的外语词，保留原释义和例句，避免显示英美口音。
    static func markedLanguage(in gloss: String) -> Self? {
        let labels: [(Self, [String])] = [
            (.spanish, ["西班牙语", "西语"]), (.portuguese, ["葡萄牙语", "葡语"]),
            (.french, ["法语", "法"]), (.german, ["德语", "德"]),
            (.japanese, ["日语"]), (.korean, ["韩语"]), (.russian, ["俄语", "俄"]),
            (.italian, ["意大利语"])
        ]
        let prefix = gloss.prefix(32)
        return labels.first { _, names in
            names.contains { prefix.contains("（" + $0 + "）") || prefix.contains("(" + $0 + ")") }
        }?.0
    }

    /// 单词缺少上下文。文字体系明确时优先使用，否则让有道校正本地猜测。
    static func wordLanguage(_ word: String, hint: String? = nil) -> Self? {
        guard !word.isEmpty else { return nil }
        if word.range(of: #"[\p{Hiragana}\p{Katakana}]"#, options: .regularExpression) != nil { return .japanese }
        if word.range(of: #"\p{Hangul}"#, options: .regularExpression) != nil { return .korean }
        if word.range(of: #"\p{Han}"#, options: .regularExpression) != nil { return nil }
        if let hint, let code = youdaoCode(hint), let language = Self(rawValue: code), language.isForeignDictionary {
            return language
        }
        if word.range(of: #"\p{Cyrillic}"#, options: .regularExpression) != nil { return .russian }
        guard word.count >= 3 else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(word)
        let candidates = recognizer.languageHypotheses(withMaximum: 4).compactMap { language, score -> (Self, Double)? in
            guard let value = Self(rawValue: language.rawValue), value.supportsYoudao else { return nil }
            return (value, score)
        }
        guard let best = candidates.max(by: { $0.1 < $1.1 }), best.1 >= 0.2, best.0.isForeignDictionary else { return nil }
        return best.0
    }
}
