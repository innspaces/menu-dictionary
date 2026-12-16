import NaturalLanguage

enum PassageLanguage: String, CaseIterable, Sendable {
    case english = "en", chinese = "zh", japanese = "ja", korean = "ko", french = "fr"
    case german = "de", spanish = "es", russian = "ru", portuguese = "pt"
    case italian = "it", arabic = "ar", thai = "th", vietnamese = "vi"

    var title: String {
        switch self {
        case .english: "英文"
        case .chinese: "简体中文"
        case .japanese: "日语"
        case .korean: "韩语"
        case .french: "法语"
        case .german: "德语"
        case .spanish: "西班牙语"
        case .russian: "俄语"
        case .portuguese: "葡萄牙语"
        case .italian: "意大利语"
        case .arabic: "阿拉伯语"
        case .thai: "泰语"
        case .vietnamese: "越南语"
        }
    }

    var sourceTitle: String { self == .chinese ? "中文" : title }

    static func sourceTitle(for code: String) -> String {
        PassageLanguage(rawValue: code)?.sourceTitle
            ?? Locale(identifier: "zh_CN").localizedString(forLanguageCode: code) ?? code
    }

    var supportsYoudao: Bool {
        switch self {
        case .italian, .arabic, .thai, .vietnamese: false
        default: true
        }
    }

    static func youdaoCode(_ value: String?) -> String? {
        guard let value else { return nil }
        let code = ["eng": "en", "jap": "ja", "kor": "ko", "zh-CHS": "zh", "zh-CHT": "zh",
                    "fre": "fr", "ger": "de", "spa": "es", "rus": "ru", "por": "pt"][value] ?? value
        return PassageLanguage(rawValue: code)?.rawValue
    }

    private static let linkDetector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    // 只弱化两侧都是汉字的短英文片段，如「查看 README.md 和 API 文档」，保留成句的外语。
    private static let embeddedTerms: NSRegularExpression? = {
        let token = #"[A-Za-z][A-Za-z0-9_./+#-]*"#
        return try? NSRegularExpression(pattern: #"(?<=\p{Han})\h*\#(token)(?:\h+\#(token)){0,3}\h*(?=\p{Han})"#)
    }()

    /// 只过滤识别样本，原文、翻译请求与逐句范围保持不变。
    static func detect(_ text: String, youdaoHint: String? = nil) -> String? {
        let sample = String(text.prefix(2000))
        var body = sample
        if let linkDetector, sample.contains(".") || sample.contains("://") || sample.contains("@") {
            body = linkDetector.stringByReplacingMatches(in: sample, range: NSRange(sample.startIndex..., in: sample), withTemplate: " ")
        }
        if let embeddedTerms, body.utf8.contains(where: { $0 >= 128 }) {
            body = embeddedTerms.stringByReplacingMatches(in: body, range: NSRange(body.startIndex..., in: body), withTemplate: " ")
        }
        // 有道基于全文猜测语种。过滤后优先使用正文，普通段落仍允许有道校正。
        if let youdaoHint, body == sample { return youdaoHint }
        guard body.contains(where: \.isLetter),
              let language = NLLanguageRecognizer.dominantLanguage(for: body),
              language != .undetermined else { return youdaoHint }
        return language.rawValue.split(separator: "-").first.map(String.init)
    }
}

struct PassageDirection: Sendable {
    let source: String?
    let target: PassageLanguage

    init(source: String?, target: PassageLanguage?) {
        self.source = source
        self.target = target ?? (source == nil || source == "zh" ? .english : .chinese)
    }

    var viaChinese: Bool {
        source != nil && source != "zh" && target != .chinese && source != target.rawValue
    }

    // 有道词典的 le 选择与中文互译的外语。两种外语之间需要分两次翻译。
    func steps() throws -> [PassageLanguage] {
        guard let language = PassageLanguage(rawValue: source ?? "en"), language.supportsYoudao, target.supportsYoudao else {
            throw EngineError("有道词典暂不支持这组语言，请切换 AI 引擎或目标语言")
        }
        if language == target { return [] }
        return viaChinese ? [language, target] : [language == .chinese ? target : language]
    }
}
