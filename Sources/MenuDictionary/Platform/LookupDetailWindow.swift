import AppKit
import SwiftUI

/// 管理可重复打开的详情窗口。每次从面板接手独立会话，关闭时释放视图与请求。
@MainActor
final class LookupDetailWindow: NSObject, NSWindowDelegate {
    private static let minimumContentSize = NSSize(width: 520, height: 400)
    private var window: NSWindow?
    private var model: LookupModel?

    func present(_ model: LookupModel, query: String) {
        model.lookUp(query)
        display(model)
    }

    /// 菜单入口优先带回已有草稿，首次打开则提供空白编辑区。
    func showMainWindow(client: YoudaoClient) {
        if let window {
            presentInFront(window)
            return
        }
        let model = LookupModel(client: client) { _, _ in }
        display(model)
    }

    func reopenIfPresent() -> Bool {
        guard let window else { return false }
        bringForward(window)
        return true
    }

    private func display(_ model: LookupModel) {
        self.model?.cancel()
        self.model = model
        let window = self.window ?? makeWindow()
        self.window = window
        // SwiftUI 装入或替换内容时也会更新窗口尺寸约束。
        let minimum = Self.minimumContentSize
        let host = NSHostingView(rootView: LookupDetailView(model: model)
            .frame(minWidth: minimum.width, minHeight: minimum.height))
        host.sizingOptions = [.minSize]
        window.contentView = host
        presentInFront(window)
    }

    /// 非激活面板能接收回车，但前台仍可能属于其他应用。通过系统重新激活当前实例。
    private func presentInFront(_ window: NSWindow) {
        bringForward(window)
        guard !NSApp.isActive else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = false
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            guard error != nil else { return }
            Task { @MainActor [weak window] in
                guard let window, window.isVisible else { return }
                window.orderFrontRegardless()
            }
        }
    }

    private func bringForward(_ window: NSWindow) {
        // 主窗口打开期间，让 macOS 在 Dock 和应用切换器里显示轻词。
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    /// 标准可缩放窗口保留用户上次调整的位置和大小。
    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 740, height: 530),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "翻译"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("LookupDetail")
        window.contentMinSize = Self.minimumContentSize

        // 只修正过小的旧尺寸，保留左上角，并在原显示器内腾出扩窗所需的空间。
        var frame = window.frame
        let minimum = window.minSize
        if frame.width < minimum.width || frame.height < minimum.height {
            let top = frame.maxY
            frame.size.width = max(frame.width, minimum.width)
            frame.size.height = max(frame.height, minimum.height)
            frame.origin.y = top - frame.height
            window.setFrame(window.constrainFrameRect(frame, to: window.screen), display: false)
        }
        return window
    }

    func windowWillClose(_ notification: Notification) {
        model?.cancel()
        model = nil
        window?.contentView = nil
        window = nil
        NSApp.setActivationPolicy(.accessory)
    }
}
