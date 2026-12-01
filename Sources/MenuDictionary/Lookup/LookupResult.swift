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
}

struct TextTranslation: Sendable {
    let source: String
    let translation: String
}
