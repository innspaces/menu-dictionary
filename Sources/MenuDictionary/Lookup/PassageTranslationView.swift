import AppKit
import SwiftUI

/// 保留整段译文的空格、换行和连续选区，只在对应句的字符范围绘制临时高亮。
struct PassageTranslationView: NSViewRepresentable {
    let text: String
    let highlight: NSRange?

    final class Coordinator {
        var previous: NSRange?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let reader = scroll.documentView as! NSTextView
        reader.isEditable = false
        reader.isSelectable = true
        reader.drawsBackground = false
        reader.textContainerInset = .init(width: 0, height: 3)
        reader.textContainer?.lineFragmentPadding = 0
        reader.setAccessibilityLabel("译文")
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.autohidesScrollers = true
        scroll.hasHorizontalScroller = false
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let reader = scroll.documentView as? NSTextView else { return }
        if reader.string != text {
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 7
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 21), .foregroundColor: NSColor.labelColor,
                .paragraphStyle: paragraph,
            ]
            reader.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: attributes))
            reader.scrollRangeToVisible(NSRange(location: 0, length: 0))
            context.coordinator.previous = nil
        }
        guard context.coordinator.previous != highlight, let storage = reader.textStorage else { return }
        if let previous = context.coordinator.previous {
            storage.removeAttribute(.backgroundColor, range: previous)
            storage.removeAttribute(.underlineStyle, range: previous)
            storage.removeAttribute(.underlineColor, range: previous)
        }
        context.coordinator.previous = highlight
        if let highlight {
            let accent = NSColor(AppTheme.accent)
            storage.addAttributes([.backgroundColor: accent.withAlphaComponent(0.13),
                                   .underlineColor: accent.withAlphaComponent(0.8),
                                   .underlineStyle: NSUnderlineStyle.single.rawValue], range: highlight)
            reader.scrollRangeToVisible(highlight)
        }
    }
}
