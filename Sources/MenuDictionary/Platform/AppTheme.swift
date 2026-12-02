import SwiftUI

/// 查询操作和各窗口的选中态共用品牌色 #3b5bff。
enum AppTheme {
    static let sourceHighlight = highlight(
        light: NSColor(srgbRed: 0.94, green: 0.74, blue: 0.51, alpha: 1),
        dark: NSColor(srgbRed: 0.44, green: 0.33, blue: 0.24, alpha: 1)
    )
    static let translationHighlight = highlight(
        light: NSColor(srgbRed: 1, green: 0.88, blue: 0.73, alpha: 1),
        dark: NSColor(srgbRed: 0.53, green: 0.42, blue: 0.32, alpha: 1)
    )

    private static func highlight(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        }
    }

    static let accent = Color(.sRGB, red: 59.0 / 255, green: 91.0 / 255, blue: 1)
}
