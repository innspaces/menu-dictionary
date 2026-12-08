import AppKit
import SwiftUI
import Testing
@testable import MenuDictionary

@MainActor
private struct HoverFixture: View {
    let translation: TextTranslation
    @State private var text = "First sentence. Second sentence."
    @State private var highlight: NSRange?
    @FocusState private var focused: Bool

    var body: some View {
        VStack {
            SourceTextEditor(text: $text, focus: $focused, maximumHeight: 100, highlight: highlight)
            TextTranslationView(result: translation, isReadingWindow: true, onHighlight: { highlight = $0 },
                                translate: { _, _ in "第一句。\n第二句。" })
        }
    }
}

private final class HoverWindow: NSWindow {
    override var isKeyWindow: Bool { true }
}

@MainActor
@Test func onlyTranslationHoverHighlightsBothSentences() async throws {
    _ = NSApplication.shared
    let phrase = "First sentence. Second sentence."
    let output = "第一句。第二句。"
    let window = HoverWindow(contentRect: NSRect(x: 20, y: 10, width: 560, height: 390), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let host = NSHostingView(rootView: HoverFixture(translation: TextTranslation(source: phrase, translation: output)))
    window.contentView = host
    window.displayIfNeeded()
    try await Task.sleep(for: .milliseconds(150))
    host.layoutSubtreeIfNeeded()
    func views(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap(views) }
    let editors = views(host).compactMap { $0 as? NSTextView }
    let source = try #require(editors.first { $0.isEditable && $0.string == phrase })
    let reader = try #require(editors.first { !$0.isEditable && $0.string == output })
    let marker = try #require(views(host).compactMap { $0 as? SourceHighlight.Marker }.first)
    let selection = source.selectedRange()

    func hasSourceColor(at offset: Int) -> Bool {
        source.textStorage?.attribute(.backgroundColor, at: offset, effectiveRange: nil) != nil
    }

    func move(to view: NSTextView, at index: Int) throws {
        let rect = view.firstRect(forCharacterRange: NSRange(location: index, length: 1), actualRange: nil)
        let point = window.convertPoint(fromScreen: .init(x: rect.midX, y: rect.midY))
        NSApp.sendEvent(try #require(NSEvent.mouseEvent(with: .mouseMoved, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)))
    }

    for index in [1, 0] {
        let sentence = PassageSentence.split(phrase)[index]
        let target = PassageSentence.split(output)[index]
        try move(to: reader, at: target.range.location)
        for _ in 0..<35 {
            if marker.previous == sentence.range { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(marker.previous == sentence.range)
        #expect(hasSourceColor(at: sentence.range.location + 1))
        #expect(reader.textStorage?.attribute(.backgroundColor, at: target.range.location, effectiveRange: nil) != nil)
        #expect(source.selectedRange() == selection)
    }
    try move(to: source, at: 1)
    try await Task.sleep(for: .milliseconds(100))
    #expect(marker.previous == nil)
    #expect(!hasSourceColor(at: 1))
    #expect(reader.textStorage?.attribute(.backgroundColor, at: 0, effectiveRange: nil) == nil)
}
