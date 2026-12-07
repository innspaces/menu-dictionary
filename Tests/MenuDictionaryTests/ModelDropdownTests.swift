import AppKit
import SwiftUI
import Testing
@testable import MenuDictionary

@MainActor @Test func clickingModelFieldOpensSeparatePanelWithoutResizingForm() async throws {
    _ = NSApplication.shared
    let draft = EngineDraft(Engine())
    draft.models = (0..<516).map { "model-\($0)" }
    let window = NSWindow(contentRect: NSRect(x: 80, y: 200, width: 480, height: 360),
                          styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let host = NSHostingView(rootView: VStack {
        TextField("名称", text: .constant(""))
        ModelPicker(draft: draft)
        Text("提示词")
        Spacer()
    }.padding())
    window.contentView = host
    window.makeKeyAndOrderFront(nil)
    try await Task.sleep(for: .milliseconds(150))
    func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
    let field = try #require(views(host).compactMap { $0 as? ModelDropdown.Anchor }.first)
    let before = field.convert(field.bounds, to: nil)
    let size = host.fittingSize
    func click(_ point: NSPoint) throws {
        func mouse(_ type: NSEvent.EventType) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        _ = field.handle(try mouse(.leftMouseDown))
    }
    try click(NSPoint(x: before.minX + 30, y: before.midY))
    try await Task.sleep(for: .milliseconds(120))
    let panel = try #require(window.childWindows?.first { $0.title == "模型列表" })
    #expect(panel.frame.width == before.width)
    #expect(panel.frame.height > 150 && panel.frame.height < 210)
    #expect(!panel.isKeyWindow)
    #expect(field.convert(field.bounds, to: nil) == before)
    #expect(host.fittingSize == size)
    try click(NSPoint(x: 5, y: 5))
    try await Task.sleep(for: .milliseconds(80))
    #expect(!panel.isVisible)
    try click(NSPoint(x: before.minX + 30, y: before.midY))
    try await Task.sleep(for: .milliseconds(80))
    #expect(window.childWindows?.contains { $0.title == "模型列表" } == true)
}
