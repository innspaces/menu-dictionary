import Foundation
import Observation

/// 管理单次弹层会话的输入、候选选中状态和查询请求。
@MainActor
@Observable
final class LookupModel {
    enum Request: Equatable {
        case suggestions(String)
        case lookup(String, openIfTranslated: Bool, candidate: Bool = false)
    }

    enum Content {
        case menu
        case idle
        case translating(String)
        case suggestions([Suggestion])
        case result(LookupResult)
        case empty(String)
        case failed(Request, String)

        var suggestions: [Suggestion]? {
            if case .suggestions(let entries) = self { return entries }
            return nil
        }
    }

    let engines: EngineStore
    private(set) var resultRevision = 0
    private(set) var failedAI = false
    private(set) var usedYoudaoFallback = false
    private var resultEngine: Engine?
    private var isMainWindow = false
    private var explicitPassage = false
    private(set) var sourceOverride: PassageLanguage?
    private(set) var target: PassageLanguage?
    private(set) var detectedSource: String?
    private(set) var query: String {
        didSet {
            if oldValue != query {
                explicitPassage = false
                detectedSource = isMainWindow ? PassageLanguage.detect(query) : nil
            }
        }
    }

    private(set) var resultQuery: String?
    private(set) var content: Content = .menu
    private(set) var selectedIndex: Int?
    @ObservationIgnored private let onOpenPassage: (LookupModel, String) -> Void
    @ObservationIgnored private let client: YoudaoClient
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var fetching: Request?

    init(client: YoudaoClient, initialQuery: String = "", engines: EngineStore = .shared, onOpenPassage: @escaping (LookupModel, String) -> Void) {
        self.engines = engines
        query = initialQuery
        self.onOpenPassage = onOpenPassage
        self.client = client
    }

    var direction: PassageDirection { PassageDirection(source: sourceOverride?.rawValue ?? detectedSource, target: target) }
    var usesYoudao: Bool { usedYoudaoFallback || engines.engine(for: .text) == nil }

    /// 主窗口明确指定译文语言后，短语也按文本翻译，菜单栏候选仍按词条查询。
    private func scopeFor(_ text: String, candidate: Bool = false) -> LookupScope {
        if isMainWindow && !candidate {
            if sourceOverride != nil { return .text }
            let sentence = text.last.map { "。！？!?".contains($0) } == true
            let phrase = text.contains(where: \.isWhitespace)
            let selectedLanguage = target != nil
            if explicitPassage || sentence || (phrase && (selectedLanguage || !["en", "zh"].contains(detectedSource ?? "en"))) {
                return .text
            }
        }
        return LookupScope(query: text, candidate: candidate)
    }

    func selectSource(_ language: PassageLanguage?) {
        guard sourceOverride != language else { return }
        sourceOverride = language
        explicitPassage = false
        engineChanged(query)
    }

    func selectTarget(_ language: PassageLanguage?) {
        guard target != language else { return }
        target = language
        refreshDirection()
    }

    private func refreshDirection() {
        if case .result(.translation) = content { explicitPassage = true }
        engineChanged(query)
    }

    func prepareMainWindow(_ text: String) {
        isMainWindow = true
        detectedSource = PassageLanguage.detect(text)
        if case .result(.translation) = content, resultEngine == nil, !usedYoudaoFallback,
           !["en", "zh"].contains(detectedSource ?? "en") {
            explicitPassage = true
            resultQuery = nil
        } else if resultQuery == text, case .result(let result) = content {
            // 弹层已完成查询时，主窗口接手的第一份结果也应能在切换引擎后复用。
            let key = cacheKey(text, scope: scopeFor(text), engine: resultEngine)
            engines.lookupCache.store(.init(result: result, detectedSource: detectedSource), for: key)
        }
    }

    private func cacheKey(_ text: String, scope: LookupScope, engine: Engine?) -> LookupCache.Key {
        .init(text: text, scope: scope, engine: engine,
              source: scope == .text ? sourceOverride : nil, target: scope == .text ? target : nil)
    }

    var showsMenu: Bool {
        if case .menu = content { return true }
        return false
    }

    /// 保留输入，仅清除结果、选中项和正在进行的查询。
    func showMenu() {
        cancel()
        selectedIndex = nil
        content = .menu
    }

    /// 等待首次返回时保留当前窗口高度，避免先缩成输入框再展开。
    var hasDisplayContent: Bool {
        if showsMenu { return false }
        if case .idle = content { return false }
        return true
    }

    /// 根据用户输入刷新联想，结果返回后再替换当前内容。
    func updateQuery(_ value: String) {
        // 原生编辑器在恢复选区时也会回写相同文本，此时仍停留在菜单。
        guard query != value else { return }
        query = value
        if value.isEmpty {
            showMenu()
            return
        }
        if showsMenu { content = .idle }
        if case .translating = content { content = .idle }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        // 长文本只在用户提交时查询，避免把整段文字反复发送给联想接口。
        guard !trimmed.isEmpty, trimmed.count <= 48, !trimmed.contains(where: \.isNewline) else {
            cancel()
            selectedIndex = nil
            content = .idle
            return
        }
        load(.suggestions(trimmed))
    }

    /// 主窗口停笔后查词或翻译，AI 模式延长等待以减少重复计费。组字仍在进行时继续等待，清空则立即取消。
    func editMainWindowQuery(_ text: String, isComposing: @escaping @MainActor () -> Bool) {
        guard query != text else { return }
        query = text
        guard !text.isEmpty else {
            content = .idle
            resultQuery = nil
            cancel()
            return
        }
        if case .result = content {
            if resultQuery == text, resultEngine == engines.engine(for: scopeFor(text)) {
                cancel()
                return
            }
        } else {
            content = .idle
        }
        load(.lookup(text, openIfTranslated: false), afterTyping: isComposing)
    }

    /// 移动候选高亮位置，仅在当前候选可操作时接管方向键。
    func moveSelection(by offset: Int) -> Bool {
        guard task == nil, case .suggestions(let entries) = content, !entries.isEmpty else { return false }
        if let selectedIndex {
            let next = (selectedIndex + offset) % entries.count
            self.selectedIndex = next >= 0 ? next : next + entries.count
        } else {
            selectedIndex = offset > 0 ? 0 : entries.count - 1
        }
        return true
    }

    /// 方向键选中的词条始终留在弹层。提交原文时按词、句段或实际结果路由。
    func submit() {
        if task == nil, case .suggestions(let entries) = content, let selectedIndex {
            open(entries[selectedIndex])
            return
        }
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        switch LookupIntent(text) {
        case .word:
            lookUp(text)
        case .passage:
            onOpenPassage(self, text)
        case .resolveFromResult:
            lookUp(text, openIfTranslated: true)
        }
    }

    /// 在面板中预览鼠标选中的候选。
    func open(_ suggestion: Suggestion) {
        guard task == nil else { return }
        lookUp(suggestion.entry, candidate: true)
    }

    /// 提交词条或文本。将已有预览带入独立窗口时直接沿用结果。
    func lookUp(_ text: String, openIfTranslated: Bool = false, candidate: Bool = false) {
        if resultQuery == text, query == text, task == nil, case .result(let result) = content,
           resultEngine == engines.engine(for: scopeFor(text, candidate: candidate)) {
            if openIfTranslated, case .translation = result { onOpenPassage(self, text) }
            return
        }
        query = text
        // 词条到达前保留候选画面，避免输入框下方先出现一帧空白。
        if content.suggestions == nil { content = .idle }
        load(.lookup(text, openIfTranslated: openIfTranslated, candidate: candidate))
    }

    /// 用户主动查询时跳过当前结果和缓存，成功后替换旧值。
    func refresh(_ text: String) {
        guard !text.isEmpty else { return }
        query = text
        load(.lookup(text, openIfTranslated: false), force: true)
    }

    func engineChanged(_ text: String) {
        cancel()
        content = .idle
        resultQuery = nil
        if !text.isEmpty { lookUp(text) }
    }

    func retryWithYoudao() {
        guard failedAI, case .failed(let request, _) = content else { return }
        load(request, useYoudao: true)
    }

    func sentenceTranslation(_ text: String, reverse: Bool) async throws -> String? {
        guard resultEngine == nil else { return nil }
        return try await client.sentenceTranslation(for: text, direction: direction, reverse: reverse)
    }

    /// 按出错前的查询方式重试。
    func retry() {
        guard task == nil, case .failed(let request, _) = content else { return }
        load(request, force: true)
    }

    /// 弹层关闭或查询替换时取消在途请求。
    func cancel() {
        task?.cancel()
        task = nil
        fetching = nil
    }

    /// 统一管理防抖、取消和结果发布，避免旧响应覆盖较新的输入。
    private func load(_ request: Request, useYoudao: Bool = false, force: Bool = false, afterTyping isComposing: (@MainActor () -> Bool)? = nil) {
        guard force || fetching != request else { return }
        cancel()
        failedAI = false
        usedYoudaoFallback = false
        if case .lookup(let text, _, _) = request, case .suggestions(let entries) = content {
            selectedIndex = entries.firstIndex { $0.entry == text }
        } else {
            selectedIndex = nil
        }

        // 查询、输入防抖和结果缓存使用同一分流规则。候选词即使包含空格也按单词查。
        let scope: LookupScope?
        if case .lookup(let query, _, let candidate) = request {
            scope = scopeFor(query, candidate: candidate)
        } else {
            scope = nil
        }
        let engine = useYoudao ? nil : scope.flatMap { engines.engine(for: $0) }
        let mainWindow = isMainWindow
        let selectedSource = sourceOverride
        let selectedTarget = target
        let cacheKey: LookupCache.Key?
        if let scope, mainWindow || scope == .word, case .lookup(let text, _, _) = request {
            cacheKey = self.cacheKey(text, scope: scope, engine: engine)
        } else {
            cacheKey = nil
        }
        if !force, let cacheKey, let hit = engines.lookupCache.value(for: cacheKey) {
            detectedSource = hit.detectedSource
            resultEngine = engine
            usedYoudaoFallback = useYoudao
            finish(with: .result(hit.result), request: request)
            return
        }
        let revision = engines.revision
        let keys = engines.keys
        task = Task { [weak self, client] in
            do {
                if let isComposing {
                    repeat {
                        try await Task.sleep(for: .milliseconds(engine == nil ? 500 : 950))
                    } while isComposing()
                } else if case .suggestions = request {
                    try await Task.sleep(for: .milliseconds(160))
                }
                try Task.checkCancellation()
                self?.fetching = request
                let result: Content
                switch request {
                case .suggestions(let query):
                    let entries = try await client.suggestions(for: query)
                    let emptyMessage = query.contains(where: \.isWhitespace) ? "按回车查词或翻译" : "没有匹配的候选词"
                    result = entries.isEmpty ? .empty(emptyMessage) : .suggestions(entries)
                case .lookup(let query, _, _):
                    let lookup: LookupResult?
                    if let engine {
                        self?.content = .translating("")
                        guard let key = try keys.read(engine) else {
                            throw EngineError("请在翻译引擎设置中重新填写 API Key 并保存")
                        }
                        try Task.checkCancellation()
                        let translator = AITranslator(transport: AITransport(engine, key: key))
                        if scope == .text {
                            self?.detectedSource = PassageLanguage.detect(query)
                        }
                        lookup = try await translator.lookup(query, word: scope == .word, source: selectedSource, target: self?.direction.target) { [weak self] preview in
                            guard !Task.isCancelled else { return }
                            self?.content = .translating(preview)
                        }
                    } else if mainWindow && scope == .text {
                        let response = try await client.translatePassage(query, source: selectedSource, target: selectedTarget)
                        try Task.checkCancellation()
                        if selectedSource == nil { self?.detectedSource = response.direction.source }
                        lookup = response.result
                    } else {
                        lookup = try await client.lookup(query)
                    }
                    result = lookup.map(Content.result) ?? .empty("没有找到释义或译文")
                }
                try Task.checkCancellation()
                if let self, let cacheKey, case .result(let value) = result, self.engines.revision == revision {
                    self.engines.lookupCache.store(.init(result: value, detectedSource: self.detectedSource), for: cacheKey)
                }
                self?.resultEngine = engine
                self?.usedYoudaoFallback = useYoudao
                self?.finish(with: result, request: request)
                if case .lookup(let text, true, _) = request, case .result(.translation) = result, let self {
                    self.onOpenPassage(self, text)
                }
            } catch {
                guard !Task.isCancelled else { return }
                let message: String
                if engine != nil {
                    self?.failedAI = true
                    message = AITransport.message(error)
                } else if let error = error as? EngineError {
                    message = error.message
                } else if error is DecodingError {
                    message = "暂时无法解析有道返回的数据"
                } else if (error as? URLError)?.code == .badServerResponse {
                    message = "有道服务返回异常"
                } else {
                    message = "暂时无法连接有道"
                }
                self?.finish(with: .failed(request, message), request: request)
            }
        }
    }

    /// 结束请求并一次性提交可见结果，避免请求过程触发布局变化。
    private func finish(with content: Content, request: Request) {
        if case .result(.definition(let entry)) = content {
            if let language = entry.foreignLanguage {
                detectedSource = language.rawValue
            } else if entry.pinyin != nil {
                detectedSource = "zh"
            } else if !entry.pronunciations.isEmpty {
                detectedSource = "en"
            }
        }
        if case .lookup(let query, _, _) = request, case .result = content {
            resultQuery = query
            resultRevision += 1
        } else {
            resultQuery = nil
        }
        task = nil
        fetching = nil
        self.content = content
    }
}
