import SwiftUI

/// 编辑中的内容按引擎隔离，切换侧栏不丢草稿，关闭窗口后释放密钥。
@MainActor @Observable
final class EngineEditor {
    let store = EngineStore.shared
    var drafts: [EngineDraft] = []
    var current: EngineDraft?
    var choices: [Engine] {
        store.choices + drafts.map(\.engine).filter { item in !store.choices.contains { $0.id == item.id } }
    }

    var custom: [Engine] { choices.filter { $0.preset == nil } }

    func add() {
        var engine = Engine()
        var number = 1
        while choices.contains(where: { $0.name == "自定义引擎 \(number)" }) { number += 1 }
        engine.name = "自定义引擎 \(number)"
        select(engine)
    }

    func select(_ engine: Engine?) {
        guard let engine else { current = nil; return }
        if let draft = drafts.first(where: { $0.engine.id == engine.id }) { current = draft; return }
        let draft = EngineDraft(engine)
        draft.loadStoredKey()
        drafts.append(draft)
        current = draft
    }

    func remove(_ draft: EngineDraft) {
        guard draft.engine.preset == nil else { return }
        do {
            if draft.isSaved { try store.remove(draft.engine) }
            draft.cancel()
            drafts.removeAll { $0 === draft }
            current = nil
        } catch { draft.fail(error) }
    }

    func clear() {
        drafts.forEach { $0.cancel() }
        current = nil
        drafts.removeAll()
    }
}

@MainActor @Observable
final class EngineDraft {
    private let initial: Engine
    var engine: Engine
    var isSaved: Bool { EngineStore.shared.saved.contains { $0.id == engine.id } }
    var requiresRemovalConfirmation: Bool { isSaved || engine != initial || !key.isEmpty }
    var key = ""
    var models: [String] = []
    var message = ""
    var success = false
    var busy = false
    private(set) var loadingModels = false
    private(set) var manualRefresh = 0
    var canFetchModels: Bool { !key.trimmed.isEmpty && !loadingModels && !busy }
    private let session: URLSession?
    var keyReadFailed = false
    @ObservationIgnored private var task: Task<Void, Never>?

    init(_ engine: Engine, session: URLSession? = nil) {
        self.session = session
        initial = engine
        self.engine = engine
    }

    func loadStoredKey() {
        if isSaved {
            do { key = try EngineStore.shared.keys.read(engine) ?? "" }
            catch { keyReadFailed = true; fail(error) }
        }
    }

    var canRestorePreset: Bool {
        guard let preset = engine.preset else { return false }
        return engine != preset || !key.isEmpty
    }

    /// 恢复只修改草稿。切换地址时沿用手动编辑的密钥隔离规则。
    func restoreAddress() {
        guard let preset = engine.preset, engine.base != preset.base else { return }
        changeAddress(preset.base)
    }

    func restorePreset() {
        guard let preset = engine.preset else { return }
        cancel()
        engine = preset
        key = ""
        models = []
        success = false
        message = "请填写密钥和模型后保存"
    }

    func changeAddress(_ value: String) {
        guard engine.base != value else { return }
        cancel()
        success = false
        message = key.isEmpty ? "" : "地址已更改，请重新填写密钥"
        key = ""
        models = []
        engine.base = value
    }

    func cancel() {
        task?.cancel()
        task = nil
        busy = false
        loadingModels = false
    }

    func fail(_ error: Error) {
        success = false
        message = AITransport.message(error)
    }

    private func normalize() {
        engine.name = engine.name.trimmed
        engine.base = engine.base.trimmed
        engine.model = engine.model.trimmed
        key = key.trimmed
    }

    func save() {
        cancel()
        normalize()
        do {
            try EngineStore.shared.save(engine, key: key)
            success = true
            message = "已保存并启用"
        } catch { fail(error) }
    }

    func changeKey(_ value: String) {
        let changed = key.trimmed != value.trimmed
        key = value
        if changed { credentialsChanged() }
    }

    func credentialsChanged() {
        cancel()
        models = []
        message = ""
        success = false
        if !key.trimmed.isEmpty, !engine.base.trimmed.isEmpty { fetchModels(automatic: true) }
    }

    /// 自动获取只更新候选，不抢走密钥框焦点，也不替用户选择模型。
    func fetchModels(automatic: Bool = false) {
        guard canFetchModels else { return }
        cancel()
        var configuration = engine
        configuration.base = configuration.base.trimmed
        let transport = AITransport(configuration, key: key.trimmed, session: session)
        task = Task {
            do {
                if automatic { try await Task.sleep(for: .milliseconds(700)) }
                try Task.checkCancellation()
                loadingModels = true
                success = false
                message = "正在获取模型…"
                let names = try await transport.models()
                try Task.checkCancellation()
                models = names
                success = true
                message = "已获取 \(names.count) 个模型"
                if !automatic { manualRefresh += 1 }
            } catch {
                guard !Task.isCancelled else { return }
                fail(error)
            }
            loadingModels = false
        }
    }

    func testConnection() {
        cancel()
        normalize()
        let transport = AITransport(engine, key: key, session: session)
        success = false
        busy = true
        message = "正在测试连接…"
        task = Task {
            do {
                _ = try await transport.complete(system: "Reply only OK.", input: "Hello")
                try Task.checkCancellation()
                message = "连接成功"
                success = true
            } catch {
                guard !Task.isCancelled else { return }
                fail(error)
            }
            busy = false
        }
    }
}
