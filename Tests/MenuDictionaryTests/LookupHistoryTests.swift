import Foundation
import Testing
@testable import MenuDictionary

@MainActor
struct LookupHistoryTests {
    private let suite = "LookupHistoryTests." + UUID().uuidString
    private var defaults: UserDefaults { UserDefaults(suiteName: suite)! }

    @Test func persistsTheFiveMostRecentDistinctWords() {
        defer { defaults.removePersistentDomain(forName: suite) }
        let history = LookupHistory(defaults: defaults)
        for term in ["one", "two", "three", "four", "five", "six", " Two ", "not a word. A paragraph!"] {
            history.record(term)
        }
        #expect(LookupHistory(defaults: defaults).words == ["Two", "six", "five", "four", "three"])
    }

    @Test func historyVisitsDoNotReorderWordsOrStealSuggestionKeys() async throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        let history = LookupHistory(defaults: defaults)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DictionaryFixture.self]
        let model = LookupModel(client: YoudaoClient(configuration: configuration), initialQuery: "draft", history: history) { _, _ in }
        #expect(!model.moveSelection(by: -1))
        for word in ["hydrogen", "molecule"] {
            model.lookUp(word)
            try await ready { model.resultQuery == word }
        }
        #expect(model.moveSelection(by: -1))
        try await ready { model.resultQuery == "hydrogen" }
        #expect(history.words == ["molecule", "hydrogen"])
        #expect(model.moveSelection(by: 1))
        #expect(model.query == "molecule" && model.resultQuery == "molecule")

        model.showMenu()
        #expect(model.moveSelection(by: -1))
        #expect(model.query == "molecule")
        #expect(model.moveSelection(by: -1))
        #expect(model.query == "hydrogen")
        #expect(model.moveSelection(by: -1))
        #expect(model.query == "hydrogen")
        #expect(model.moveSelection(by: 1))
        #expect(model.moveSelection(by: 1))
        #expect(model.showsMenu && model.query == "molecule")

        model.updateQuery("hydr")
        #expect(!model.moveSelection(by: -1))
        try await ready { model.content.suggestions != nil }
        #expect(model.moveSelection(by: -1))
        #expect(model.selectedIndex == 0 && model.query == "hydr")
        model.submit()
        try await ready { model.resultQuery == "hydrogen" }
        #expect(history.words == ["hydrogen", "molecule"])

        model.lookUp("I am here.")
        try await ready { model.resultQuery == "I am here." }
        #expect(!model.moveSelection(by: -1))
        model.lookUp("unknown")
        try await ready { if case .empty = model.content { true } else { false } }
        #expect(history.words == ["hydrogen", "molecule"])
    }

    private func ready(_ test: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(3)
        while !test(), ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(10)) }
        try #require(test())
    }
}

private final class DictionaryFixture: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "q" }?.value ?? ""
        let body: [String: Any]
        if url.path == "/suggest" {
            body = ["result": ["code": 200], "data": ["entries": [["entry": "hydrogen", "explain": "氢"]]]]
        } else if query == "I am here." {
            body = ["input": query, "fanyi": ["input": query, "tran": "我在这里。"]]
        } else if query == "unknown" {
            body = [:]
        } else {
            body = ["input": query, "ec": ["word": ["return-phrase": query, "trs": [["tran": "释义"]]]]]
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: body))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
