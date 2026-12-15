import NaturalLanguage

/// 区分可直接查的词、明确的句段，以及需要根据词典结果判断的短输入。
enum LookupIntent {
    case word, passage, resolveFromResult

    init(_ text: String) {
        if text.contains(where: \.isNewline) {
            self = .passage
            return
        }
        // 缩写、连字符复合词和带符号的术语也是单个词条。
        if text.range(of: #"^[\p{Latin}\p{M}\d._+#’'\-]+$"#, options: .regularExpression) != nil {
            self = .word
            return
        }
        // 长段落直接进入主窗口，输入过程中不必逐词标注。
        if text.count > 48 {
            self = .passage
            return
        }
        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        tagger.string = text
        let words = tagger.tags(
            in: text.startIndex..<text.endIndex, unit: .word, scheme: .lexicalClass,
            options: [.omitWhitespace, .omitPunctuation]
        ).compactMap(\.0)
        let hasClauses = words.count >= 5 && text.contains { ",，;；".contains($0) }
        if words.count > 1 && (words.count >= 8 || hasClauses || text.last.map { ".!?。！？".contains($0) } == true) {
            self = .passage
        } else if words.count > 1 && (words.contains(.verb) || words.last == .adjective && words.contains(.pronoun)) {
            // 无句号的句子和动词短语可能相似。有词典义项时仍留在弹层。
            self = .resolveFromResult
        } else {
            self = .word
        }
    }
}
