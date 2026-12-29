import AppKit
import SwiftUI
import Testing
@testable import MenuDictionary

private final class CursorTestPanel: NSPanel {
    override var isKeyWindow: Bool { true }
    override var canBecomeKey: Bool { true }
}

@MainActor
@Test func panelCursorFollowsPointerWithoutMovingFocus() async throws {
    _ = NSApplication.shared
    let window = CursorTestPanel(contentRect: NSRect(x: 0, y: 0, width: LookupView.width, height: 350),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let previous = NSCursor.current
    defer { previous.set(); window.close() }

    let model = LookupModel(client: YoudaoClient(), initialQuery: "query") { _, _ in }
    let view = LookupView(model: model, preferences: Preferences(), dismissPanel: {},
                          onShowMainWindow: {}, onShowVersionInfo: {})
    let host = NSHostingView(rootView: view.environmentObject(AppUpdates()))
    window.contentView = host
    window.displayIfNeeded()
    try await Task.sleep(for: .milliseconds(100))
    host.layoutSubtreeIfNeeded()

    func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
    let regions = views(host).compactMap { $0 as? PanelActionCursor.Region }
    let editor = try #require(window.firstResponder as? NSTextView)
    let field = editor.convert(editor.bounds, to: nil)
    let selection = editor.selectedRange()

    // 离屏窗口没有系统派发的悬停事件，按跟踪区域实际的可见范围投递。
    func move(_ point: NSPoint) throws {
        let event = try #require(NSEvent.mouseEvent(with: .mouseMoved, location: point, modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
        for region in regions where region.visibleRect.contains(region.convert(point, from: nil)) {
            #expect(region.hitTest(point) == nil)
            for area in region.trackingAreas where area.options.contains(.mouseMoved) {
                (area.owner as? NSResponder)?.mouseMoved(with: event)
            }
        }
    }

    let menu = NSPoint(x: field.midX, y: field.midY - LookupSearchField.height)
    let clear = NSPoint(x: field.maxX + 16, y: field.midY)
    for point in [menu, clear] {
        NSCursor.iBeam.set()
        try move(NSPoint(x: field.midX, y: field.midY))
        #expect(NSCursor.current == .iBeam)
        try move(point)
        #expect(NSCursor.current == .arrow)
        #expect(window.firstResponder === editor)
        #expect(editor.selectedRange() == selection)
    }
}
