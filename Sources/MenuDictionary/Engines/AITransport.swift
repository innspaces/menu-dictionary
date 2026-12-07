import Foundation

/// 禁止重定向带走密钥或原文。请求不写磁盘缓存，也不共享浏览器会话。
private final class DirectConnection: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct AITransport: Sendable {
    private static let direct: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.timeoutIntervalForResource = 180
        return URLSession(configuration: config, delegate: DirectConnection(), delegateQueue: nil)
    }()
    let engine: Engine
    let key: String
    let session: URLSession

    init(_ engine: Engine, key: String, session: URLSession? = nil) {
        self.engine = engine
        self.key = key
        self.session = session ?? Self.direct
    }

    private func request(_ path: String) throws -> URLRequest {
        var request = URLRequest(url: try engine.endpoint(path))
        switch engine.api {
        case .openAI:
            if !key.isEmpty { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        case .anthropic:
            if !key.isEmpty { request.setValue(key, forHTTPHeaderField: "x-api-key") }
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        }
        return request
    }

    private func check(_ response: URLResponse) throws {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200...299: return
        case 401, 403: throw EngineError("鉴权失败，请检查 API Key 和模型权限（\(status)）")
        case 402: throw EngineError("账户余额不足")
        case 404: throw EngineError("找不到接口或模型，请检查基础地址和模型名称")
        case 429: throw EngineError("请求受限，请检查额度或稍后重试")
        case 400, 422: throw EngineError("请求被拒绝，请检查模型、协议和输入长度（\(status)）")
        default: throw EngineError("引擎请求失败（HTTP \(status)）")
        }
    }

    func models() async throws -> [String] {
        guard !key.trimmed.isEmpty else { throw EngineError("请先填写 API Key") }
        struct List: Decodable {
            struct Item: Decodable { let id: String }
            let data: [Item]
        }
        let (data, response) = try await session.data(for: request("models"))
        try check(response)
        let names = try JSONDecoder().decode(List.self, from: data).data.map(\.id).sorted()
        guard !names.isEmpty else { throw EngineError("列表为空，可手动填写模型名称") }
        return names
    }

    func complete(system: String, input: String, onDelta: @Sendable (String) async -> Void = { _ in }) async throws -> String {
        try engine.validate()
        let claude = engine.api == .anthropic
        var request = try request(claude ? "messages" : "chat/completions")
        var messages = [["role": "user", "content": input]]
        var body: [String: Any] = ["model": engine.model, "stream": true]
        if claude {
            body["system"] = system
            body["max_tokens"] = 4096
        } else {
            messages.insert(["role": "system", "content": system], at: 0)
        }
        body["messages"] = messages
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (bytes, response) = try await session.bytes(for: request)
        try check(response)
        var stream = AIStream()
        var plain = ""
        var events = response.mimeType == "text/event-stream"
        for try await line in bytes.lines {
            try Task.checkCancellation()
            if line.hasPrefix("data:") {
                events = true
                let delta = try stream.consume(String(line.dropFirst(5)).trimmed)
                if !delta.isEmpty { await onDelta(delta) }
                if stream.done { break }
            } else if !events {
                plain += line
            }
        }
        if !events { _ = try stream.consume(plain, single: true) }
        guard stream.done, !stream.output.trimmed.isEmpty else {
            throw EngineError("引擎返回为空或传输中断，请重试")
        }
        return stream.output
    }

    static func message(_ error: Error) -> String {
        if error is DecodingError { return "返回格式不符合预期，请检查协议和模型，或恢复默认提示词" }
        if let error = error as? EngineError { return error.message }
        if let error = error as? URLError { return "无法连接引擎（\(error.errorCode)），请检查地址和网络" }
        return "翻译请求失败，请检查引擎配置"
    }
}

struct AIStream {
    private(set) var done = false
    private(set) var output = ""

    mutating func consume(_ payload: String, single: Bool = false) throws -> String {
        if payload == "[DONE]" { done = true; return "" }
        guard let json = try JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any],
              json["error"] == nil else { throw EngineError("引擎返回错误，请检查配置或额度") }
        let choice = (json["choices"] as? [[String: Any]])?.first
        let delta = json["delta"] as? [String: Any]
        let reason = choice?["finish_reason"] as? String ?? delta?["stop_reason"] as? String ?? json["stop_reason"] as? String
        if let reason, !["stop", "end_turn", "stop_sequence"].contains(reason) {
            throw EngineError("模型未完成输出，请缩短原文或更换模型")
        }
        let message = (choice?["delta"] ?? choice?["message"]) as? [String: Any]
        let blocks = json["content"] as? [[String: Any]]
        let text = message?["content"] as? String ?? delta?["text"] as? String
            ?? blocks?.compactMap { $0["text"] as? String }.joined() ?? ""
        output += text
        done = single || reason != nil || json["type"] as? String == "message_stop"
        return text
    }
}
