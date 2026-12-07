import SwiftUI

struct EngineSettings: View {
    let editor: EngineEditor

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                ScrollView {
                    VStack(spacing: 3) {
                        section("内置")
                        row(nil)
                        ForEach(editor.choices.filter { $0.preset != nil }) { row($0) }
                        if !editor.custom.isEmpty {
                            section("自定义").padding(.top, 12)
                            ForEach(editor.custom) { row($0) }
                        }
                    }
                }
                Button { editor.add() } label: { Label("添加引擎", systemImage: "plus") }
                    .buttonStyle(.borderless).padding(8)
            }
            .padding(12).frame(width: 176).background(.regularMaterial)
            Divider()
            if let draft = editor.current {
                EngineForm(draft: draft, remove: { editor.remove(draft) }).id(draft.engine.id)
            } else {
                VStack(spacing: 18) {
                    TablerIcon.vocabulary.sized(44).foregroundStyle(AppTheme.accent)
                    Text("有道词典").font(.title2.bold())
                    Text("内置查词与翻译，无需配置。").foregroundStyle(.secondary)
                    Button(editor.store.selected == nil ? "正在使用" : "使用有道词典") { editor.store.select(nil) }
                        .buttonStyle(.borderedProminent).disabled(editor.store.selected == nil)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .tint(AppTheme.accent)
    }

    private func section(_ title: String) -> some View {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).padding(.vertical, 5)
    }

    private func row(_ engine: Engine?) -> some View {
        let active = editor.current?.engine.id == engine?.id
        return Button { editor.select(engine) } label: {
            HStack {
                EngineIcon(engine: engine, selected: active)
                Text(engine?.name ?? "有道词典").lineLimit(1)
                Spacer()
                if editor.store.selected?.id == engine?.id {
                    TablerIcon.checked.sized(16).foregroundStyle(active ? Color.white : AppTheme.accent)
                }
            }
            .padding(9)
            .foregroundStyle(active ? Color.white : .primary)
            .background(active ? AppTheme.accent : .clear, in: .rect(cornerRadius: 9))
            .contentShape(.rect)
        }.buttonStyle(.plain)
    }
}

private struct EngineForm: View {
    @Bindable var draft: EngineDraft
    let remove: () -> Void
    @State private var reveal = false
    @State private var passage = false
    @State private var deleting = false
    @State private var resetting = false
    @State private var resettingEngine = false

    private var key: Binding<String> {
        Binding(get: { draft.key }, set: { draft.changeKey($0) })
    }

    private var prompt: Binding<String> {
        passage ? $draft.engine.passagePrompt : $draft.engine.wordPrompt
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Text(draft.engine.name).font(.title2.bold()).lineLimit(1)
                        Spacer()
                        HStack(spacing: 16) {
                            if draft.engine.preset != nil {
                                Button("恢复默认配置") { resettingEngine = true }
                                    .disabled(!draft.canRestorePreset || draft.busy || draft.keyReadFailed)
                            } else {
                                Button(role: .destructive) {
                                    if draft.requiresRemovalConfirmation { deleting = true }
                                    else { remove() }
                                } label: {
                                    Text("移除配置").foregroundStyle(AppTheme.danger)
                                }
                                .tint(AppTheme.danger)
                            }
                        }
                        .buttonStyle(.borderless)
                    }
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                        GridRow { Text("名称"); TextField("引擎名称", text: $draft.engine.name) }
                        GridRow {
                            Text("使用范围")
                            HStack(spacing: 18) {
                                ForEach(LookupScope.allCases, id: \.self) { scope in
                                    Toggle(scope.title, isOn: Binding(
                                        get: { draft.engine.includes(scope) },
                                        set: { draft.engine.setScope(scope, enabled: $0) }
                                    ))
                                    .toggleStyle(.checkbox)
                                    .controlSize(.regular)
                                }
                                Text("未勾选的使用有道")
                                    .font(.caption).foregroundStyle(AppTheme.muted)
                            }
                        }
                        // 旧版允许修改预设协议，保留这些配置的编辑入口。
                        if draft.engine.preset?.api != draft.engine.api {
                            GridRow {
                                Text("接口协议")
                                Picker("", selection: $draft.engine.api) {
                                    ForEach(EngineProtocol.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                                }.labelsHidden().pickerStyle(.segmented)
                                    .onChange(of: draft.engine.api) { draft.credentialsChanged() }
                            }
                        }
                        GridRow {
                            Text("API 地址")
                            HStack {
                                TextField("https://example.com/v1", text: Binding(get: { draft.engine.base }, set: { draft.changeAddress($0) }))
                                    .help("填写基础地址，程序会自动追加 chat/completions 或 messages")
                                if let preset = draft.engine.preset, draft.engine.base != preset.base {
                                    Button("恢复地址") {
                                        reveal = false
                                        draft.restoreAddress()
                                    }
                                    .buttonStyle(.borderless)
                                    .controlSize(.regular)
                                    .help("恢复为 \(preset.base)\n切换地址会清空当前密钥输入，保留模型和提示词。")
                                }
                            }
                        }
                        GridRow {
                            Text("API Key")
                            HStack {
                                if reveal { TextField("密钥", text: key) }
                                else { SecureField("保存在本机", text: key) }
                                Button { reveal.toggle() } label: { Image(systemName: reveal ? "eye.slash" : "eye") }
                                    .buttonStyle(.borderless).help(reveal ? "隐藏密钥" : "显示密钥")
                            }
                        }
                        GridRow {
                            Text("模型").gridCellAnchor(.topLeading).padding(.top, 6)
                            ModelPicker(draft: draft)
                        }
                    }
                    .textFieldStyle(.roundedBorder).controlSize(.large)
                    .disabled(draft.busy)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("提示词").font(.headline)
                            Spacer()
                            Button("恢复默认") { resetting = true }.buttonStyle(.borderless)
                        }
                        Picker("提示词类型", selection: $passage) {
                            Text("单词释义").tag(false)
                            Text("文本翻译").tag(true)
                        }.labelsHidden().pickerStyle(.segmented)
                        TextEditor(text: prompt).id(passage)
                            .font(.body).lineSpacing(4).scrollContentBackground(.hidden)
                            .padding(9).frame(minHeight: 120)
                            .background(AppTheme.field, in: .rect(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(AppTheme.border))
                        Text("只需描述翻译偏好，轻词会自动补充排版和逐句对照要求。")
                    }
                }
                .font(.body)
                .padding(24)
            }
            HStack(spacing: 12) {
                if !draft.message.isEmpty {
                    let color = draft.success ? AppTheme.success : ((draft.busy || draft.loadingModels) ? AppTheme.muted : AppTheme.warning)
                    HStack(spacing: 5) {
                        if draft.success { TablerIcon.checked.sized(15) }
                        Text(draft.message).font(.callout).fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(color)
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(color.opacity(0.10), in: .rect(cornerRadius: 9))
                }
                Spacer()
                Button("测试连接") { draft.testConnection() }
                    .help("发送一条简短的测试请求，可能产生少量费用")
                Button("保存并启用") { draft.save() }
                    .buttonStyle(.borderedProminent).keyboardShortcut("s")
                    .disabled(draft.engine.scopes?.isEmpty == true)
            }
            .disabled(draft.busy || draft.keyReadFailed)
            .controlSize(.large).padding(.horizontal, 22).padding(.vertical, 14)
        }
        .onChange(of: draft.engine) { _, _ in if !draft.busy && draft.success { draft.message = "" } }
        .onChange(of: draft.key) { _, _ in if !draft.busy && draft.success { draft.message = "" } }
        .alert("移除此引擎的配置和密钥？", isPresented: $deleting) {
            Button("取消", role: .cancel) {}
            Button("移除", role: .destructive) { remove() }
        }
        .alert("恢复 \(draft.engine.preset?.name ?? "") 的默认配置？", isPresented: $resettingEngine) {
            Button("取消", role: .cancel) {}
            Button("恢复默认配置") {
                reveal = false
                draft.restorePreset()
            }
        } message: {
            Text("名称、协议、使用范围和两组提示词将恢复默认，地址将恢复为 \(draft.engine.preset?.base ?? "")。密钥和模型输入会清空。重新保存前，已保存的配置和密钥不受影响。")
        }
        .alert("恢复当前提示词的默认内容？", isPresented: $resetting) {
            Button("取消", role: .cancel) {}
            Button("恢复默认") { prompt.wrappedValue = passage ? Engine.passageDefault : Engine.wordDefault }
        }
    }
}
