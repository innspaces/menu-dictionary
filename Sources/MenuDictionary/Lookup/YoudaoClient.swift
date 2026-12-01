import Foundation

/// 调用有道网页接口，将联想、词条和文本翻译转换为查词模块使用的数据。
struct YoudaoClient: Sendable {
    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 12
        session = URLSession(configuration: configuration)
    }

    /// 返回最多五条候选及其简明释义。
    func suggestions(for query: String) async throws -> [Suggestion] {
        let response = try await request(
            "suggest",
            parameters: ["q": query, "num": "5", "doctype": "json"],
            as: SuggestionResponse.self
        )
        switch response.result.code {
        case 200: return response.data?.entries ?? []
        case 404: return []
        default: throw URLError(.badServerResponse)
        }
    }

    /// 在同一次查询里获取英汉或汉英词条、例句与整句翻译。
    func lookup(_ query: String) async throws -> LookupResult? {
        // 接口按单行处理查询，界面仍保留用户原文的段落。
        let requestText = query.split(whereSeparator: \.isNewline).joined(separator: " ")
        let response = try await request(
            "jsonapi_s",
            parameters: [
                "q": requestText,
                "doctype": "json",
                "jsonversion": "4",
                "dicts": #"{"count":4,"dicts":[["ec","ce","blng_sents_part","fanyi"]]}"#,
            ],
            as: LookupResponse.self
        )
        if response.code != nil { throw URLError(.badServerResponse) }

        let examples = response.examples?.pairs.prefix(3).compactMap { pair -> Definition.Example? in
            guard let sentence = pair.sentence, !sentence.isEmpty else { return nil }
            return Definition.Example(sentence: sentence, translation: pair.translation)
        } ?? []

        if let word = response.ec?.word, let senses = word.senses, !senses.isEmpty {
            let headword = word.headword ?? query
            return .definition(Definition(
                word: headword,
                pronunciations: [
                    pronunciation(.british, phonetic: word.ukPhonetic, speech: word.ukSpeech, word: headword),
                    pronunciation(.american, phonetic: word.usPhonetic, speech: word.usSpeech, word: headword),
                ].compactMap { $0 },
                pinyin: nil,
                senses: senses.map { Definition.Sense(partOfSpeech: $0.partOfSpeech, translation: $0.translation) },
                examples: examples
            ))
        }
        if let word = response.ce?.word, let senses = word.senses, !senses.isEmpty {
            return .definition(Definition(
                word: word.headword ?? query,
                pronunciations: [],
                pinyin: word.pinyin,
                senses: senses.map { Definition.Sense(partOfSpeech: nil, translation: $0.translation) },
                examples: examples
            ))
        }
        if let translation = response.translation, !translation.text.isEmpty {
            return .translation(TextTranslation(source: query, translation: translation.text))
        }
        return nil
    }

    /// 有道用词头和口音类型定位音频，接口未提供对应发音时只显示音标。
    private func pronunciation(
        _ accent: Definition.Pronunciation.Accent,
        phonetic: String?,
        speech: String?,
        word: String
    ) -> Definition.Pronunciation? {
        guard phonetic?.isEmpty == false || speech?.isEmpty == false else { return nil }
        let audioURL = speech?.isEmpty == false
            ? url("dictvoice", parameters: ["audio": word, "type": String(accent.rawValue)])
            : nil
        return Definition.Pronunciation(accent: accent, phonetic: phonetic, audioURL: audioURL)
    }

    /// 请求 JSON，并将 HTTP 错误和协议错误交由调用者显示。
    private func request<Response: Decodable>(
        _ path: String,
        parameters: [String: String],
        as type: Response.Type
    ) async throws -> Response {
        guard let url = url(path, parameters: parameters) else { throw URLError(.badURL) }
        let (data, response) = try await session.data(from: url)
        guard let response = response as? HTTPURLResponse, response.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(type, from: data)
    }

    /// 按表单查询规则保留原文中的加号和换行。
    private func url(_ path: String, parameters: [String: String]) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "dict.youdao.com"
        components.path = "/" + path
        components.queryItems = parameters.map { URLQueryItem(name: $0.key, value: $0.value) }
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }
}

private struct SuggestionResponse: Decodable {
    struct Result: Decodable {
        let code: Int
    }

    struct Payload: Decodable {
        let entries: [Suggestion]?
    }

    let result: Result
    let data: Payload?
}

private struct LookupResponse: Decodable {
    struct Dictionary<Word: Decodable>: Decodable {
        let word: Word?
    }

    struct EnglishWord: Decodable {
        struct Sense: Decodable {
            let partOfSpeech: String?
            let translation: String

            enum CodingKeys: String, CodingKey {
                case partOfSpeech = "pos"
                case translation = "tran"
            }
        }

        let headword: String?
        let ukPhonetic: String?
        let usPhonetic: String?
        let ukSpeech: String?
        let usSpeech: String?
        let senses: [Sense]?

        enum CodingKeys: String, CodingKey {
            case headword = "return-phrase"
            case ukPhonetic = "ukphone"
            case usPhonetic = "usphone"
            case ukSpeech = "ukspeech"
            case usSpeech = "usspeech"
            case senses = "trs"
        }
    }

    struct ChineseWord: Decodable {
        struct Sense: Decodable {
            let translation: String

            enum CodingKeys: String, CodingKey { case translation = "#text" }
        }

        let headword: String?
        let pinyin: String?
        let senses: [Sense]?

        enum CodingKeys: String, CodingKey {
            case headword = "return-phrase"
            case pinyin = "phone"
            case senses = "trs"
        }
    }

    struct Examples: Decodable {
        struct Pair: Decodable {
            let sentence: String?
            let translation: String?

            enum CodingKeys: String, CodingKey {
                case sentence
                case translation = "sentence-translation"
            }
        }

        let pairs: [Pair]

        enum CodingKeys: String, CodingKey { case pairs = "sentence-pair" }
    }

    struct Translation: Decodable {
        let text: String

        enum CodingKeys: String, CodingKey { case text = "tran" }
    }

    let ec: Dictionary<EnglishWord>?
    let ce: Dictionary<ChineseWord>?
    let examples: Examples?
    let translation: Translation?
    let code: Int?

    enum CodingKeys: String, CodingKey {
        case ec, ce, code
        case examples = "blng_sents_part"
        case translation = "fanyi"
    }
}
