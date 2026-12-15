import Foundation
import Synchronization
import Testing
@testable import MenuDictionary

@MainActor
@Test func cacheEvictsByRecencyAndSize() {
    let cache = LookupCache(countLimit: 2, byteLimit: 4096)
    func key(_ text: String) -> LookupCache.Key {
        .init(text: text, scope: .text, engine: nil, source: nil, target: nil)
    }
    func value(_ text: String) -> LookupCache.Value {
        .init(result: .translation(.init(source: "Hello.", translation: text)), detectedSource: "en")
    }
    cache.store(value("甲"), for: key("a"))
    cache.store(value("乙"), for: key("b"))
    #expect(cache.value(for: key("a")) != nil)
    cache.store(value("丙"), for: key("c"))
    #expect(cache.value(for: key("b")) == nil)
    cache.store(value(String(repeating: "x", count: 5000)), for: key("a"))
    #expect(cache.value(for: key("a")) == nil)
    #expect(cache.value(for: key("c")) != nil)
    cache.store(value(String(repeating: "x", count: 1000)), for: key("d"))
    #expect(cache.value(for: key("c")) == nil)
    #expect(cache.value(for: key("d")) != nil)
}

private final class CountingDictionary: URLProtocol, @unchecked Sendable {
    static let count = Mutex(0)
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let number = Self.count.withLock { $0 += 1; return $0 }
        let data = Data("""
        {"input":"The train leaves at nine.","meta":{"guessLanguage":"eng"},"fanyi":{"type":"en2zh-CHS","tran":"译文\(number)"}}
        """.utf8)
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor
@Test func switchingReusesResultsAndRefreshReplacesThem() async throws {
    let name = UUID().uuidString
    let defaults = UserDefaults(suiteName: name)!
    let directory = FileManager.default.temporaryDirectory.appending(path: name)
    defer {
        defaults.removePersistentDomain(forName: name)
        try? FileManager.default.removeItem(at: directory)
    }
    let store = EngineStore(defaults: defaults, keys: EngineKeys(directory: directory))
    var engine = Engine.presets[0]
    engine.model = "fixture"
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [CountingDictionary.self]
    let model = LookupModel(client: YoudaoClient(configuration: config), engines: store) { _, _ in }
    let text = "The train leaves at nine."
    model.prepareMainWindow(text)
    let key = LookupCache.Key(text: text, scope: .text, engine: engine, source: nil, target: nil)
    try store.save(engine, key: "fixture")
    store.select(nil)
    func translation() -> String? {
        guard case .result(.translation(let value)) = model.content else { return nil }
        return value.translation
    }
    func waitFor(_ expected: String) async throws {
        for _ in 0..<100 {
            if translation() == expected { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("未收到预期译文")
    }
    CountingDictionary.count.withLock { $0 = 0 }
    model.lookUp(text)
    try await waitFor("译文1")
    #expect(model.translationEngines == [nil, engine])
    #expect(store.lookupCache.peek(key) == nil)
    #expect(model.displayedEngineID == nil)
    let revision = store.revision
    model.compareTranslation(using: nil)
    #expect(store.revision == revision)
    store.lookupCache.store(.init(result: .translation(.init(source: text, translation: "模型译文")), detectedSource: "en"), for: key)
    model.compareTranslation(using: engine)
    #expect(model.displayedEngineID == engine.id)
    #expect(store.selected == nil)
    #expect(store.revision == revision)
    #expect(defaults.string(forKey: "selectedEngine") == nil)
    #expect(translation() == "模型译文")
    model.compareTranslation(using: nil)
    #expect(store.selected == nil)
    #expect(store.revision == revision)
    #expect(translation() == "译文1")
    #expect(CountingDictionary.count.withLock { $0 } == 1)
    model.refresh(text)
    try await waitFor("译文2")
    model.selectSource(.english)
    try await waitFor("译文3")
    #expect(model.translationEngines == [nil, engine])
    model.selectSource(nil)
    #expect(translation() == "译文2")
    #expect(CountingDictionary.count.withLock { $0 } == 3)
    try store.save(engine, key: "fixture")
    #expect(store.lookupCache.value(for: key) == nil)
}

@MainActor
@Test func translationTabsUseSavedTextEnginesBeforeCacheAndAfterFailure() async throws {
    let suite = UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    let directory = FileManager.default.temporaryDirectory.appending(path: suite)
    defer {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }
    let store = EngineStore(defaults: defaults, keys: EngineKeys(directory: directory))
    var words = Engine.presets[1]
    words.model = "words"
    words.setScope(.text, enabled: false)
    try store.save(words, key: "fixture")
    var text = Engine.presets[0]
    text.model = "text"
    text.setScope(.word, enabled: false)
    try store.save(text, key: "fixture")
    // 模拟凭据已被清除，不向在线模型发送请求。
    try store.keys.remove(text.id)
    let model = LookupModel(client: YoudaoClient(), engines: store) { _, _ in }
    #expect(model.translationEngines.isEmpty)
    model.prepareMainWindow("")
    #expect(model.translationEngines == [nil, text])
    model.compareTranslation(using: words)
    #expect(store.selected == text)
    let query = "We packed light and set out before dawn."
    model.lookUp(query)
    #expect(model.translationEngines == [nil, text])
    #expect(model.displayedEngineID == text.id)
    for _ in 0..<100 where !model.failedAI { try await Task.sleep(for: .milliseconds(10)) }
    #expect(model.failedAI)
    #expect(model.translationEngines == [nil, text])
    model.selectTarget(.italian)
    model.compareTranslation(using: nil)
    #expect(store.selected == text)
    #expect(model.displayedEngineID == text.id)
    model.selectTarget(nil)
    model.compareTranslation(using: nil)
    #expect(model.usesYoudao)
    #expect(store.selected == text)
    model.cancel()
    model.lookUp("light")
    #expect(model.translationEngines.isEmpty)
    #expect(model.displayedEngineID == text.id)
    model.cancel()
}

@MainActor
@Test func comparisonIsLocalToOnePassageAndKeepsTheDefaultEngine() throws {
    let suite = UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    let directory = FileManager.default.temporaryDirectory.appending(path: suite)
    defer {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }
    let store = EngineStore(defaults: defaults, keys: EngineKeys(directory: directory))
    let other = Engine(name: "对照", base: "https://example.com/v1", model: "fixture")
    try store.save(other, key: "fixture")
    var primary = Engine.presets[0]
    primary.model = "default"
    primary.setScope(.word, enabled: false)
    try store.save(primary, key: "fixture")
    let revision = store.revision
    let model = LookupModel(client: YoudaoClient(), engines: store) { _, _ in }
    defer { model.cancel() }
    let text = "The train leaves at nine."
    let next = "Please bring your ticket."
    func cache(_ text: String, _ engine: Engine?, target: PassageLanguage? = nil) {
        let key = LookupCache.Key(text: text, scope: .text, engine: engine, source: nil, target: target)
        let result = TextTranslation(source: text, translation: engine?.name ?? "有道")
        store.lookupCache.store(.init(result: .translation(result), detectedSource: "en"), for: key)
    }
    cache(text, other)
    cache(text, other, target: .french)
    cache(text, nil, target: .french)
    cache(next, primary, target: .french)
    cache(next, other, target: .french)
    model.prepareMainWindow("")
    model.compareTranslation(using: other)
    model.editMainWindowQuery("T") { false }
    model.editMainWindowQuery("The") { false }
    model.editMainWindowQuery(text) { false }
    #expect(model.displayedEngineID == other.id)
    #expect(model.resultQuery == text)
    model.selectTarget(.french)
    #expect(model.displayedEngineID == other.id)
    #expect(model.resultQuery == text)
    model.compareTranslation(using: nil)
    #expect(model.usesYoudao)
    #expect(model.resultQuery == text)
    #expect(store.engine(for: .text) == primary)
    #expect(store.engine(for: .word) == nil)
    #expect(store.revision == revision)
    #expect(EngineStore(defaults: defaults, keys: store.keys).selected == primary)

    model.editMainWindowQuery(next) { false }
    #expect(model.displayedEngineID == primary.id)
    #expect(model.resultQuery == next)
    model.compareTranslation(using: other)
    model.editMainWindowQuery("") { false }
    #expect(model.displayedEngineID == primary.id)
    model.lookUp(next)
    model.compareTranslation(using: other)
    try store.remove(other)
    model.discardRemovedPreview()
    #expect(model.displayedEngineID == primary.id)
    #expect(model.resultQuery == nil)
    #expect(store.revision == revision)
}
