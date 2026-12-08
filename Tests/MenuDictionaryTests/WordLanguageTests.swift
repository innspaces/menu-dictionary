import Foundation
import Testing
@testable import MenuDictionary

private final class WordFixture: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
        let word = items.first { $0.name == "q" }?.value
        let language = items.first { $0.name == "le" }?.value
        let body: String
        switch (url.path, word, language) {
        case ("/suggest", "sombras", "es"):
            body = #"{"result":{"code":200},"data":{"language":"es","entries":[{"entry":"sombras","explain":"影子 阴影"}]}}"#
        case ("/suggest", _, _):
            body = #"{"result":{"code":200},"data":{"language":"en","entries":[{"entry":"sombra","explain":"近似拼写"}]}}"#
        case (_, "sombras", "es"):
            body = #"{"input":"sombras","le":"es","multle":{"word":[{"return-phrase":{"l":{"i":"sombras"}},"trs":[{"tr":[{"l":{"i":["影子 阴影"]}}]}]}]}}"#
        case (_, "sombras", _):
            body = #"{"input":"sombras","meta":{"guessLanguage":"es"}}"#
        case (_, "chat", _):
            body = #"{"input":"chat","meta":{"guessLanguage":"fr"},"ec":{"word":{"return-phrase":"chat","trs":[{"tran":"聊天"}]}}}"#
        default:
            body = "{}"
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

private func wordClient() -> YoudaoClient {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [WordFixture.self]
    return YoudaoClient(configuration: config)
}

@Test func spanishSuggestionsAndDefinitionUseMatchingVoice() async throws {
    let client = wordClient()
    let suggestions = try await client.suggestions(for: "sombras")
    #expect(suggestions.first?.entry == "sombras")
    guard case .definition(let entry) = try await client.lookup("sombras") else {
        Issue.record("缺少西语词条"); return
    }
    #expect(entry.foreignLanguage == .spanish)
    #expect(entry.pronunciations.isEmpty)
    #expect(entry.senses.first?.translation == "影子、阴影")
    #expect(YoudaoClient.voice(entry.word, language: .spanish)?.query?.contains("le=es") == true)
}

@Test func exactEnglishWinsOverAmbiguousHint() async throws {
    guard case .definition(let entry) = try await wordClient().lookup("chat") else {
        Issue.record("缺少英文词条"); return
    }
    #expect(entry.foreignLanguage == nil)
    #expect(entry.senses.first?.translation == "聊天")
    #expect(PassageLanguage.markedLanguage(in: "（法）你好") == .french)
    #expect(PassageLanguage.wordLanguage("ありがとう") == .japanese)
    #expect(PassageLanguage.wordLanguage("안녕하세요") == .korean)
}

@MainActor @Test func manualWordUsesTextEngineAndAutomaticReturnsToDictionary() async throws {
    let id = UUID().uuidString
    let defaults = UserDefaults(suiteName: id)!
    defer { defaults.removePersistentDomain(forName: id) }
    let store = EngineStore(defaults: defaults)
    var engine = Engine.presets[0]
    engine.setScope(.word, enabled: false)
    store.select(engine)
    let query = "sombras"
    let panel = LookupModel(client: wordClient(), engines: store) { _, _ in }
    panel.lookUp(query)
    for _ in 0..<100 {
        if panel.resultQuery == query { break }
        try await Task.sleep(for: .milliseconds(10))
    }
    let main = LookupModel(client: wordClient(), engines: store) { _, _ in }
    main.prepareMainWindow(query)
    main.lookUp(query)
    guard case .result(.definition(let entry)) = main.content else {
        Issue.record("主窗口未复用弹层词条"); return
    }
    #expect(entry.foreignLanguage == .spanish)
    let key = LookupCache.Key(text: query, scope: .text, engine: engine, source: .portuguese, target: nil)
    store.lookupCache.store(.init(result: .translation(.init(source: query, translation: "葡语译文")), detectedSource: "es"), for: key)
    main.selectSource(.portuguese)
    guard case .result(.translation(let translation)) = main.content else {
        Issue.record("手动指定语种未走文本引擎"); return
    }
    #expect(translation.translation == "葡语译文")
    main.selectSource(nil)
    #expect(main.direction.source == "es")
    guard case .result(.definition) = main.content else {
        Issue.record("恢复自动后未切回词典"); return
    }
}
