import AppKit
import SwiftUI

/// 只把输入框的位置交给 AppKit。候选窗口不参与表单布局，也不接管编辑器焦点。
struct ModelDropdown: NSViewRepresentable {
    static let rowHeight: CGFloat = 30
    static let padding: CGFloat = 4
    let rows: Int
    let inputWidth: CGFloat
    let content: AnyView?
    let open: () -> Void
    let close: () -> Void
    let key: (UInt16) -> Bool

    func makeNSView(context: Context) -> Anchor { Anchor() }

    func updateNSView(_ view: Anchor, context: Context) {
        view.configuration = self
        view.updatePanel()
    }

    static func dismantleNSView(_ view: Anchor, coordinator: ()) {
        view.detach()
        view.configuration = nil
    }

    final class Anchor: NSView {
        var configuration: ModelDropdown?
        private var monitor: Any?
        private var panel: NSPanel?
        private var host: NSHostingView<AnyView>?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            detach()
            super.viewWillMove(toWindow: newWindow)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(dismiss),
                name: NSWindow.didResignKeyNotification, object: window)
            NotificationCenter.default.addObserver(self, selector: #selector(dismiss),
                name: NSWindow.willStartLiveResizeNotification, object: window)
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .scrollWheel, .keyDown]) { [weak self] event in
                self?.handle(event) == true ? nil : event
            }
            updatePanel()
        }

        func detach() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            NotificationCenter.default.removeObserver(self)
            hide()
        }

        func handle(_ event: NSEvent) -> Bool {
            guard let configuration, let window else { return false }
            if let panel, event.window === panel { return false }
            if event.type == .keyDown {
                guard panel != nil, event.window === window,
                      event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
                      (window.firstResponder as? NSTextView)?.hasMarkedText() != true else { return false }
                return configuration.key(event.keyCode)
            }
            let point = convert(event.locationInWindow, from: nil)
            if event.type == .leftMouseDown, event.window === window, bounds.intersection(visibleRect).contains(point) {
                // 原生文本编辑器会消费点击事件，包括输入框已经聚焦时的再次点击。
                if point.x <= configuration.inputWidth + 10 { configuration.open() }
            } else if panel != nil {
                dismiss()
            }
            return false
        }

        @objc private func dismiss() {
            hide()
            configuration?.close()
        }

        private func hide() {
            guard let panel else { return }
            panel.parent?.removeChildWindow(panel)
            panel.orderOut(nil)
            panel.contentView = nil
            self.panel = nil
            host = nil
        }

        func updatePanel() {
            guard let configuration, let content = configuration.content, let window, bounds.width > 0 else {
                hide()
                return
            }
            let panel = self.panel ?? NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                               backing: .buffered, defer: false)
            let root = AnyView(content.frame(width: bounds.width))
            let host = self.host ?? NSHostingView(rootView: root)
            if self.panel == nil {
                self.panel = panel
                self.host = host
                panel.animationBehavior = .none
                panel.title = "模型列表"
                panel.isOpaque = false
                panel.backgroundColor = .clear
                panel.hasShadow = true
                panel.isReleasedWhenClosed = false
                panel.hidesOnDeactivate = false
                host.sizingOptions = []
                panel.contentView = host
            } else {
                host.rootView = root
            }
            let anchor = window.convertToScreen(convert(bounds, to: nil))
            let height = CGFloat(max(1, min(6, configuration.rows))) * ModelDropdown.rowHeight + 2 * ModelDropdown.padding
            let screen = window.screen?.visibleFrame ?? window.frame
            let below = anchor.minY - height - 4
            let y = below >= screen.minY ? below : anchor.maxY + 4
            panel.setFrame(NSRect(x: anchor.minX, y: y, width: anchor.width, height: height), display: true)
            if panel.parent == nil { window.addChildWindow(panel, ordered: .above) }
        }
    }
}
