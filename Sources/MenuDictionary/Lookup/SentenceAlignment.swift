import Foundation
import NaturalLanguage

/// 使用原字符串的 UTF-16 范围，在系统编辑器和译文阅读区之间定位同一句。
struct PassageSentence: Sendable {
    let text: String
    let range: NSRange

    static func split(_ text: String) -> [Self] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        var sentences: [Self] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let slice = text[range]
            guard let first = slice.firstIndex(where: { !$0.isWhitespace }),
                  let last = slice.lastIndex(where: { !$0.isWhitespace }) else { return true }
            let trimmed = first..<text.index(after: last)
            sentences.append(Self(text: String(text[trimmed]), range: NSRange(trimmed, in: text)))
            return true
        }
        return sentences
    }
}

struct SentenceAlignment: Sendable {
    enum Match: Equatable {
        case inPassage(NSRange)
        case separate(String)
    }

    let source: [PassageSentence]
    private let target: [PassageSentence]
    private let targetKeys: [String]
    private let fullTarget: NSRange

    init(source: String, translation: String) {
        self.source = PassageSentence.split(source)
        target = PassageSentence.split(translation)
        targetKeys = target.map { Self.key($0.text) }
        fullTarget = NSRange(location: 0, length: translation.utf16.count)
    }

    func sentence(at offset: Int?) -> PassageSentence? {
        guard let offset else { return nil }
        return source.first { NSLocationInRange(offset, $0.range) }
    }

    var singleSentenceMatch: Match? {
        source.count == 1 ? .inPassage(fullTarget) : nil
    }

    /// 只认唯一且完整的译句；独立翻译与上下文不一致时保留为单句译文。
    func match(_ translation: String, for sentence: PassageSentence) -> Match {
        let separate = Match.separate(translation)
        guard source.filter({ $0.text == sentence.text }).count == 1 else { return separate }
        let parts = PassageSentence.split(translation).map { Self.key($0.text) }
        guard !parts.isEmpty, !parts.contains(""), parts.count <= target.count else { return separate }
        var found: NSRange?
        for start in 0...(target.count - parts.count) {
            let end = start + parts.count
            guard targetKeys[start..<end].elementsEqual(parts) else { continue }
            guard found == nil else { return separate }
            found = NSUnionRange(target[start].range, target[end - 1].range)
        }
        return found.map(Match.inPassage) ?? separate
    }

    /// 要求接口保留所有换行；每一行必须能在原译文中唯一定位，且合起来覆盖全文。
    func contextualMatches(lines: String) -> [String: Match]? {
        let translated = lines.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard translated.count == source.count else { return nil }
        var matches: [String: Match] = [:]
        var covered = IndexSet()
        for (sentence, line) in zip(source, translated) {
            let match = match(line, for: sentence)
            guard case .inPassage(let range) = match else { return nil }
            let indices = IndexSet(integersIn: range.location..<NSMaxRange(range))
            guard covered.isDisjoint(with: indices) else { return nil }
            covered.formUnion(indices)
            matches[sentence.text] = match
        }
        guard target.allSatisfy({ covered.contains($0.range.location) }) else { return nil }
        return matches
    }

    var lineSeparatedSource: String {
        source.map { $0.text.split(whereSeparator: \.isNewline).joined(separator: " ") }.joined(separator: "\n")
    }

    private static func key(_ text: String) -> String {
        // 保留大小写、词界和符号，避免把含义不同的相似译句标为对应句。
        text.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
