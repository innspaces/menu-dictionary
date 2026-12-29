import AppKit
import Observation
import SwiftUI

/// 承载菜单栏下方的玻璃面板，统一处理定位、焦点和收起。
@MainActor
final class MenuBarPanel: NSObject, NSWindowDelegate {
    private let window = PanelWindow()
    private let appearance = PanelAppearance()
    private weak var glassView: NSGlassEffectView?
    private weak var anchor: NSView?
    private var appearanceObservation: NSKeyValueObservation?
    private var contentController: NSViewController?
    private var sizeObservation: NSKeyValueObservation?
    private var onDismiss: (() -> Void)?
    private var onKeyDown: ((NSEvent) -> Bool)?
    private var localMonitor: Any?
    private var outsideMonitor: Any?

    var isVisible: Bool { onDismiss != nil }

    override init() {
        super.init()
        window.delegate = self
    }

    /// 显示指定内容，由调用者决定功能专属的按键和收起后的清理。
    func present<Content: View>(
        _ content: Content,
        title: String,
        under anchor: NSView,
        width: CGFloat,
        shouldFitContent: @escaping @MainActor () -> Bool,
        onKeyDown: @escaping (NSEvent) -> Bool,
        onDismiss: @escaping () -> Void
    ) {
        guard !isVisible else { return }
        let controller = NSHostingController(rootView:
            PanelContent(content: content, appearance: appearance).frame(width: width)
        )
        controller.sizingOptions = [.preferredContentSize]
        guard let frame = frame(under: anchor, size: controller.preferredContentSize) else { return }
        contentController = controller
        self.anchor = anchor
        self.onKeyDown = onKeyDown
        self.onDismiss = onDismiss
        window.title = title
        window.setFrame(frame, display: false)

        let glass = NSGlassEffectView(frame: NSRect(origin: .zero, size: frame.size))
        glass.style = .regular
        glass.cornerRadius = 19
        let host = controller.view
        host.frame = glass.bounds
        host.autoresizingMask = [.width, .height]
        glass.contentView = host
        // 玻璃内部的背景采样会延伸到自身圆角以外，在透明外层裁掉整组绘制内容。
        let surface = NSView(frame: glass.frame)
        surface.wantsLayer = true
        surface.layer?.cornerRadius = glass.cornerRadius
        surface.layer?.cornerCurve = .continuous
        surface.layer?.masksToBounds = true
        glass.autoresizingMask = [.width, .height]
        surface.addSubview(glass)
        window.contentView = surface
        glassView = glass
        updateAppearance()
        appearanceObservation = NSApp.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.updateAppearance() }
        }

        observeSize(of: controller, shouldFitContent: shouldFitContent)
        glass.layoutSubtreeIfNeeded()
        monitorEvents()
        window.makeKeyAndOrderFront(nil)
    }

    /// 使用内容控制器报告的理想高度，面板收起后丢弃上一会话的布局通知。
    private func observeSize(of controller: NSViewController, shouldFitContent: @escaping @MainActor () -> Bool) {
        sizeObservation = controller.observe(\.preferredContentSize, options: [.new]) { [weak self, weak controller] _, _ in
            Task { @MainActor in
                guard let self, let controller, self.contentController === controller,
                      shouldFitContent() else { return }
                self.fit(height: controller.preferredContentSize.height)
            }
        }
    }

    /// 内容变化时保留窗口顶边，同一次布局中提交玻璃和内容的新尺寸。
    private func fit(height: CGFloat) {
        guard isVisible, height > 0, let anchor,
              let target = frame(under: anchor, size: NSSize(width: window.frame.width, height: ceil(height))),
              target != window.frame else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        window.setFrame(target, display: false, animate: false)
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        CATransaction.commit()
    }

    /// 玻璃和前景都按应用有效外观着色，避免桌面亮度替换文字颜色。
    private func updateAppearance() {
        guard let glass = glassView else { return }
        let native = NSApp.effectiveAppearance
        appearance.isDark = native.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        window.appearance = native
        glass.appearance = native
        glass.contentView?.appearance = native
        glass.tintColor = appearance.tint
    }

    /// 移除仅在面板可见时启用的事件监听，再通知功能模块释放状态。
    func dismiss() {
        guard let onDismiss else { return }
        self.onDismiss = nil
        self.onKeyDown = nil
        anchor = nil
        appearanceObservation = nil
        sizeObservation = nil
        contentController = nil
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor) }
        localMonitor = nil
        outsideMonitor = nil
        window.orderOut(nil)
        window.contentView = nil
        onDismiss()
    }

    func windowDidResignKey(_ notification: Notification) {
        // 点状态栏时失焦通知可能先于按钮动作。让这次点击先完成，避免刚收起就又打开。
        if NSEvent.pressedMouseButtons & 0b11 != 0, screenFrame(of: anchor)?.contains(NSEvent.mouseLocation) == true {
            return
        }
        DispatchQueue.main.async { [weak self, weak controller = contentController] in
            guard let self, let controller, self.contentController === controller,
                  !self.window.isKeyWindow else { return }
            self.dismiss()
        }
    }

    private func screenFrame(of anchor: NSView?) -> NSRect? {
        guard let anchor, let window = anchor.window else { return nil }
        return window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
    }

    /// 系统菜单栏可能通过其他窗口转发点击，也可能只提供屏幕坐标。
    private func dismissIfOutside(_ event: NSEvent) {
        guard event.window !== window else { return }
        if event.type == .leftMouseDown || event.type == .rightMouseDown {
            if let buttonWindow = anchor?.window, event.window === buttonWindow { return }
            let point = event.window?.convertPoint(toScreen: event.locationInWindow) ?? event.locationInWindow
            if screenFrame(of: anchor)?.contains(point) == true { return }
        }
        dismiss()
    }

    /// 在图标所在屏幕内定位无箭头面板。
    private func frame(under anchor: NSView, size: NSSize) -> NSRect? {
        guard let screen = anchor.window?.screen, let anchorRect = screenFrame(of: anchor) else { return nil }
        let available = screen.visibleFrame
        let x = max(available.minX + 8, min(anchorRect.midX - size.width / 2, available.maxX - size.width - 8))
        let top = floor(min(anchorRect.minY, available.maxY) - 2)
        let height = min(ceil(size.height), top - available.minY - 8)
        guard height > 0 else { return nil }
        return NSRect(x: x.rounded(), y: top - height, width: size.width, height: height)
    }

    /// 面板内处理编辑和导航，面板外的点击直接收起。
    private func monitorEvents() {
        let mouseEvents: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mouseEvents.union(.keyDown)) { [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown {
                return self.handleKey(event) ? nil : event
            }
            self.dismissIfOutside(event)
            return event
        }
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: mouseEvents) { [weak self] event in
            self?.dismissIfOutside(event)
        }
    }

    /// 将编辑快捷键交给当前的 AppKit 文本编辑器，输入法组字时保留原键盘行为。
    private func handleKey(_ event: NSEvent) -> Bool {
        guard event.window === window else { return false }
        let editor = window.firstResponder as? NSTextView
        guard editor?.hasMarkedText() != true else { return false }

        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if modifiers == .command, let editor, editor.isFieldEditor {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "a":
                editor.selectAll(nil)
                return true
            case "c":
                editor.copy(nil)
                return true
            case "v":
                editor.paste(nil)
                return true
            case "x":
                editor.cut(nil)
                return true
            default:
                break
            }
        }
        return onKeyDown?(event) == true
    }
}

/// 无边框面板取得键盘焦点时，保留原应用的活动状态。
private final class PanelWindow: NSPanel {
    override var canBecomeKey: Bool { true }

    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        animationBehavior = .none
        acceptsMouseMovedEvents = true
        isOpaque = false
        backgroundColor = .clear
        // 使用原生玻璃圆角描边，避免系统窗影沿透明窗口的矩形边界描线。
        hasShadow = false
        isFloatingPanel = true
        level = .popUpMenu
        hidesOnDeactivate = false
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]
    }
}

/// 面板的背景和可读文字共享同一个深浅状态。
@MainActor
@Observable
private final class PanelAppearance {
    var isDark = false

    var tint: NSColor {
        isDark
            ? NSColor(srgbRed: 0.16, green: 0.17, blue: 0.20, alpha: 0.88)
            : NSColor(srgbRed: 0.95, green: 0.96, blue: 0.98, alpha: 0.88)
    }

    var primary: Color { isDark ? Color(white: 0.95) : Color(white: 0.12) }
    var secondary: Color { isDark ? Color(white: 0.73) : Color(white: 0.34) }
}

/// 将固定的前景色和外观传给 SwiftUI，避免背后的白色页面把深色文字重新着色。
private struct PanelContent<Content: View>: View {
    let content: Content
    let appearance: PanelAppearance

    var body: some View {
        content
            .environment(\.colorScheme, appearance.isDark ? .dark : .light)
            .foregroundStyle(appearance.primary, appearance.secondary)
            .tint(AppTheme.accent)
    }
}
