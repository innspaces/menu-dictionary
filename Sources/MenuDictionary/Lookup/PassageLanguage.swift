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

    static func detect(_ text: String) -> String? {
        guard !text.isEmpty, let language = NLLanguageRecognizer.dominantLanguage(for: String(text.prefix(2000))),
              language != .undetermined else { return nil }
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
