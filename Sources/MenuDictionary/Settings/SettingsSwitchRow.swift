import SwiftUI

/// 标签和行内空白可点击，右侧原生开关负责拖动、键盘和辅助功能。
struct SettingsSwitchRow: View {
    let title: String
    var icon: TablerIcon?
    @Binding var isOn: Bool
    var horizontalInset: CGFloat = 0
    var minHeight: CGFloat?

    var body: some View {
        HStack(spacing: 10) {
            if let icon { icon.sized(18).allowsHitTesting(false) }
            Text(title).accessibilityHidden(true).allowsHitTesting(false)
            Spacer(minLength: 0)
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
        }
        .padding(.horizontal, horizontalInset)
        .frame(minHeight: minHeight)
        .background {
            Color.clear.contentShape(.rect)
                .onTapGesture { isOn.toggle() }
                .accessibilityHidden(true)
        }
    }
}
