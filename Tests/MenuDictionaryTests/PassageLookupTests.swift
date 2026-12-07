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
        switch query {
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
