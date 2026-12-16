import Foundation

/// 调用有道网页接口，将联想、词条和文本翻译转换为查词模块使用的数据。
struct YoudaoClient: Sendable {
    private let session: URLSession

    init(configuration: URLSessionConfiguration = .ephemeral) {
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 12
        session = URLSession(configuration: configuration)
    }

    /// 返回最多五条候选及其简明释义。
    func suggestions(for query: String) async throws -> [Suggestion] {
        let standard = try await suggestions(for: query, language: nil)
        guard !standard.contains(where: { $0.entry.caseInsensitiveCompare(query) == .orderedSame }),
              let language = PassageLanguage.wordLanguage(query) else { return standard }
        try Task.checkCancellation()
        guard let other = try? await suggestions(for: query, language: language),
              other.contains(where: { $0.entry.caseInsensitiveCompare(query) == .orderedSame }) else { return standard }
        return other
    }

    private func suggestions(for query: String, language: PassageLanguage?) async throws -> [Suggestion] {
        var parameters = ["q": query, "num": "5", "doctype": "json"]
        parameters["le"] = language?.rawValue
        let response = try await request(
            "suggest",
            parameters: parameters,
            as: SuggestionResponse.self
        )
        switch response.result.code {
        case 200:
            if let language, let actual = response.data?.language, PassageLanguage.youdaoCode(actual) != language.rawValue { return [] }
            return response.data?.entries ?? []
        case 404: return []
        default: throw URLError(.badServerResponse)
        }
    }

    /// 优先匹配原词，缺少精确词条时再按语种查询。
    func lookup(_ query: String) async throws -> LookupResult? {
        let intent = LookupIntent(query)
        if intent == .passage {
            return try await translatePassage(query, target: nil).result
        }
        let requestText = query.split(whereSeparator: \.isNewline).joined(separator: " ")
        let isChineseTerm = query.range(of: #"^\p{Han}+$"#, options: .regularExpression) != nil
        if isChineseTerm {
            // 完整汉英词典包含带调拼音、逐条回译和网络释义；未收录的输入继续查简明词典或整句翻译。
            let entry = try? await request(
                "jsonapi",
                parameters: ["q": query, "dicts": #"{"count":4,"dicts":[["ce","ce_new","web_trans","blng_sents_part"]]}"#],
                as: YoudaoChineseEntry.self
            )
            try Task.checkCancellation()
            if let definition = entry?.definition(for: query, audioURL: englishAudioURL) {
                return .definition(definition)
            }
        }
        let isEnglishEntry = query.range(of: #"\p{Latin}"#, options: .regularExpression) != nil
        let response: LookupResponse
        do {
            response = try await dictionaryResponse(for: requestText)
        } catch is DecodingError where isChineseTerm {
            return try await exactSuggestedDefinition(for: query)
        } catch is DecodingError where isEnglishEntry {
            return try await fullEnglishLookup(for: query)
        }
        if response.code != nil { throw URLError(.badServerResponse) }
        if isChineseTerm, let input = response.input, input != query {
            return try await exactSuggestedDefinition(for: query)
        }

        let mismatch = isEnglishEntry && response.input.map { $0.caseInsensitiveCompare(requestText) != .orderedSame } == true
        if mismatch, let recovered = try await fullEnglishLookup(for: query) { return recovered }
        // 精确英文词头优先。拼写纠错、相似词和默认英文机翻不能覆盖其他语种的原词。
        let exact = response.ec?.words.contains { $0.headword?.caseInsensitiveCompare(query) == .orderedSame && $0.senses?.isEmpty == false } == true
        if !exact, !isChineseTerm,
           let language = PassageLanguage.wordLanguage(query, hint: response.input == query ? response.meta?.guessLanguage : nil),
           let definition = try await foreignDefinition(query, language: language) {
            return .definition(definition)
        }
        if mismatch { return nil }
        if isEnglishEntry, let echo = response.input ?? response.ec?.words.first?.headword,
           echo.caseInsensitiveCompare(requestText) != .orderedSame {
            return try await fullEnglishLookup(for: query)
        }
        return lookupResult(from: response, query: query)
    }

    /// 多语种词典复用词头和释义结构。法、日、韩等专用词典缺少通用字段时取精确联想。
    private func foreignDefinition(_ query: String, language: PassageLanguage) async throws -> Definition? {
        try Task.checkCancellation()
        let entry = try? await request("jsonapi_s", parameters: [
            "q": query, "le": language.rawValue, "doctype": "json", "jsonversion": "4",
            "dicts": #"{"count":4,"dicts":[["multle","blng_sents_part","fanyi"]]}"#
        ], as: LookupResponse.self)
        let matched = entry?.input?.caseInsensitiveCompare(query) == .orderedSame && entry?.le == language.rawValue ? entry : nil
        let word = matched?.multle?.words.first { $0.headword?.caseInsensitiveCompare(query) == .orderedSame }
        var senses = (word?.senses ?? []).compactMap { sense -> Definition.Sense? in
            let text = sense.translation.trimmed
            guard !text.isEmpty else { return nil }
            let formatted = language == .spanish ? text.replacingOccurrences(of: #"(?<=\p{Han}) +(?=\p{Han})"#, with: "、", options: .regularExpression) : text
            return .init(partOfSpeech: sense.partOfSpeech, translation: formatted, audioURL: nil)
        }
        if senses.isEmpty {
            try Task.checkCancellation()
            let entries = try await suggestions(for: query, language: language)
            let exact = entries.first { $0.entry.caseInsensitiveCompare(query) == .orderedSame }
            let translation = matched?.translation
            let fallback = translation?.type == language.rawValue + "2zh-CHS" ? translation?.text : nil
            guard let text = (exact?.explain ?? fallback)?.trimmed, !text.isEmpty else { return nil }
            senses = [.init(partOfSpeech: nil, translation: text, audioURL: nil)]
        }
        return Definition(word: query, pronunciations: [], pinyin: nil, senses: senses,
                          examples: matched?.examples?.examples ?? [], webTranslations: [], foreignLanguage: language)
    }

    /// 先用本机识别结果选择词典，再用同一响应的语种校正方向。方向一致时复用首个译文。
    func translatePassage(_ query: String, source: PassageLanguage? = nil, target: PassageLanguage?) async throws -> (direction: PassageDirection, result: LookupResult?) {
        let text = query.split(whereSeparator: \.isNewline).joined(separator: " ")
        var direction = PassageDirection(source: source?.rawValue ?? PassageLanguage.detect(text), target: target)
        let initial = (try? direction.steps().first) ?? .english
        do {
            let first = try await translationResponse(text, language: initial.rawValue)
            if source == nil, (first.fanyi?.input ?? first.input) == text,
               let hint = PassageLanguage.youdaoCode(first.meta?.guessLanguage), hint != direction.source {
                direction = PassageDirection(source: PassageLanguage.detect(text, youdaoHint: hint), target: target)
            }
            if let value = try await sentenceTranslation(for: text, direction: direction, first: (initial, first)) {
                return (direction, .translation(TextTranslation(source: query, translation: value)))
            }
        } catch is DecodingError {
            // 整段返回结构异常时继续尝试逐句翻译。
        }
        return (direction, try await translateBySentence(query, direction: direction))
    }

    /// 整段串词或缺少译文时逐句重试。只交付完整结果，避免漏句或混入其他词条。
    private func translateBySentence(_ query: String, direction: PassageDirection) async throws -> LookupResult? {
        let sentences = PassageSentence.split(query)
        guard sentences.count > 1 else { return nil }
        var cache: [String: String] = [:]
        var translated: [(PassageSentence, String)] = []
        for sentence in sentences {
            try Task.checkCancellation()
            let text = sentence.text.split(whereSeparator: \.isNewline).joined(separator: " ")
            if cache[text] == nil {
                cache[text] = try await translateFragment(text, direction: direction)?.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard let value = cache[text], !value.isEmpty else { return nil }
            translated.append((sentence, value))
        }
        return .translation(TextTranslation(source: query, sentences: translated))
    }

    /// 有道会把点分驼峰配置名拆成两句话。仅在占位符完整返回时还原，否则按原句查询。
    private func translateFragment(_ text: String, direction: PassageDirection) async throws -> String? {
        let identifiers = text.matches(of: /\b[A-Za-z_]\w*(?:\.\w+)*\.[a-z]\w*[A-Z]\w*\b/)
        guard !identifiers.isEmpty, !text.localizedCaseInsensitiveContains("QCVAR") else {
            return try await sentenceTranslation(for: text, direction: direction)
        }
        var masked = text
        var replacements: [(String, String)] = []
        for (index, match) in identifiers.reversed().enumerated() {
            let token = "QCVAR\(index + 1)"
            replacements.append((token, String(text[match.range])))
            masked.replaceSubrange(match.range, with: token)
        }
        if var translation = try await sentenceTranslation(for: masked, direction: direction) {
            // 从较长编号开始替换，防止第一个标记匹配到第十个标记。
            for (token, original) in replacements.reversed() where translation.components(separatedBy: token).count == 2 {
                translation = translation.replacingOccurrences(of: token, with: original)
            }
            if !translation.localizedCaseInsensitiveContains("QCVAR"),
               replacements.allSatisfy({ translation.contains($0.1) }) { return translation }
        }
        try Task.checkCancellation()
        return try await sentenceTranslation(for: text, direction: direction)
    }

    /// 简明接口偶尔成功返回其他词条；完整词典只重查一次，同时核对回显与词头。
    private func fullEnglishLookup(for query: String) async throws -> LookupResult? {
        try Task.checkCancellation()
        let response = try await request(
            "jsonapi",
            parameters: ["q": query, "dicts": #"{"count":4,"dicts":[["ec","blng_sents_part"]]}"#],
            as: LookupResponse.self
        )
        guard response.code == nil else { throw URLError(.badServerResponse) }
        guard response.input?.caseInsensitiveCompare(query) == .orderedSame,
              response.ec?.words.contains(where: { $0.headword?.caseInsensitiveCompare(query) == .orderedSame }) == true else { return nil }
        return lookupResult(from: response, query: query)
    }

    /// 单句对照只读取翻译字段，并核对接口回显，避免将纠错或其他词条当作译文。
    func sentenceTranslation(for query: String, direction: PassageDirection, reverse: Bool = false) async throws -> String? {
        try await sentenceTranslation(for: query, direction: direction, reverse: reverse, first: nil)
    }

    private func sentenceTranslation(for query: String, direction: PassageDirection, reverse: Bool = false, first: (PassageLanguage, SentenceResponse)?) async throws -> String? {
        let steps = try direction.steps()
        var value = query
        var fromChinese = reverse ? direction.target == .chinese : direction.source == "zh"
        for (index, language) in (reverse ? Array(steps.reversed()) : steps).enumerated() {
            try Task.checkCancellation()
            let code = language.rawValue
            let expected = fromChinese ? "zh-CHS2" + code : code + "2zh-CHS"
            let response: SentenceResponse
            if index == 0, let first, first.0 == language {
                response = first.1
            } else {
                response = try await translationResponse(value, language: code)
            }
            if let answer = response.fanyi, answer.type == nil || answer.type == expected,
               (answer.input ?? response.input) == value, !answer.text.trimmed.isEmpty {
                value = answer.text
            } else if LookupIntent(value) == .word,
                      let term = try await translatedWord(value, language: language, fromChinese: fromChinese) {
                value = term
            } else {
                return nil
            }
            fromChinese.toggle()
        }
        return value
    }

    /// 手动指定单词语种时，整句接口可能只返回词条。只接受所选词典的同名结果。
    private func translatedWord(_ word: String, language: PassageLanguage, fromChinese: Bool) async throws -> String? {
        if !fromChinese && language.isForeignDictionary {
            guard let entry = try await foreignDefinition(word, language: language) else { return nil }
            return entry.senses.map(\.translation).joined(separator: "；")
        }
        let entries = try await suggestions(for: word, language: language)
        return entries.first { $0.entry.caseInsensitiveCompare(word) == .orderedSame && !$0.explain.trimmed.isEmpty }?.explain
    }

    private func translationResponse(_ query: String, language: String) async throws -> SentenceResponse {
        try await request(
            "jsonapi_s",
            parameters: ["q": query, "le": language, "doctype": "json", "jsonversion": "4",
                         "dicts": #"{"count":4,"dicts":[["fanyi"]]}"#],
            as: SentenceResponse.self
        )
    }

    private func dictionaryResponse(for text: String) async throws -> LookupResponse {
        try await request(
            "jsonapi_s",
            parameters: [
                "q": text,
                "doctype": "json",
                "jsonversion": "4",
                "dicts": #"{"count":4,"dicts":[["ec","ce","blng_sents_part","fanyi"]]}"#,
            ],
            as: LookupResponse.self
        )
    }

    private func lookupResult(from response: LookupResponse, query: String) -> LookupResult? {
        let examples = response.examples?.examples ?? []

        let words = response.ec?.words ?? []
        if let word = words.first(where: { $0.headword == query }) ?? words.first(where: { $0.headword?.caseInsensitiveCompare(query) == .orderedSame }) ?? words.first,
           let senses = word.senses, !senses.isEmpty {
            let headword = word.headword ?? query
            let language = senses.first.flatMap { PassageLanguage.markedLanguage(in: $0.translation) }
            return .definition(Definition(
                word: headword,
                pronunciations: language == nil ? [
                    pronunciation(.british, phonetic: word.ukPhonetic, speech: word.ukSpeech, word: headword),
                    pronunciation(.american, phonetic: word.usPhonetic, speech: word.usSpeech, word: headword),
                ].compactMap { $0 } : [],
                pinyin: nil,
                senses: senses.map { Definition.Sense(partOfSpeech: $0.partOfSpeech, translation: $0.translation, audioURL: nil) },
                examples: examples,
                webTranslations: [], foreignLanguage: language
            ))
        }
        if let word = response.ce?.word, let senses = word.senses, !senses.isEmpty {
            return .definition(.chinese(
                word: word.headword ?? query,
                pinyin: word.pinyin,
                senses: senses.map { sense in
                    Definition.Sense(partOfSpeech: nil, translation: sense.translation, audioURL: voiceURL(sense.voice), gloss: sense.gloss)
                },
                examples: examples
            ))
        }
        if let translation = response.translation, !translation.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .translation(TextTranslation(source: query, translation: translation.text))
        }
        return nil
    }

    /// 词典返回其他词条或结构异常时，只使用与中文原词完全相同的候选。
    private func exactSuggestedDefinition(for query: String) async throws -> LookupResult? {
        try Task.checkCancellation()
        guard let suggestion = try await suggestions(for: query).first(where: { $0.entry == query }) else { return nil }
        let terms = suggestion.explain.components(separatedBy: CharacterSet(charactersIn: ";；"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !terms.isEmpty else { return nil }
        let senses = terms.map { term in
            let isEnglish = term.range(of: #"^\p{Latin}[\p{Latin}\p{M}\d '’.-]*$"#, options: .regularExpression) != nil
            let audioURL = isEnglish ? url("dictvoice", parameters: ["audio": term, "type": "2"]) : nil
            return Definition.Sense(partOfSpeech: nil, translation: term, audioURL: audioURL)
        }
        return .definition(.chinese(word: query, pinyin: nil, senses: senses, examples: []))
    }

    private func englishAudioURL(_ text: String) -> URL? {
        guard text.range(of: #"\p{Latin}"#, options: .regularExpression) != nil,
              text.range(of: #"\p{Han}"#, options: .regularExpression) == nil else { return nil }
        return url("dictvoice", parameters: ["audio": text, "type": "2"])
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

    /// 汉英词条的 voice 是表单编码的发音参数，例如 how+do+you+do&type=2。
    private func voiceURL(_ voice: String?) -> URL? {
        guard let voice, !voice.isEmpty else { return nil }
        let query = voice.replacingOccurrences(of: "+", with: "%20")
        guard let items = URLComponents(string: "?audio=" + query)?.queryItems,
              let text = items.first?.value, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        var parameters = ["audio": text]
        for item in items.dropFirst() where item.name == "type" || item.name == "le" {
            parameters[item.name] = item.value
        }
        return url("dictvoice", parameters: parameters)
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

    static func voice(_ text: String, language: PassageLanguage) -> URL? {
        guard language.isForeignDictionary else { return nil }
        return url("dictvoice", parameters: ["audio": text, "le": language.rawValue])
    }

    static func voice(_ text: String, type: Int) -> URL? {
        url("dictvoice", parameters: ["audio": text, "type": String(type)])
    }

    private func url(_ path: String, parameters: [String: String]) -> URL? {
        Self.url(path, parameters: parameters)
    }

    /// 按表单查询规则保留原文中的加号和换行。
    private static func url(_ path: String, parameters: [String: String]) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "dict.youdao.com"
        components.path = "/" + path
        components.queryItems = parameters.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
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
        let language: String?
    }

    let result: Result
    let data: Payload?
}

private struct SentenceResponse: Decodable {
    struct Metadata: Decodable { let guessLanguage: String? }
    let meta: Metadata?
    let input: String?
    let fanyi: LookupResponse.Translation?
}

private struct LookupResponse: Decodable {
    struct Dictionary<Word: Decodable>: Decodable {
        let word: Word?
    }

    struct EnglishDictionary: Decodable {
        let words: [EnglishWord]
        private enum CodingKeys: String, CodingKey { case word }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            if var list = try? fields.nestedUnkeyedContainer(forKey: .word) {
                var entries: [EnglishWord] = []
                while !list.isAtEnd { entries.append(try list.decode(EnglishWord.self)) }
                words = entries
            } else {
                words = try fields.decodeIfPresent(EnglishWord.self, forKey: .word).map { [$0] } ?? []
            }
        }
    }

    struct EnglishWord: Decodable {
        struct Sense: Decodable {
            let partOfSpeech: String?
            let translation: String

            private struct Group: Decodable {
                struct Line: Decodable { let i: [String] }
                let l: Line
            }

            init(from decoder: Decoder) throws {
                let fields = try decoder.container(keyedBy: CodingKeys.self)
                if let text = try fields.decodeIfPresent(String.self, forKey: .translation) {
                    translation = text
                    partOfSpeech = try fields.decodeIfPresent(String.self, forKey: .partOfSpeech)
                } else {
                    let text = try fields.decode([Group].self, forKey: .tr).flatMap { $0.l.i }.joined(separator: "；")
                    let pieces = text.split(maxSplits: 1, whereSeparator: \.isWhitespace)
                    if pieces.count == 2, pieces[0].range(of: #"^[A-Za-z]+\.$"#, options: .regularExpression) != nil {
                        partOfSpeech = String(pieces[0])
                        translation = String(pieces[1])
                    } else {
                        partOfSpeech = nil
                        translation = text
                    }
                }
            }

            enum CodingKeys: String, CodingKey {
                case tr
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

        private struct Phrase: Decodable {
            struct Line: Decodable { let i: String }
            let l: Line
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            if let phrase = try? fields.decode(String.self, forKey: .headword) {
                headword = phrase
            } else {
                headword = try fields.decodeIfPresent(Phrase.self, forKey: .headword)?.l.i
            }
            ukPhonetic = try fields.decodeIfPresent(String.self, forKey: .ukPhonetic)
            usPhonetic = try fields.decodeIfPresent(String.self, forKey: .usPhonetic)
            ukSpeech = try fields.decodeIfPresent(String.self, forKey: .ukSpeech)
            usSpeech = try fields.decodeIfPresent(String.self, forKey: .usSpeech)
            senses = try fields.decodeIfPresent([Sense].self, forKey: .senses)
        }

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
            let voice: String?
            let gloss: String?

            enum CodingKeys: String, CodingKey {
                case translation = "#text"
                case voice
                case gloss = "#tran"
            }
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

    struct Translation: Decodable {
        let input: String?
        let text: String
        let type: String?

        enum CodingKeys: String, CodingKey {
            case input, type
            case text = "tran"
        }
    }

    let meta: SentenceResponse.Metadata?
    let le: String?
    let multle: EnglishDictionary?
    let ec: EnglishDictionary?
    let ce: Dictionary<ChineseWord>?
    let input: String?
    let examples: YoudaoExamples?
    let translation: Translation?
    let code: Int?

    enum CodingKeys: String, CodingKey {
        case ec, ce, code, input, meta, le, multle
        case examples = "blng_sents_part"
        case translation = "fanyi"
    }
}

/// 两种词典接口使用相同的双语例句格式。
struct YoudaoExamples: Decodable {
    private struct Pair: Decodable {
        let sentence: String?
        let translation: String?

        enum CodingKeys: String, CodingKey {
            case sentence
            case translation = "sentence-translation"
        }
    }

    private let pairs: [Pair]
    private enum CodingKeys: String, CodingKey { case pairs = "sentence-pair" }

    var examples: [Definition.Example] {
        pairs.prefix(3).compactMap { pair in
            guard let sentence = pair.sentence, !sentence.isEmpty else { return nil }
            return .init(sentence: sentence, translation: pair.translation)
        }
    }
}
