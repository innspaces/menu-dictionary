import SwiftUI

/// 编辑区、空译文和已有译文使用相同的图标尺寸与对齐方式。
struct TranslationHeading: View {
    let title: LocalizedStringKey
    let icon: TablerIcon

    var body: some View {
        HStack(spacing: 7) {
            icon.sized(16)
                .foregroundStyle(.secondary)
            Text(title)
        }
    }
}
