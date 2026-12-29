import AppKit
import SwiftUI
import Testing
@testable import MenuDictionary

@MainActor
@Test func statusItemClickTogglesPanelOnlyOnce() async throws {
    _ = NSApplication.shared
    let anchorWindow = NSWindow(contentRect: NSRect(x: 150, y: 300, width: 32, height: 24),
                                styleMask: .borderless, backing: .buffered, defer: false)
    anchorWindow.isReleasedWhenClosed = false
    let proxy = NSWindow(contentRect: NSRect(x: 100, y: 290, width: 120, height: 40),
                         styleMask: .borderless, backing: .buffered, defer: false)
    proxy.isReleasedWhenClosed = false
    let button = NSButton(frame: NSRect(origin: .zero, size: anchorWindow.frame.size))
    anchorWindow.contentView = button
    let panel = MenuBarPanel()
    defer {
        panel.dismiss()
        proxy.close()
        anchorWindow.close()
    }
    var dismissals = 0
    func toggle() {
        if panel.isVisible {
            panel.dismiss()
        } else {
            panel.present(Text("轻词"), title: "测试查词", under: button, width: 120,
                          shouldFitContent: { false }, onKeyDown: { _ in false },
                          onDismiss: { dismissals += 1 })
        }
    }

    // 分别模拟只有屏幕坐标的点击和由其他窗口转发的点击。
    func click(_ type: NSEvent.EventType, at point: NSPoint, via window: NSWindow? = nil) throws {
        let location = window?.convertPoint(fromScreen: point) ?? point
        let event = try #require(NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window?.windowNumber ?? 0, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1))
        NSApp.sendEvent(event)
    }

    let icon = NSPoint(x: anchorWindow.frame.midX, y: anchorWindow.frame.midY)
    toggle()
    try #require(panel.isVisible)
    try click(.rightMouseDown, at: icon)
    #expect(panel.isVisible)
    try click(.leftMouseDown, at: icon)
    panel.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
    toggle()
    #expect(!panel.isVisible)
    #expect(dismissals == 1)

    // 立即再点一次，旧窗口的失焦回调不能关掉新打开的会话。
    toggle()
    await Task.yield()
    #expect(panel.isVisible)
    try click(.leftMouseDown, at: icon, via: proxy)
    #expect(panel.isVisible)
    try click(.leftMouseDown, at: NSPoint(x: anchorWindow.frame.maxX + 2, y: icon.y), via: proxy)
    #expect(!panel.isVisible)
    #expect(dismissals == 2)
}
