import AppKit
import SwiftUI

/// 保留整段译文的空格、换行和连续选区，只在对应句的字符范围绘制临时高亮。
struct PassageTranslationView: NSViewRepresentable {
    let text: String
    let highlight: NSRange?
    var locked = false
    var onClick: (Int) -> Void = { _ in }

    final class Reader: NSTextView {
        var previous: NSRange?
        var onClick: ((Int) -> Void)?

        /// 原生文本视图会在按下时接管后续鼠标事件。等它处理完选区再判断是否为单击。
        override func mouseDown(with event: NSEvent) {
            super.mouseDown(with: event)
            guard event.clickCount == 1, let window,
                  event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty else { return }
            click(at: window.convertPoint(toScreen: event.locationInWindow))
        }

        func click(at point: NSPoint) {
            guard selectedRange().length == 0 else { return }
            if let offset = TranslationSentenceTracking.TrackingView.character(in: self, at: point) {
                onClick?(offset)
            }
        }
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        let reader = Reader(frame: .zero)
        reader.isVerticallyResizable = true
        reader.isHorizontallyResizable = false
        reader.autoresizingMask = [.width]
        reader.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        reader.textContainer?.widthTracksTextView = true
        reader.isEditable = false
        reader.isSelectable = true
        reader.drawsBackground = false
        reader.textContainerInset = .init(width: 0, height: 3)
        reader.textContainer?.lineFragmentPadding = 0
        reader.setAccessibilityLabel("译文")
        scroll.documentView = reader
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.autohidesScrollers = true
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let reader = scroll.documentView as? Reader else { return }
        reader.onClick = onClick
        if reader.string != text {
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 9
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 21), .foregroundColor: NSColor.labelColor,
                .paragraphStyle: paragraph,
            ]
            reader.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: attributes))
            reader.scrollRangeToVisible(NSRange(location: 0, length: 0))
            reader.previous = nil
        }
        guard reader.previous != highlight, let storage = reader.textStorage else { return }
        if let previous = reader.previous {
            storage.removeAttribute(.backgroundColor, range: previous)
        }
        reader.previous = highlight
        if let highlight {
            storage.addAttribute(.backgroundColor, value: AppTheme.translationHighlight, range: highlight)
            if locked { reader.scrollRangeToVisible(highlight) }
        }
    }
}
