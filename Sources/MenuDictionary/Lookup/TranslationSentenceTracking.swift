import AppKit
import SwiftUI

/// 跟踪译文文字上方的指针，不接管点击、文本选择、输入法或滚轮。
struct TranslationSentenceTracking: NSViewRepresentable {
    let onHover: (Int?) -> Void

    func makeNSView(context: Context) -> TrackingView { TrackingView() }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: TrackingView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    func updateNSView(_ view: TrackingView, context: Context) { view.onHover = onHover }

    final class TrackingView: NSView {
        var onHover: ((Int?) -> Void)?
        private weak var editor: NSTextView?
        private weak var clip: NSClipView?
        private var area: NSTrackingArea?
        private var inside = false
        private var movementMonitor: Any?

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if let movementMonitor { NSEvent.removeMonitor(movementMonitor) }
            movementMonitor = nil
            super.viewWillMove(toWindow: newWindow)
            guard let newWindow else { return }
            newWindow.acceptsMouseMovedEvents = true
            // 文本编辑器可以接走 mouseMoved；在当前窗口旁听，并将事件原样交回系统。
            movementMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self, weak newWindow] event in
                if let self, let newWindow, event.window === newWindow, newWindow.isKeyWindow {
                    let point = event.locationInWindow
                    if self.visibleRect.contains(self.convert(point, from: nil)) {
                        self.inside = true
                        self.update(at: point)
                    } else if self.inside {
                        self.inside = false
                        self.onHover?(nil)
                    }
                }
                return event
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let area { removeTrackingArea(area) }
            let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow,
                                       .mouseEnteredAndExited], owner: self, userInfo: nil)
            addTrackingArea(area)
            self.area = area
        }

        override func mouseEntered(with event: NSEvent) {
            inside = true
            update(at: event.locationInWindow)
        }

        override func mouseExited(with event: NSEvent) {
            inside = false
            onHover?(nil)
        }

        @objc private func scrolled() {
            if inside, let window { update(at: window.mouseLocationOutsideOfEventStream) }
        }

        private func update(at point: NSPoint) {
            guard let window, let root = window.contentView else { return }
            if editor?.window !== window || editor == nil {
                editor = readerText(in: root, at: point)
                if let clip { NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: clip) }
                clip = editor?.enclosingScrollView?.contentView
                if let clip {
                    clip.postsBoundsChangedNotifications = true
                    NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: clip)
                }
            }
            guard let editor else { onHover?(nil); return }
            onHover?(Self.character(in: editor, at: window.convertPoint(toScreen: point)))
        }

        private func readerText(in view: NSView, at point: NSPoint) -> NSTextView? {
            if let text = view as? NSTextView, !text.isEditable, text.accessibilityLabel() == "译文",
               text.visibleRect.contains(text.convert(point, from: nil)) { return text }
            for child in view.subviews {
                if let text = readerText(in: child, at: point) { return text }
            }
            return nil
        }

        /// 核对实际字形边界，避免行尾的空白也选中末句。
        static func character(in editor: NSTextView, at screenPoint: NSPoint) -> Int? {
            guard let window = editor.window else { return nil }
            let local = editor.convert(window.convertPoint(fromScreen: screenPoint), from: nil)
            guard editor.visibleRect.contains(local) else { return nil }
            let insertion = editor.characterIndexForInsertion(at: local)
            let text = editor.string as NSString
            guard insertion != NSNotFound else { return nil }
            for offset in [insertion, insertion - 1] where offset >= 0 && offset < text.length {
                let range = text.rangeOfComposedCharacterSequence(at: offset)
                let rect = editor.firstRect(forCharacterRange: range, actualRange: nil)
                if rect.contains(screenPoint) { return range.location }
            }
            return nil
        }
    }
}
