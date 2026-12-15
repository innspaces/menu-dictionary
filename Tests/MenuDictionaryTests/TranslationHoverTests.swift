import AppKit
import SwiftUI
import Testing
@testable import MenuDictionary

@MainActor
private struct HoverFixture: View {
    let translation: TextTranslation
    @State private var text = "First sentence. Second sentence."
    @State private var highlight: NSRange?
    @State private var pinned: NSRange?
    @FocusState private var focused: Bool

    var body: some View {
        VStack {
            SourceTextEditor(text: $text, focus: $focused, maximumHeight: 100, highlight: pinned ?? highlight)
            TextTranslationView(result: translation, isReadingWindow: true, onHighlight: { highlight = $0 },
                                translate: { _, _ in "第一句。\n第二句。" }, pinnedSource: $pinned)
        }
    }
}

private final class HoverWindow: NSWindow {
    override var isKeyWindow: Bool { true }
}

@MainActor
@Test func switchingTabsInMainWindowKeepsThePinnedSentence() async throws {
    _ = NSApplication.shared
    let name = UUID().uuidString
    let defaults = UserDefaults(suiteName: name)!
    let directory = FileManager.default.temporaryDirectory.appending(path: name)
    let window = HoverWindow(contentRect: NSRect(x: 20, y: 20, width: 520, height: 400),
                             styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer {
        window.close()
        defaults.removePersistentDomain(forName: name)
        try? FileManager.default.removeItem(at: directory)
    }
    let store = EngineStore(defaults: defaults, keys: EngineKeys(directory: directory))
    var engine = Engine.presets[0]
    engine.model = "fixture"
    try store.save(engine, key: "fixture")
    try store.keys.remove(engine.id)
    let query = "We packed light. The sun rose."
    let sentences = PassageSentence.split(query)
    let pinned = sentences[1].range
    func cache(_ engine: Engine?, _ values: [String]) -> TextTranslation {
        let result = TextTranslation(source: query, sentences: Array(zip(sentences, values)))
        let key = LookupCache.Key(text: query, scope: .text, engine: engine, source: nil, target: nil)
        store.lookupCache.store(.init(result: .translation(result), detectedSource: "en"), for: key)
        return result
    }
    let ai = cache(engine, ["我们轻装出行。", "太阳升起了。"])
    let dictionary = cache(nil, ["我们只带了一点行李。", "太阳出来了。"])
    let model = LookupModel(client: YoudaoClient(), initialQuery: query, engines: store) { _, _ in }
    model.prepareMainWindow(query)
    model.lookUp(query)
    let host = NSHostingView(rootView: LookupDetailView(model: model))
    host.sizingOptions = []
    window.contentView = host
    window.displayIfNeeded()
    func views(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap(views) }
    func reader(_ value: TextTranslation) -> PassageTranslationView.Reader? {
        views(host).compactMap { $0 as? PassageTranslationView.Reader }.first { $0.string == value.translation }
    }
    try await Task.sleep(for: .milliseconds(180))
    host.layoutSubtreeIfNeeded()
    let first = try #require(reader(ai))
    let marker = try #require(views(host).compactMap { $0 as? SourceHighlight.Marker }.first)
    let range = try #require(ai.targetRange(forSource: pinned, additional: [:]))
    let rect = first.firstRect(forCharacterRange: NSRange(location: range.location, length: 1), actualRange: nil)
    first.click(at: NSPoint(x: rect.midX, y: rect.midY))
    let comparisons: [(Engine?, TextTranslation)] = [(engine, ai), (nil, dictionary), (engine, ai)]
    for (index, comparison) in comparisons.enumerated() {
        let (choice, result) = comparison
        model.compareTranslation(using: choice)
        let expected = try #require(result.targetRange(forSource: pinned, additional: [:]))
        for _ in 0..<50 {
            if marker.previous == pinned, reader(result)?.previous == expected, model.resultRevision == index + 1 { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(model.resultRevision == index + 1)
        #expect(marker.previous == pinned)
        #expect(reader(result)?.previous == expected)
    }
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

    let handler = try #require(reader as? PassageTranslationView.Reader)
    func clickText(at index: Int) {
        let rect = reader.firstRect(forCharacterRange: NSRange(location: index, length: 1), actualRange: nil)
        handler.click(at: NSPoint(x: rect.midX, y: rect.midY))
    }

    let target = PassageSentence.split(output)[1].range
    clickText(at: target.location)
    try await Task.sleep(for: .milliseconds(120))
    try move(to: source, at: 1)
    try await Task.sleep(for: .milliseconds(80))
    #expect(marker.previous == PassageSentence.split(phrase)[1].range)
    clickText(at: target.location)
    try await Task.sleep(for: .milliseconds(120))
    #expect(marker.previous == nil)
    reader.setSelectedRange(NSRange(location: 0, length: 3))
    clickText(at: 0)
    try await Task.sleep(for: .milliseconds(80))
    #expect(reader.selectedRange().length > 0)
    try move(to: source, at: 1)
    try await Task.sleep(for: .milliseconds(80))
    #expect(marker.previous == nil)
}
