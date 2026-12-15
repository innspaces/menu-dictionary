import SwiftUI

/// 查询操作和各窗口的选中态共用品牌色 #3b5bff。
enum AppTheme {
    static let sourceHighlight = adaptive(
        light: NSColor(srgbRed: 0.94, green: 0.74, blue: 0.51, alpha: 1),
        dark: NSColor(srgbRed: 0.44, green: 0.33, blue: 0.24, alpha: 1)
    )
    static let translationHighlight = adaptive(
        light: NSColor(srgbRed: 1, green: 0.88, blue: 0.73, alpha: 1),
        dark: NSColor(srgbRed: 0.53, green: 0.42, blue: 0.32, alpha: 1)
    )

    private static func adaptive(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        }
    }

    // 语义色按明暗背景分别取值，浅色界面使用更深的文字保证对比度。
    static let success = color(0x087443, 0x45D483)
    static let warning = color(0x935600, 0xF5A524)
    static let danger = color(0xC20E4D, 0xF871A0)
    static let muted = color(0x52525B, 0xA1A1AA)
    static let field = color(0xF4F4F5, 0x27272A)
    static let border = color(0xE4E4E7, 0x3F3F46)
    // 蓝色小字在深色玻璃上提高亮度。填充和焦点仍使用原主题色。
    static let accentText = color(0x304CDB, 0xA1B4FF)
    static let selection = color(0x3B5BFF, 0x637BFF).opacity(0.14)
    static let readingBackground = color(0xFBFCFE, 0x202126)
    static let editorBackground = color(0xF2F4F8, 0x292B31)
    static let activeTab = color(0xFFFFFF, 0x505158)

    private static func color(_ light: Int, _ dark: Int) -> Color {
        func rgb(_ value: Int) -> NSColor {
            NSColor(srgbRed: CGFloat(value >> 16) / 255,
                    green: CGFloat((value >> 8) & 255) / 255,
                    blue: CGFloat(value & 255) / 255, alpha: 1)
        }
        return Color(nsColor: adaptive(light: rgb(light), dark: rgb(dark)))
    }

    static let accent = Color(.sRGB, red: 59.0 / 255, green: 91.0 / 255, blue: 1)
}
