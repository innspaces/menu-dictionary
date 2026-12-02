import Foundation
import Testing
@testable import MenuDictionary

/// 模拟同一次查询在简明接口串词、在完整词典中命中的情况。
private final class EnglishFixture: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "q" }?.value
        let text: String
        if url.path == "/jsonapi_s", query == "note" {
            text = #"{"input":"occupational pension","ec":{"word":[{"return-phrase":{"l":{"i":"occupational pension"}},"trs":[{"tr":[{"l":{"i":["职业养老金"]}}]}]}]}}"#
        } else if url.path == "/jsonapi_s" {
            text = #"{"input":"wrong","ec":{"word":{"return-phrase":"wrong","trs":[{"tran":"错误的"}]}}}"#
        } else {
            text = #"{"input":"note","ec":{"word":[{"return-phrase":{"l":{"i":"note"}},"ukphone":"nəʊt","ukspeech":"note&type=1","usphone":"noʊt","usspeech":"note&type=2","trs":[{"tr":[{"l":{"i":["n. 笔记，便条"]}}]},{"tr":[{"l":{"i":["v. 注意"]}}]}]}]},"blng_sents_part":{"sentence-pair":[{"sentence":"Take a note.","sentence-translation":"记笔记。"}]}}"#
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@Test func englishLookupRecoversCorrectEntryAndRejectsMismatchedFallback() async throws {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [EnglishFixture.self]
    let client = YoudaoClient(configuration: config)
    guard case .definition(let word) = try await client.lookup("note") else {
        Issue.record("缺少完整词条"); return
    }
    #expect(word.word == "note")
    #expect(word.senses.count == 2)
    #expect(word.senses.first?.translation.contains("笔记") == true)
    #expect(word.pronunciations.compactMap(\.audioURL).count == 2)
    #expect(word.examples.first?.sentence == "Take a note.")
    #expect(try await client.lookup("unrelated") == nil)
}
