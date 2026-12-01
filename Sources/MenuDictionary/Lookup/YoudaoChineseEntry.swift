import Foundation

/// 有道完整汉英词条。译词可能由链接、空格和标点共同组成，需要按原顺序拼回短语。
struct YoudaoChineseEntry: Decodable {
    private struct Dictionary<Word: Decodable>: Decodable {
        let word: [Word]?
    }

    private struct Phonetics: Decodable {
        let phone: String?
    }

    private struct Word: Decodable {
        let phone: String?
        let trs: [Group]?
    }

    private struct Group: Decodable { let tr: [Translation]? }
    private struct Translation: Decodable { let l: Line? }

    private struct Line: Decodable {
        let fragments: [Fragment]?
        let gloss: String?

        enum CodingKeys: String, CodingKey {
            case fragments = "i"
            case gloss = "#tran"
        }
    }

    private struct Fragment: Decodable {
        let text: String
        private enum CodingKeys: String, CodingKey { case text = "#text" }

        init(from decoder: Decoder) throws {
            if let literal = try? decoder.singleValueContainer().decode(String.self) {
                text = literal
            } else {
                let fields = try decoder.container(keyedBy: CodingKeys.self)
                text = try fields.decodeIfPresent(String.self, forKey: .text) ?? ""
            }
        }
    }

    private struct Web: Decodable {
        struct Entry: Decodable {
            struct Translation: Decodable { let value: String? }
            let key: String?
            let trans: [Translation]?
        }
        let entries: [Entry]?
        enum CodingKeys: String, CodingKey { case entries = "web-translation" }
    }

    private let input: String?
    private let ce: Dictionary<Word>?
    private let additional: Dictionary<Phonetics>?
    private let web: Web?
    private let examples: YoudaoExamples?

    enum CodingKeys: String, CodingKey {
        case input, ce
        case additional = "ce_new"
        case web = "web_trans"
        case examples = "blng_sents_part"
    }

    func definition(for query: String, audioURL: (String) -> URL?) -> Definition? {
        guard input == query, let word = ce?.word?.first else { return nil }
        let lines = (word.trs ?? []).flatMap { $0.tr ?? [] }.compactMap(\.l)
        let senses = lines.compactMap { line -> Definition.Sense? in
            let term = (line.fragments ?? []).map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty else { return nil }
            // 金融等领域标签属于释义，播放时只保留英文译词。
            let spoken = term.replacingOccurrences(of: #"^\s*\[[^\]]+\]\s*"#, with: "", options: .regularExpression)
            return .init(partOfSpeech: nil, translation: term, audioURL: audioURL(spoken), gloss: line.gloss)
        }
        guard !senses.isEmpty else { return nil }
        let pinyin = [word.phone, additional?.word?.first?.phone].compactMap { $0 }.first { !$0.isEmpty }
        var seen: Set<String> = []
        let translations = (web?.entries?.first { $0.key == query }?.trans ?? [])
            .compactMap { $0.value?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        return .chinese(word: query, pinyin: pinyin, senses: senses, examples: examples?.examples ?? [],
                        webTranslations: Array(translations.prefix(3)))
    }
}
