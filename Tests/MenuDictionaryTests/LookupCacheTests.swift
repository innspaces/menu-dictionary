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
    store.lookupCache.store(.init(result: .translation(.init(source: text, translation: "模型译文")), detectedSource: "en"), for: key)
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
    store.select(engine)
    model.engineChanged(text)
    #expect(translation() == "模型译文")
    store.select(nil)
    model.engineChanged(text)
    #expect(translation() == "译文1")
    #expect(CountingDictionary.count.withLock { $0 } == 1)
    model.refresh(text)
    try await waitFor("译文2")
    model.selectSource(.english)
    try await waitFor("译文3")
    model.selectSource(nil)
    #expect(translation() == "译文2")
    #expect(CountingDictionary.count.withLock { $0 } == 3)
    try store.save(engine, key: "fixture")
    #expect(store.lookupCache.value(for: key) == nil)
}
