import Foundation

struct Suggestion: Decodable, Sendable {
    let entry: String
    let explain: String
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
    let sentencePairs: [NSRange: NSRange]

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
