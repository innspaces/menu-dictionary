import SwiftUI

/// 使用系统动态分隔色和一个物理像素，适应浅色、深色与高对比度设置。
struct MenuSeparator: View {
    @Environment(\.displayScale) private var scale
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor).opacity(contrast == .increased ? 1 : 0.65))
            .frame(height: 1 / scale)
            .accessibilityHidden(true)
    }
}
