import SwiftUI

enum ModelFilter {
    static func matches(_ names: [String], query: String) -> [String] {
        let terms = query.split(whereSeparator: \.isWhitespace)
        guard !terms.isEmpty else { return names }
        return names.filter { name in terms.allSatisfy { name.localizedCaseInsensitiveContains(String($0)) } }
    }
}

/// 输入值始终可以直接保存。只有明确选择候选时才覆盖手填的部署名。
struct ModelPicker: View {
    @Bindable var draft: EngineDraft
    @FocusState private var focused: Bool
    @State private var inputWidth: CGFloat = 0
    @State private var expanded = false
    @State private var filtering = false
    @State private var highlighted: Int?
    @State private var keyboardNavigation = false

    private var matches: [String] {
        ModelFilter.matches(draft.models, query: filtering ? draft.engine.model : "")
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                TextField("输入模型名称或搜索列表", text: Binding(
                    get: { draft.engine.model },
                    set: { value in
                        guard value != draft.engine.model else { return }
                        draft.engine.model = value
                        show(filter: true)
                    }
                ))
                .textFieldStyle(.plain)
                .focused($focused)
                .accessibilityIdentifier("engine.model")
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { inputWidth = $0 }
                .onKeyPress(.downArrow) { move(1) }
                .onKeyPress(.upArrow) { move(-1) }
                .onKeyPress(.escape) {
                    guard expanded else { return .ignored }
                    expanded = false
                    return .handled
                }
                .onSubmit {
                    if expanded, let highlighted, matches.indices.contains(highlighted) {
                        select(matches[highlighted])
                    }
                    expanded = false
                }
                Button { draft.fetchModels() } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 24, height: 24)
                }
                .disabled(!draft.canFetchModels)
                .help(draft.key.trimmed.isEmpty ? "填写 API Key 后自动获取模型" : "刷新模型列表")
                .accessibilityLabel("获取模型列表")
                Button {
                    if expanded { expanded = false }
                    else if draft.models.isEmpty { draft.fetchModels() }
                    else { show(filter: false) }
                } label: {
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").frame(width: 24, height: 24)
                }
                .disabled(draft.models.isEmpty && !draft.canFetchModels)
                .accessibilityLabel("展开或收起模型列表")
            }
            .buttonStyle(.plain)
            .padding(.leading, 10).padding(.trailing, 4)
            .frame(minHeight: 30)
            .background(AppTheme.field, in: .rect(cornerRadius: 9))
            .overlay {
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(focused ? AppTheme.accent : AppTheme.border, lineWidth: focused ? 1.5 : 1)
                    .allowsHitTesting(false)
            }
            .background {
                let names = expanded ? matches : []
                ModelDropdown(
                    rows: names.count,
                    inputWidth: inputWidth,
                    content: expanded && !draft.models.isEmpty ? AnyView(options(names)) : nil,
                    open: { if !expanded { show(filter: !draft.engine.model.isEmpty && !draft.models.contains(draft.engine.model)) } },
                    close: { expanded = false },
                    key: handleKey
                )
            }
        }
        .onChange(of: focused) { _, value in
            if !value { expanded = false; filtering = false }
            else if !expanded { show(filter: !draft.engine.model.isEmpty && !draft.models.contains(draft.engine.model)) }
        }
        .onChange(of: draft.models) { _, names in
            highlighted = nil
            expanded = focused && !names.isEmpty
        }
        .onChange(of: draft.manualRefresh) {
            show(filter: !draft.engine.model.isEmpty && !draft.models.contains(draft.engine.model))
        }
    }

    private func show(filter: Bool) {
        filtering = filter
        highlighted = nil
        focused = true
        expanded = !draft.models.isEmpty
    }

    private func select(_ name: String) {
        draft.engine.model = name
        highlighted = nil
        expanded = false
        filtering = false
    }

    private func handleKey(_ code: UInt16) -> Bool {
        switch code {
        case 125: return move(1) == .handled
        case 126: return move(-1) == .handled
        case 53: expanded = false
        case 36, 76:
            guard let highlighted, matches.indices.contains(highlighted) else {
                expanded = false
                return false
            }
            select(matches[highlighted])
        default: return false
        }
        return true
    }

    private func move(_ step: Int) -> KeyPress.Result {
        if !expanded { show(filter: false) }
        let count = matches.count
        guard count > 0 else { return .ignored }
        keyboardNavigation = true
        highlighted = ((highlighted ?? (step > 0 ? -1 : 0)) + step + count) % count
        return .handled
    }

    private func options(_ names: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if names.isEmpty {
                Text("没有匹配项，可直接使用输入的模型名").foregroundStyle(AppTheme.muted).padding(.horizontal, 8).frame(height: ModelDropdown.rowHeight)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(names.enumerated()), id: \.offset) { index, name in
                                Button { select(name) } label: {
                                    HStack {
                                        Text(verbatim: name).lineLimit(1).truncationMode(.middle)
                                        Spacer()
                                        if name == draft.engine.model { TablerIcon.checked.sized(16).foregroundStyle(AppTheme.accent) }
                                    }
                                    .padding(.horizontal, 9).frame(height: ModelDropdown.rowHeight)
                                    .background(highlighted == index ? AppTheme.accent.opacity(0.16) : .clear, in: .rect(cornerRadius: 7))
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain).focusable(false).help(name)
                                .onHover { inside in
                                    if inside { keyboardNavigation = false; highlighted = index }
                                }
                                .id(index)
                            }
                        }
                    }
                    .frame(height: CGFloat(min(6, names.count)) * ModelDropdown.rowHeight)
                    .onChange(of: highlighted) { _, index in if keyboardNavigation, let index { proxy.scrollTo(index) } }
                    .onChange(of: draft.engine.model) { _, _ in proxy.scrollTo(0, anchor: .top) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(ModelDropdown.padding)
        .background(AppTheme.field, in: .rect(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(AppTheme.border))
    }
}
