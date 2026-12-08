import Foundation
import Observation

enum EngineProtocol: String, Codable, CaseIterable {
    case openAI = "OpenAI 兼容"
    case anthropic = "Anthropic Messages"
}

struct EngineError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum LookupScope: String, Codable, CaseIterable, Sendable {
    case word, text

    init(query: String, candidate: Bool) {
        self = candidate || LookupIntent(query) == .word ? .word : .text
    }

    var title: String { self == .word ? "单词" : "文本" }
}

struct Engine: Codable, Identifiable, Equatable, Sendable {
    static let wordDefault = "你是中英双语词典。提供准确、简洁的常用释义、词性、常用搭配和三个自然的双语例句。英文词条提供英美音标。中文词条提供带调拼音、英文译词和简短中文说明。不确定的音标不要编造。"
    static let passageDefault = "你是专业翻译。按指定目标语言翻译。结合上下文，自然准确地表达，保留代码、变量名、配置项、URL、产品名称、专业术语和段落结构。不添加解释。"
    var id = UUID().uuidString
    var name = "自定义 API"
    var api = EngineProtocol.openAI
    var base = ""
    var model = ""
    var wordPrompt = wordDefault
    var passagePrompt = passageDefault

    private(set) var scopes: Set<LookupScope>? = nil

    func includes(_ scope: LookupScope) -> Bool { scopes?.contains(scope) ?? true }

    mutating func setScope(_ scope: LookupScope, enabled: Bool) {
        var next = scopes ?? Set(LookupScope.allCases)
        if enabled { next.insert(scope) } else { next.remove(scope) }
        scopes = next.count == LookupScope.allCases.count ? nil : next
    }

    static let presets = [
        Engine(id: "openai", name: "OpenAI", base: "https://api.openai.com/v1"),
        Engine(id: "anthropic", name: "Claude", api: .anthropic, base: "https://api.anthropic.com/v1"),
        Engine(id: "deepseek", name: "DeepSeek", base: "https://api.deepseek.com/v1"),
    ]

    var preset: Engine? { Self.presets.first { $0.id == id } }

    func endpoint(_ path: String) throws -> URL {
        guard let url = URL(string: base), let host = url.host?.lowercased(),
              !host.isEmpty, url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.scheme == "https" || (url.scheme == "http" && ["localhost", "127.0.0.1", "[::1]"].contains(host))
        else { throw EngineError("请填写 HTTPS 基础地址。本机服务也可用 HTTP。") }
        return url.appendingPathComponent(path)
    }

    func validateForSave(key: String) throws {
        guard scopes?.isEmpty != true else { throw EngineError("请至少选择一种使用范围") }
        try validate()
        if let preset, try endpoint("models").host == preset.endpoint("models").host, key.trimmed.isEmpty {
            throw EngineError("请填写 API Key 后再启用")
        }
    }

    func validate() throws {
        _ = try endpoint("models")
        guard !name.isEmpty, !model.isEmpty, !wordPrompt.trimmed.isEmpty, !passagePrompt.trimmed.isEmpty else {
            throw EngineError("请填写名称、模型和两组提示词")
        }
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

@MainActor @Observable
final class EngineStore {
    static let shared = EngineStore()
    private let defaults: UserDefaults
    let keys: EngineKeys
    let lookupCache = LookupCache()
    private(set) var saved: [Engine]
    private(set) var selected: Engine?
    // 更新同一配置的密钥也要重新查询。删除配置时只清空结果，避免把旧草稿发送给其他服务。
    private(set) var revision = 0
    private(set) var refreshDraft = false
    var choices: [Engine] {
        Engine.presets.map { preset in saved.first { $0.id == preset.id } ?? preset }
            + saved.filter { item in !Engine.presets.contains { $0.id == item.id } }
    }

    // 快速切换只列出保存过的配置，完整预设仍在管理窗口中可见。
    var quickChoices: [Engine] {
        choices.filter { engine in saved.contains { $0.id == engine.id } }
    }

    func engine(for scope: LookupScope) -> Engine? {
        selected?.includes(scope) == true ? selected : nil
    }

    init(defaults: UserDefaults = .standard, keys: EngineKeys = .local) {
        self.keys = keys
        self.defaults = defaults
        let list = (try? JSONDecoder().decode([Engine].self, from: defaults.data(forKey: "engines") ?? Data())) ?? []
        saved = list
        selected = list.first { $0.id == defaults.string(forKey: "selectedEngine") }
    }

    func select(_ engine: Engine?, refresh: Bool = true) {
        selected = engine
        refreshDraft = refresh
        revision += 1
        defaults.set(engine?.id, forKey: "selectedEngine")
    }

    func save(_ engine: Engine, key: String) throws {
        try engine.validateForSave(key: key)
        guard engine.name != "有道词典", !choices.contains(where: { $0.name == engine.name && $0.id != engine.id }) else {
            throw EngineError("名称已使用，请换一个名称")
        }
        var next = saved
        if let index = next.firstIndex(where: { $0.id == engine.id }) { next[index] = engine }
        else { next.append(engine) }
        let data = try JSONEncoder().encode(next)
        try keys.write(key, for: engine)
        lookupCache.remove(engineID: engine.id)
        persist(next, data: data)
        select(engine)
    }

    func remove(_ engine: Engine) throws {
        guard engine.preset == nil else { throw EngineError("内置引擎不能移除") }
        let next = saved.filter { $0.id != engine.id }
        let data = try JSONEncoder().encode(next)
        try keys.remove(engine.id)
        lookupCache.remove(engineID: engine.id)
        persist(next, data: data)
        if selected?.id == engine.id { select(nil, refresh: false) }
    }

    private func persist(_ list: [Engine], data: Data) {
        defaults.set(data, forKey: "engines")
        saved = list
    }
}
