import AppKit
import SwiftUI

/// 原生编辑器沿用自己的排版绘制底色，换行、输入焦点和选区保持同步。
struct SourceHighlight: NSViewRepresentable {
    let range: NSRange?

    final class Marker: NSView {
        weak var editor: NSTextView?
        var previous: NSRange?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Marker { Marker() }

    func updateNSView(_ marker: Marker, context: Context) {
        guard marker.previous != range, let root = marker.window?.contentView else { return }
        if marker.editor == nil { marker.editor = findEditor(in: root) }
        guard let editor = marker.editor else { return }
        let length = editor.string.utf16.count
        let full = NSRange(location: 0, length: length)
        let valid = range.flatMap { NSMaxRange($0) <= length ? $0 : nil }
        guard let storage = editor.textStorage else { return }
        marker.previous = valid
        storage.beginEditing()
        storage.removeAttribute(.backgroundColor, range: full)
        if let valid {
            storage.addAttribute(.backgroundColor, value: AppTheme.sentenceHighlight, range: valid)
        }
        storage.endEditing()
        editor.typingAttributes.removeValue(forKey: .backgroundColor)
        if let valid { editor.scrollRangeToVisible(valid) }
    }

    private func findEditor(in view: NSView) -> NSTextView? {
        if let editor = view as? NSTextView, editor.isEditable { return editor }
        for child in view.subviews {
            if let editor = findEditor(in: child) { return editor }
        }
        return nil
    }
}
