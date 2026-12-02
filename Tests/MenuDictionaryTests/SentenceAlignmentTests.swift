import Foundation
import Testing
@testable import MenuDictionary

struct SentenceAlignmentTests {
    @Test func contextualLinesMustIdentifyTheEntireTranslation() {
        let mapping = SentenceAlignment(source: "he train leaves at nine. Please bring your ticket.", translation: "火车九点钟开。请带上你的票。")
        #expect(mapping.lineSeparatedSource == "he train leaves at nine.\nPlease bring your ticket.")
        let pairs = mapping.contextualMatches(lines: "火车九点钟开。\n请带上你的票。")
        #expect(pairs?["he train leaves at nine."] == .inPassage(NSRange(location: 0, length: "火车九点钟开。".utf16.count)))
        #expect(mapping.contextualMatches(lines: "火车九点钟开。请带上你的票。") == nil)
        #expect(mapping.contextualMatches(lines: "火车九点钟开。\n火车九点钟开。") == nil)
        #expect(mapping.contextualMatches(lines: "火车九点钟开。\n票已售完。") == nil)
    }

    @Test func reorderedAndSplitTranslation() throws {
        let source = "Bring your ticket and leave now. See you tomorrow."
        let target = "明天见。带上票。现在走。"
        let alignment = SentenceAlignment(source: source, translation: target)
        let first = try #require(alignment.source.first)
        let last = try #require(alignment.source.last)
        #expect(alignment.match("带上票。现在走。", for: first) == .inPassage((target as NSString).range(of: "带上票。现在走。")))
        #expect(alignment.match("明天见。", for: last) == .inPassage((target as NSString).range(of: "明天见。")))
    }

    @Test func ambiguousOrMissingTranslationRemainsSeparate() throws {
        let source = "Are you ready? Shall we go?"
        for target in ["好了。好了。", "一切就绪。", "全都好了。"] {
            let alignment = SentenceAlignment(source: source, translation: target)
            #expect(alignment.match("好了。", for: try #require(alignment.source.first)) == .separate("好了。"))
        }
        let repeated = SentenceAlignment(source: "Let's go. Let's go.", translation: "走吧。")
        #expect(repeated.match("走吧。", for: try #require(repeated.source.first)) == .separate("走吧。"))
    }

    @Test func offsetsReferToOriginalUTF16Characters() throws {
        let text = " 你好🌍！\n\n   我们走吧。 "
        let alignment = SentenceAlignment(source: text, translation: "Hello! Let's go.")
        #expect(alignment.source.map(\.text) == ["你好🌍！", "我们走吧。"])
        for sentence in alignment.source {
            #expect((text as NSString).substring(with: sentence.range) == sentence.text)
        }
        #expect(alignment.sentence(at: (text as NSString).range(of: "🌍").location + 1)?.text == "你好🌍！")
        #expect(alignment.sentence(at: (text as NSString).range(of: "我们").location)?.text == "我们走吧。")
        #expect(alignment.sentence(at: 0) == nil)
    }

    @Test func oneSourceSentenceCanHighlightEntireTranslation() {
        let target = "把票拿好。我们走吧。"
        let alignment = SentenceAlignment(source: "Grab the tickets and let's go.", translation: target)
        #expect(alignment.singleSentenceMatch == .inPassage(NSRange(location: 0, length: target.utf16.count)))
    }
}
