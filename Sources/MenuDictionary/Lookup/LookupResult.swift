import Foundation

struct Suggestion: Decodable, Sendable {
    let entry: String
    let explain: String

    /// 联想过长时按完整义项取舍，省略词形说明和义项末尾的长注释。
    var briefMeanings: [String] {
        let clean = explain.replacingOccurrences(
            of: #"（[^（）]*(过去式|分词|第三人称|复数|比较级|最高级)[^（）]*）"#,
            with: "", options: .regularExpression
        ).replacingOccurrences(
            of: #"(?<=\p{Han})（[^（）]{10,}）(?=\s*(?:[；;：]|$))"#,
            with: "", options: .regularExpression
        )
        return clean.prefix { $0 != "：" }
            .split(maxSplits: 2) { "；;".contains($0) }
            .prefix(2).map { String($0).trimmed }.filter { !$0.isEmpty }
    }
}

enum LookupResult: Sendable {
    case definition(Definition)
    case translation(TextTranslation)
}

struct Definition: Sendable {
    struct Sense: Sendable {
        let partOfSpeech: String?
        let translation: String
        let audioURL: URL?
        let gloss: String?

        /// 按完整义项收起过长的词典条目，尽量带上例句中使用的词义。
        func summary(matching term: String?) -> String {
            guard partOfSpeech != nil, translation.count > 13 else { return translation }
            let groups = translation.components(separatedBy: "；")
            guard let first = groups.first, groups.count > 1 else { return translation }
            if let term, !first.contains(term), let hit = groups.first(where: { $0.contains(term) }) {
                let terms = [first, hit].map { $0.components(separatedBy: "，").first ?? $0 }
                return terms.joined(separator: "；")
            }
            return first
        }

        init(partOfSpeech: String?, translation: String, audioURL: URL?, gloss: String? = nil) {
            self.partOfSpeech = partOfSpeech
            self.translation = translation
            self.audioURL = audioURL
            let trimmed = gloss?.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ";；")))
            self.gloss = trimmed?.isEmpty == false ? trimmed : nil
        }
    }

    struct Example: Sendable {
        let sentence: String
        let translation: String?
        var senseIndex: Int? = nil
        var sourceTerm: String? = nil
        var translatedTerm: String? = nil
    }

    struct Pronunciation: Identifiable, Sendable {
        enum Accent: Int, Sendable {
            case british = 1
            case american = 2

            var title: String {
                switch self {
                case .british: "英"
                case .american: "美"
                }
            }
        }

        let accent: Accent
        let phonetic: String?
        let audioURL: URL?

        var id: Accent { accent }
    }

    let word: String
    let pronunciations: [Pronunciation]
    let pinyin: String?
    let senses: [Sense]
    let examples: [Example]
    let webTranslations: [String]
    var phrases: [String] = []
    var foreignLanguage: PassageLanguage? = nil

    var sharedPhonetic: String? {
        guard pronunciations.count == 2, let first = pronunciations.first?.phonetic?.trimmed,
              !first.isEmpty, pronunciations.allSatisfy({ $0.phonetic?.trimmed == first && $0.audioURL != nil })
        else { return nil }
        return first
    }

    /// 汉英词条优先使用词典读音，未标注时用系统中文分词器按词注音。
    static func chinese(word: String, pinyin: String?, senses: [Sense], examples: [Example], webTranslations: [String] = []) -> Self {
        let reading = pinyin?.trimmingCharacters(in: .whitespacesAndNewlines)
        return Self(word: word, pronunciations: [], pinyin: reading?.isEmpty == false ? reading : systemPinyin(word),
                    senses: senses, examples: examples, webTranslations: webTranslations)
    }

    private static func systemPinyin(_ word: String) -> String? {
        guard word.range(of: #"^\p{Han}+$"#, options: .regularExpression) != nil else { return nil }
        let text = word as CFString
        let tokenizer = CFStringTokenizerCreate(nil, text, CFRangeMake(0, CFStringGetLength(text)),
                                                kCFStringTokenizerUnitWord, Locale(identifier: "zh-Hans") as CFLocale)
        var readings: [String] = []
        while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
            guard let reading = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String else { return nil }
            readings.append(reading)
        }
        guard !readings.isEmpty else { return nil }
        let joined = readings.joined(separator: " ")
        // 系统分词有时会连写多个音节。逐字转写的读音一致时，采用带空格的写法。
        if let spaced = word.applyingTransform(.mandarinToLatin, reverse: false),
           spaced.filter({ !$0.isWhitespace }) == joined.filter({ !$0.isWhitespace }) {
            return spaced
        }
        return joined
    }
}

struct TextTranslation: Sendable {
    let source: String
    let translation: String
    let alignment: SentenceAlignment
    var sentencePairs: [NSRange: NSRange]

    /// 保留原文范围作为锁定依据，不假设两个引擎会用相同的句数或译文长度。
    func targetRange(forSource range: NSRange, additional: [NSRange: NSRange]) -> NSRange? {
        if let explicit = sentencePairs.first(where: { $0.value == range }) { return explicit.key }
        if let verified = additional.first(where: { $0.value == range }) { return verified.key }
        if alignment.source.first?.range == range, case .inPassage(let full) = alignment.singleSentenceMatch { return full }
        return nil
    }

    func targetRange(at offset: Int) -> NSRange? {
        sentencePairs.keys.first { NSLocationInRange(offset, $0) }
            ?? alignment.target.first { NSLocationInRange(offset, $0.range) }?.range
    }

    init(source: String, translation: String) {
        self.source = source
        self.translation = translation
        alignment = SentenceAlignment(source: source, translation: translation)
        sentencePairs = [:]
    }

    /// 合并时直接记录每句的范围，重复句或一句译成多句也能准确对照。
    init(source: String, sentences: [(PassageSentence, String)]) {
        let original = source as NSString
        var output = ""
        var pairs: [NSRange: NSRange] = [:]
        var end = 0
        for (sentence, text) in sentences {
            if !output.isEmpty {
                let gap = original.substring(with: NSRange(location: end, length: sentence.range.location - end))
                let breaks = gap.filter(\.isNewline)
                output += breaks.isEmpty ? " " : breaks
            }
            pairs[NSRange(location: output.utf16.count, length: text.utf16.count)] = sentence.range
            output += text
            end = NSMaxRange(sentence.range)
        }
        self.source = source
        translation = output
        alignment = SentenceAlignment(source: source, translation: output)
        sentencePairs = pairs
    }
}
