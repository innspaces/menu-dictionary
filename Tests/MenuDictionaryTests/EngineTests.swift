import Foundation
import Testing
@testable import MenuDictionary

@Test func numberedTranslationPreservesParagraphsAndRejectsMissingLines() throws {
    let passage = try NumberedPassage("Hello 👋!\r\n\r\nHello 👋!")
    #expect(passage.input == "[1] Hello 👋!\n[2] Hello 👋!")
    let result = try passage.result("[1] 你好！\n[2] 你好！")
    #expect(result.translation == "你好！\r\n\r\n你好！")
    #expect(result.sentencePairs[NSRange(location: 7, length: 3)] == passage.parts.last?.range)
    #expect(throws: EngineError.self) { try passage.result("[1] 你好！") }
    #expect(throws: EngineError.self) { try passage.result("[2] 你好！\n[1] 你好！") }
}

@Test func endpointsRejectUnsafeRemoteAddresses() throws {
    for base in ["http://example.com", "https://user:key@example.com", "https://example.com/?token=secret"] {
        #expect(throws: EngineError.self) { try Engine(base: base).endpoint("models") }
    }
    #expect(try Engine(base: "http://localhost:1234/v1/").endpoint("chat/completions").path == "/v1/chat/completions")
}

@Test func truncatedStreamIsNeverFinal() throws {
    var stream = AIStream()
    _ = try stream.consume(#"{"choices":[{"delta":{"content":"部分"}}]}"#)
    #expect(!stream.done)
    #expect(throws: EngineError.self) { try stream.consume(#"{"choices":[{"finish_reason":"length"}]}"#) }
    #expect(throws: EngineError.self) { try stream.consume(#"{"type":"error","error":{"message":"private"}}"#) }
}

private final class EngineFixture: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        var mime = "application/json"
        var status = 200
        let body: String
        switch url.path {
        case "/v1/models":
            body = #"{"data":[{"id":"z"},{"id":"a"}]}"#
        case "/v1/chat/completions" where request.value(forHTTPHeaderField: "Authorization") == "Bearer test":
            mime = "text/event-stream"
            body = """
            data: {"choices":[{"delta":{"content":"[1] 你"}}]}

            data: {"choices":[{"delta":{"content":"好！"}}]}

            data: [DONE]

            """
        case "/v1/messages" where request.value(forHTTPHeaderField: "x-api-key") == "test" && request.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01":
            mime = "text/event-stream"
            body = #"""
            event: content_block_delta
            data: {"delta":{"type":"text_delta","text":"{\"uk\":\"test\",\"senses\":[{\"text\":\"测试\"}],\"phrases\":[\"a test\"],\"examples\":[{\"en\":\"Test it.\",\"zh\":\"测试一下。\",\"sense\":1,\"term\":\"Test\",\"meaning\":\"测试\"},{\"en\":\"Another example.\",\"zh\":\"另一个例子。\",\"sense\":\"999\"}]}"}}

            event: message_stop
            data: {"type":"message_stop"}

            """#
        default:
            status = 401
            body = "{}"
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": mime])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

private func transport(_ api: EngineProtocol, key: String = "test") -> AITransport {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [EngineFixture.self]
    return AITransport(Engine(api: api, base: "https://example.invalid/v1", model: "test"), key: key, session: URLSession(configuration: config))
}

@MainActor @Test func openAIStreamingAndModels() async throws {
    let client = transport(.openAI)
    #expect(try await client.models() == ["a", "z"])
    var preview = ""
    let value = try await AITranslator(transport: client).lookup("Hello!", word: false) { preview = $0 }
    guard case .translation(let result) = value else { Issue.record("缺少译文"); return }
    #expect(preview.hasPrefix("你"))
    #expect(result.translation == "你好！")
    #expect(result.sentencePairs.count == 1)
}

@Test func anthropicDictionaryAndAudio() async throws {
    let value = try await AITranslator(transport: transport(.anthropic)).lookup("test", word: true) { _ in }
    guard case .definition(let word) = value else { Issue.record("缺少词条"); return }
    #expect(word.senses.first?.translation == "测试")
    #expect(word.pronunciations.compactMap(\.audioURL).count == 2)
    #expect(word.phrases == ["a test"])
    #expect(word.examples.first?.translation == "测试一下。")
    #expect(word.examples.first?.senseIndex == 0)
    #expect(word.examples.first?.sourceTerm == "Test")
    #expect(word.examples.first?.translatedTerm == "测试")
    #expect(word.examples.last?.senseIndex == nil)
}

@Test func unauthorizedRequiresExplicitRetry() async throws {
    do {
        _ = try await transport(.openAI, key: "invalid").complete(system: "test", input: "hello")
        Issue.record("鉴权失败不应成功")
    } catch {
        #expect(AITransport.message(error).contains("401"))
        #expect(!AITransport.message(error).contains("invalid"))
    }
}

@MainActor @Test func builtInIconsAndLegacyCustomEngine() throws {
    let suite = UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    #expect(EngineStore(defaults: defaults).choices.map(\.id) == ["openai", "anthropic", "deepseek"])
    for engine in Engine.presets {
        #expect(EngineIcon.image(engine) !== TablerIcon.plug.image)
        #expect(EngineIcon.image(engine).isValid)
    }
    let legacy = Engine(id: "custom", name: "旧配置", api: .anthropic)
    defaults.set(try JSONEncoder().encode([legacy]), forKey: "engines")
    defaults.set(legacy.id, forKey: "selectedEngine")
    let store = EngineStore(defaults: defaults)
    #expect(store.selected == legacy)
    #expect(store.choices.filter { $0.preset == nil } == [legacy])
    #expect(EngineIcon.image(legacy) === TablerIcon.plug.image)
}

@MainActor @Test func untouchedCustomDraftCanBeDiscardedDirectly() {
    let draft = EngineDraft(Engine())
    #expect(!draft.requiresRemovalConfirmation)
    draft.key = "test"
    #expect(draft.requiresRemovalConfirmation)
    draft.key = ""
    draft.engine.wordPrompt += " 新要求"
    #expect(draft.requiresRemovalConfirmation)
}

@MainActor @Test func quickMenuOnlyIncludesSavedEngines() throws {
    let suite = UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = EngineStore(defaults: defaults)
    #expect(store.quickChoices.isEmpty)
    var engine = Engine.presets[0]
    engine.model = "test"
    #expect(throws: EngineError.self) { try engine.validateForSave(key: "") }
    defaults.set(try JSONEncoder().encode([engine]), forKey: "engines")
    #expect(EngineStore(defaults: defaults).quickChoices == [engine])
}

@MainActor @Test func presetResetSeparatesAddressAndFullDraft() throws {
    for preset in Engine.presets {
        let draft = EngineDraft(preset)
        #expect(!draft.canRestorePreset)
        draft.engine.name = "改名"
        draft.engine.base = "https://example.invalid/v1"
        draft.engine.model = "custom"
        draft.engine.wordPrompt = "单词"
        draft.engine.passagePrompt = "文本"
        draft.key = "temporary"
        draft.models = ["custom"]
        draft.restoreAddress()
        #expect(draft.engine.base == preset.base)
        #expect(draft.engine.model == "custom")
        #expect(draft.engine.wordPrompt == "单词")
        #expect(draft.engine.passagePrompt == "文本")
        #expect(draft.key.isEmpty && draft.models.isEmpty)
        draft.key = "another"
        #expect(draft.canRestorePreset)
        draft.restorePreset()
        #expect(draft.engine == preset)
        #expect(draft.key.isEmpty)
        #expect(!draft.canRestorePreset)
    }
}

@Test func modelSearchSupportsPartialNamesAndMultipleTerms() {
    let names = (0..<516).map { "deployment-\($0)" } + ["GPT-4.1-mini", "gpt-4.1"]
    #expect(ModelFilter.matches(names, query: "  ") == names)
    #expect(ModelFilter.matches(names, query: "mini gPt") == ["GPT-4.1-mini"])
    #expect(ModelFilter.matches(names, query: "ment-515") == ["deployment-515"])
    #expect(ModelFilter.matches(names, query: "private-model").isEmpty)
}

@MainActor @Test func modelListRequiresKeyAndRefreshesAfterTyping() async throws {
    let client = transport(.openAI)
    let draft = EngineDraft(client.engine, session: client.session)
    draft.changeKey("   ")
    #expect(!draft.canFetchModels)
    await #expect(throws: EngineError.self) { try await transport(.openAI, key: " ").models() }
    draft.changeKey("first")
    draft.changeKey("")
    try await Task.sleep(for: .milliseconds(800))
    #expect(draft.models.isEmpty && draft.message.isEmpty)
    draft.changeKey("second")
    #expect(draft.models.isEmpty)
    for _ in 0..<50 where draft.models.isEmpty {
        try await Task.sleep(for: .milliseconds(50))
    }
    #expect(draft.models == ["a", "z"])
    #expect(draft.manualRefresh == 0)
    #expect(draft.engine.model == client.engine.model)
    draft.changeKey("")
    #expect(draft.models.isEmpty && !draft.canFetchModels)
}

@MainActor @Test func builtInDraftCannotBeRemovedEvenAfterRenaming() {
    let editor = EngineEditor()
    for preset in Engine.presets {
        let draft = EngineDraft(preset)
        draft.engine.name = "自定义名称"
        editor.drafts = [draft]
        editor.current = draft
        editor.remove(draft)
        #expect(editor.current === draft)
        #expect(editor.drafts.count == 1)
    }
    editor.add()
    let custom = editor.current!
    editor.remove(custom)
    #expect(editor.current == nil)
    #expect(!editor.drafts.contains { $0 === custom })
}

@MainActor @Test func engineScopesRouteWordsCandidatesAndPassages() throws {
    let suite = UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = EngineStore(defaults: defaults)
    var engine = Engine.presets[0]
    engine.model = "test"
    let word = LookupScope(query: "database", candidate: false)
    let chinese = LookupScope(query: "氢气", candidate: false)
    let candidate = LookupScope(query: "look it up", candidate: true)
    let text = LookupScope(query: "The train leaves at nine.", candidate: false)
    #expect(word == .word && chinese == .word && candidate == .word && text == .text)
    store.select(engine)
    #expect(store.engine(for: word) == engine && store.engine(for: text) == engine)
    engine.setScope(.word, enabled: false)
    store.select(engine)
    #expect(store.engine(for: word) == nil && store.engine(for: candidate) == nil)
    #expect(store.engine(for: text) == engine)
    engine.setScope(.text, enabled: false)
    #expect(throws: EngineError.self) { try engine.validateForSave(key: "test") }
    engine.setScope(.word, enabled: true)
    store.select(engine)
    #expect(store.engine(for: word) == engine && store.engine(for: text) == nil)
}

@MainActor @Test func localCredentialsAndScopesSurviveRestart() throws {
    let suite = UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    let keys = EngineKeys(directory: directory)
    defer {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }
    let store = EngineStore(defaults: defaults, keys: keys)
    var engine = Engine(base: "https://example.invalid/v1", model: "demo")
    engine.setScope(.word, enabled: false)
    #expect(try keys.read(engine) == nil)
    try store.save(engine, key: "temporary-secret")
    let reopened = EngineStore(defaults: defaults, keys: keys)
    #expect(reopened.engine(for: .word) == nil)
    #expect(reopened.engine(for: .text) == engine)
    #expect(try keys.read(engine) == "temporary-secret")
    #expect(defaults.data(forKey: "engines")?.range(of: Data("temporary-secret".utf8)) == nil)
    let manager = FileManager.default
    let file = try #require(manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first)
    #expect(try manager.attributesOfItem(atPath: directory.path)[.posixPermissions] as? Int == 0o700)
    #expect(try manager.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
    var other = engine
    other.base = "https://other.invalid/v1"
    #expect(try keys.read(other) == nil)
    try store.save(engine, key: "replacement")
    #expect(try keys.read(engine) == "replacement")
    try store.remove(engine)
    #expect(try keys.read(engine) == nil)
}

@Test func passagePromptPreservesStyleAndSpecifiesSelectedLanguage() {
    let prompt = NumberedPassage.prompt("保留技术术语", target: .french)
    #expect(prompt.contains("保留技术术语"))
    #expect(prompt.contains("目标语言为法语"))
    #expect(prompt.hasSuffix(NumberedPassage.format))
}
