import SwiftUI

/// 查询操作和各窗口的选中态共用品牌色 #3b5bff。
enum AppTheme {
    static let sentenceHighlight = NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor(srgbRed: 0.50, green: 0.39, blue: 0.28, alpha: 1)
        }
        return NSColor(srgbRed: 1, green: 0.83, blue: 0.59, alpha: 1)
    }

    static let accent = Color(.sRGB, red: 59.0 / 255, green: 91.0 / 255, blue: 1)
}
