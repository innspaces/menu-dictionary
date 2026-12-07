import SwiftUI

struct EngineMenu: View {
    var panel = false
    var beforeManage: () -> Void = {}
    private let store = EngineStore.shared
    @State private var hovered = false

    @State private var anchor = MenuAnchor()

    var body: some View {
        Button(action: showMenu) {
            HStack(spacing: 10) {
                if panel {
                    TablerIcon.language.sized(18)
                    Text("翻译引擎").fixedSize()
                    Spacer(minLength: 6)
                }
                Text(label).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(store.selected == nil ? Color.secondary : AppTheme.accent)
                Image(systemName: "chevron.down").font(.caption2.bold()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: panel ? .infinity : nil, minHeight: panel ? 36 : 26)
            .background(.primary.opacity(hovered ? 0.09 : 0), in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background(MenuPosition(anchor: anchor))
        .onHover { hovered = $0 }
        .accessibilityLabel("翻译引擎，" + label)
        .accessibilityIdentifier("engine.menu")
        .help("切换引擎会重新查询主窗口中的原文。联想始终使用有道。")
    }

    private var label: String {
        guard let engine = store.selected else { return "有道词典" }
        let scope = engine.scopes?.first.map { " · 仅" + $0.title } ?? ""
        return engine.name + (panel ? "" : " · " + engine.model) + scope
    }

    /// 用整行按钮定位系统菜单，避免 macOS 将自定义标签收窄为标准弹出按钮。
    private func showMenu() {
        let menu = NSMenu()
        let choices = store.quickChoices
        let manageTitle = "管理翻译引擎"
        let titles = ["有道词典", manageTitle] + choices.map(\.name)
        let font = NSFont.menuFont(ofSize: 0)
        let width = titles.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        var isCustom = false
        for engine in [nil] + choices.map(Optional.some) {
            if let engine, engine.preset == nil && !isCustom {
                menu.addItem(.separator())
                isCustom = true
            }
            let item = EngineAction(engine?.name ?? "有道词典", icon: EngineIcon.image(engine)) {
                if store.selected != engine { store.select(engine) }
            }
            if store.selected?.id == engine?.id {
                item.markSelected(at: ceil(width) + 28, font: font)
            }
            menu.addItem(item)
        }
        menu.addItem(.separator())
        var openSettings = false
        menu.addItem(EngineAction(manageTitle) { openSettings = true })
        guard let view = anchor.view, let window = view.window else { return }
        let frame = window.convertToScreen(view.convert(view.bounds, to: nil))
        let point = panel ? NSPoint(x: frame.maxX, y: frame.maxY) : NSPoint(x: frame.maxX - menu.size.width, y: frame.minY)
        menu.popUp(positioning: nil, at: point, in: nil)
        // 菜单关闭会恢复原窗口焦点，等它完成后再激活设置窗口。
        if openSettings {
            DispatchQueue.main.async { manage(store.selected) }
        }
    }

    private func manage(_ engine: Engine?) {
        beforeManage()
        EngineWindow.shared.show(engine)
    }
}

@MainActor private final class MenuAnchor {
    weak var view: NSView?
}

private struct MenuPosition: NSViewRepresentable {
    let anchor: MenuAnchor
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }
    func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
}

@MainActor private final class EngineAction: NSMenuItem {
    private let performAction: () -> Void

    init(_ title: String, icon: NSImage? = nil, action: @escaping () -> Void) {
        performAction = action
        super.init(title: title, action: #selector(runAction), keyEquivalent: "")
        if let image = icon?.copy() as? NSImage {
            image.size = NSSize(width: 16, height: 16)
            self.image = image
        }
        target = self
    }

    /// 使用右对齐制表位，保留系统菜单的键盘导航和悬停反馈。
    func markSelected(at edge: CGFloat, font: NSFont) {
        let style = NSMutableParagraphStyle()
        style.tabStops = [NSTextTab(textAlignment: .right, location: edge)]
        attributedTitle = NSAttributedString(string: title + "\t✓", attributes: [.font: font, .paragraphStyle: style])
        setAccessibilityLabel(title + "，正在使用")
    }

    required init(coder: NSCoder) { fatalError("仅支持程序创建菜单项") }
    @objc private func runAction() { performAction() }
}

@MainActor
final class EngineWindow: NSObject, NSWindowDelegate {
    static let shared = EngineWindow()
    private var window: NSWindow?
    private let editor = EngineEditor()

    func show(_ engine: Engine?) {
        editor.select(engine)
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 740, height: 530),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            w.title = "翻译引擎"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.titlebarSeparatorStyle = .none
            w.isReleasedWhenClosed = false
            w.delegate = self
            let host = NSHostingView(rootView: EngineSettings(editor: editor))
            host.sizingOptions = []
            w.contentView = host
            w.contentMinSize = NSSize(width: 660, height: 470)
            w.center()
            w.setFrameAutosaveName("TranslationEngines")
            window = w
        }
        if let window { WindowPresenter.present(window) }
    }

    func windowWillClose(_ notification: Notification) {
        editor.clear()
        let closing = window
        window = nil
        if !NSApp.windows.contains(where: { $0 !== closing && $0.canBecomeMain && ($0.isVisible || $0.isMiniaturized) }) {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    var isOpen: Bool { window != nil }
}
