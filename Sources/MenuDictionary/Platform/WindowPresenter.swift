import AppKit

/// 菜单栏面板可在其他应用活跃时接收操作。记录用户实际请求的窗口，避免系统激活回调又把旧主窗口带到前面。
@MainActor
enum WindowPresenter {
    private static weak var pending: NSWindow?
    private static var generation = 0
    private static var waitingForActivation = false

    static func present(_ window: NSWindow) {
        generation += 1
        let ticket = generation
        waitingForActivation = false
        pending = window
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        window.orderFrontRegardless()

        // 等原生菜单结束跟踪，再确认焦点。窗口始终使用普通层级。
        DispatchQueue.main.async {
            guard ticket == generation else { return }
            guard window.isVisible else { pending = nil; return }
            if NSApp.isActive {
                finish(ticket)
                return
            }
            // 系统可能先完成打开请求，再通知应用已激活。两个回调都必须指向同一窗口。
            waitingForActivation = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                if generation == ticket { pending = nil; waitingForActivation = false }
            }
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            config.createsNewApplicationInstance = false
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, _ in
                Task { @MainActor in finish(ticket) }
            }
        }
    }

    static func didActivate() {
        guard waitingForActivation else { return }
        finish(generation)
    }

    static func handleReopen() -> Bool {
        guard let pending, pending.isVisible else { return false }
        pending.makeKeyAndOrderFront(nil)
        pending.orderFrontRegardless()
        return true
    }

    private static func finish(_ ticket: Int) {
        guard ticket == generation else { return }
        defer { if !waitingForActivation { pending = nil } }
        guard let pending, pending.isVisible else { return }
        pending.makeKeyAndOrderFront(nil)
        pending.orderFrontRegardless()
    }
}
