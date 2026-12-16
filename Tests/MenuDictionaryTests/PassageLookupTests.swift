import Foundation
import Testing
@testable import MenuDictionary

private final class PassageFixture: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!.first { $0.name == "q" }!.value!
        let body: String
        let language = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "le" }?.value
        switch query {
        case "请下载：https://www.example.com/dashboard/downloader。":
            body = #"{"input":"请下载：https://www.example.com/dashboard/downloader。","meta":{"guessLanguage":"eng"},"fanyi":{"type":"zh-CHS2en","tran":"Download here: https://www.example.com/dashboard/downloader."}}"#
        case "The train leaves at nine." where language == "fr":
            body = #"{"input":"The train leaves at nine.","fanyi":{"type":"fr2zh-CHS","tran":"火车九点开。"}}"#
        case "The train leaves at nine.":
            body = #"{"input":"The train leaves at nine.","meta":{"guessLanguage":"fr"},"fanyi":{"type":"en2zh-CHS","tran":"错误方向"}}"#
        case "火车九点开。" where language == "ja":
            body = #"{"input":"火车九点开。","fanyi":{"type":"zh-CHS2ja","tran":"列車は九時に出発します。"}}"#
        case "We are ready.": body = #"{"input":"We are ready.","fanyi":{"tran":"准备好了。出发吧！"}}"#
        case "We are ready. Go now!": body = #"{"input":"We are ready. Go now!","fanyi":{"tran":"整段译文"}}"#
        case "We are ready. Try again.": body = "{}"
        case "We are ready. We are ready.": body = #"{"input":"blethered"}"#
        case "Go now! We are ready.": body = #"{"ec":{"word":123}}"#
        case "Go now!": body = #"{"input":"Go now!","fanyi":{"tran":"走！"}}"#
        case "Enable QCVAR1?": body = #"{"input":"Enable QCVAR1?","fanyi":{"tran":"启用QCVAR1吗？"}}"#
        default: body = #"{"input":"wrong","fanyi":{"tran":"无关内容"}}"#
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

private func passageClient() -> YoudaoClient {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [PassageFixture.self]
    return YoudaoClient(configuration: config)
}

@MainActor
@Test func singleLinePanelSubmitsOriginalParagraphAndSkipsSuggestions() {
    var submitted = ""
    let model = LookupModel(client: passageClient()) { _, text in submitted = text }
    let paragraph = "We packed light.\r\nThe sun rose."
    model.updateQuery(paragraph)
    #expect(model.panelQuery == "We packed light. The sun rose.")
    model.updateQuery(model.panelQuery)
    #expect(model.query == paragraph)
    model.submit()
    #expect(submitted == paragraph)
    let sentence = "No description, website, or topics provided."
    model.updateQuery(sentence)
    guard case .empty = model.content else {
        Issue.record("整句输入应提示用户按回车打开主窗口")
        return
    }
    model.submit()
    #expect(submitted == sentence)
    #expect(LookupIntent(String(sentence.dropLast())) == .passage)
    #expect(LookupIntent("light") == .word)
    #expect(LookupIntent("public transport") != .passage)
}

@Test func prefersWholeTranslation() async throws {
    guard case .translation(let result) = try await passageClient().lookup("We are ready. Go now!") else {
        Issue.record("缺少整段译文"); return
    }
    #expect(result.translation == "整段译文")
    #expect(result.sentencePairs.isEmpty)
}

@Test func fallbackPreservesRepeatedSentenceRangesAndParagraphs() async throws {
    guard case .translation(let result) = try await passageClient().lookup("We are ready.\n\nWe are ready.") else {
        Issue.record("缺少逐句译文"); return
    }
    let line = "准备好了。出发吧！"
    #expect(result.translation == line + "\n\n" + line)
    let second = NSRange(location: line.utf16.count + 2, length: line.utf16.count)
    #expect(result.sentencePairs[second] == NSRange(location: 15, length: 13))
}

@Test func malformedDictionaryStillAllowsTranslation() async throws {
    guard case .translation(let result) = try await passageClient().lookup("Go now! We are ready.") else {
        Issue.record("未恢复译文"); return
    }
    #expect(result.translation == "走！ 准备好了。出发吧！")
}

@Test func rejectsIncompleteOrUnrelatedTranslation() async throws {
    #expect(try await passageClient().lookup("We are ready. Try again.") == nil)
}

@Test func fallbackKeepsEditorSettingName() async throws {
    guard case .translation(let result) = try await passageClient().lookup("We are ready. Enable editor.accessibilitySupport?") else {
        Issue.record("缺少带配置名的译文"); return
    }
    #expect(result.translation.hasSuffix("启用editor.accessibilitySupport吗？"))
    #expect(result.sentencePairs.count == 2)
}

@Test func automaticTargetAndManualOverride() throws {
    let french = PassageLanguage.detect("La lumière dorée du soleil couchant caresse doucement les toits de Paris.")
    #expect(french == "fr")
    #expect(PassageDirection(source: french, target: nil).target == .chinese)
    #expect(PassageDirection(source: "zh", target: nil).target == .english)
    #expect(PassageLanguage.youdaoCode("jap") == "ja")
    #expect(PassageLanguage.youdaoCode("eng") == "en")
    #expect(try PassageDirection(source: french, target: .english).steps() == [.french, .english])
    #expect(try PassageDirection(source: "zh", target: .japanese).steps() == [.japanese])
    #expect(throws: EngineError.self) { try PassageDirection(source: "zh", target: .italian).steps() }
}

@MainActor
@Test func chinesePassageWithLinkTargetsEnglishAndKeepsOriginalInput() throws {
    let url = "https://www.example.com/dashboard/downloader"
    let text = "问题已修复。请通过以下链接重新下载：\(url)。"
    let model = LookupModel(client: passageClient(), initialQuery: text) { _, _ in }
    model.prepareMainWindow(text)
    #expect(model.detectedSource == "zh")
    #expect(model.direction.target == .english)
    #expect(NumberedPassage.prompt("", target: model.direction.target).contains("目标语言为英文"))
    #expect(try NumberedPassage(model.query).input.contains(url))
    #expect(model.query == text)
}

@Test func linksAndEmailDoNotDetermineThePassageLanguage() {
    let link = "https://www.example.com/dashboard/downloader"
    #expect(PassageLanguage.detect("請再試一次：\(link)。") == "zh")
    #expect(PassageLanguage.detect("\(link)\n请联系 support@example.com 后重试。") == "zh")
    #expect(PassageLanguage.detect("こちらのリンクから再度ダウンロードしてください：\(link)。") == "ja")
    #expect(PassageLanguage.detect("Please download the video again at \(link).") == "en")
}

@Test func productNamesInsideChineseProseDoNotChangeTranslationDirection() {
    #expect(PassageLanguage.detect("修复了 Video Tools 的 Dashboard Downloader 下载问题。") == "zh")
    #expect(PassageLanguage.detect("请查看 README.md 和 API 文档。") == "zh")
    #expect(PassageLanguage.detect("How do I translate 中文?") == "en")
    #expect(PassageLanguage.detect("Please read 中文使用说明 for details.") == "en")
    #expect(PassageLanguage.detect("詳細は API 仕様書をご覧ください。") == "ja")
    #expect(PassageLanguage.detect("이 링크에서 다시 다운로드하세요. https://example.com/download") == "ko")
}

@Test func youdaoHintCannotReverseDirectionOfChineseTextWithLink() async throws {
    let text = "请下载：https://www.example.com/dashboard/downloader。"
    let response = try await passageClient().translatePassage(text, target: nil)
    #expect(response.direction.source == "zh")
    #expect(response.direction.target == .english)
    guard case .translation(let answer) = response.result else {
        Issue.record("未保留中文正文的翻译方向"); return
    }
    #expect(answer.source == text)
    #expect(answer.translation == "Download here: https://www.example.com/dashboard/downloader.")
}

@Test func serviceDetectionCorrectsDirectionAndKeepsManualTarget() async throws {
    let client = passageClient()
    let automatic = try await client.translatePassage("The train leaves at nine.", target: nil)
    #expect(automatic.direction.source == "fr")
    guard case .translation(let chinese) = automatic.result else {
        Issue.record("未按接口识别的语种重查"); return
    }
    #expect(chinese.translation == "火车九点开。")
    let manual = try await client.translatePassage("The train leaves at nine.", target: .japanese)
    guard case .translation(let japanese) = manual.result else {
        Issue.record("未保留指定目标语言"); return
    }
    #expect(japanese.translation == "列車は九時に出発します。")
}

@Test func manualSourceTakesPriorityUntilAutomaticIsRestored() async throws {
    let client = passageClient()
    let text = "The train leaves at nine."
    let manual = try await client.translatePassage(text, source: .english, target: nil)
    #expect(manual.direction.source == "en")
    #expect(manual.direction.target == .chinese)
    let automatic = try await client.translatePassage(text, source: nil, target: nil)
    #expect(automatic.direction.source == "fr")
}

@Test func explicitSourceReplacesDetectionInAIPrompt() {
    let prompt = NumberedPassage.prompt("保留术语", source: .french, target: .japanese)
    #expect(prompt.contains("原文语言法语"))
    #expect(prompt.contains("目标语言为日语"))
    #expect(!prompt.contains("自动识别"))
}
