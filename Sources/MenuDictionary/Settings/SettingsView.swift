import ServiceManagement
import SwiftUI

/// 空输入时直接显示全部偏好和退出项，共用菜单栏面板的可用宽度。
struct SettingsView: View {
    @Bindable var preferences: Preferences
    let onShowMainWindow: () -> Void
    let onShowVersionInfo: () -> Void
    @EnvironmentObject private var updates: AppUpdates

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            MenuActionRow("显示主窗口", icon: .mainWindow, action: onShowMainWindow)
                .accessibilityIdentifier("settings.mainWindow")
            MenuSeparator().padding(.horizontal, 8)
            HStack(spacing: 10) {
                TablerIcon.contrast.sized(18)
                Text("外观")
                Spacer(minLength: 8)
                HStack(spacing: 2) {
                    ForEach(Preferences.Appearance.allCases, id: \.self) { appearance in
                        let active = preferences.appearance == appearance
                        Button {
                            preferences.appearance = appearance
                        } label: {
                            appearance.symbol.sized(16)
                                .foregroundStyle(active ? Color.white : .primary)
                                .frame(width: 30, height: 24)
                                .background(active ? AppTheme.accent : Color.clear, in: .rect(cornerRadius: 6))
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .help(appearance.title)
                        .accessibilityLabel(appearance.title)
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }
                .padding(2)
                .background(.primary.opacity(0.06), in: .rect(cornerRadius: 8))
                .accessibilityElement(children: .contain)
                .accessibilityLabel("外观")
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 38)

            MenuSeparator().padding(.horizontal, 8)
            MenuActionRow("登录时启动", icon: .power, checked: preferences.isLaunchAtLoginRegistered) {
                preferences.setLaunchAtLogin(!preferences.isLaunchAtLoginRegistered)
            }
            .accessibilityIdentifier("settings.login")

            if preferences.loginStatus == .requiresApproval {
                MenuActionRow("打开登录项设置", icon: .externalLink) {
                    SMAppService.openSystemSettingsLoginItems()
                }
            }
            if let message = preferences.loginError {
                Text("无法更新登录项（\(message)）")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
            }

            MenuSeparator().padding(.horizontal, 8)
            MenuActionRow(updates.availableVersion.map { "查看版本信息 · \($0) 可更新" } ?? "查看版本信息", icon: .info, action: onShowVersionInfo)
                .accessibilityIdentifier("settings.version")
            MenuActionRow("退出轻词", icon: .logout) {
                NSApp.terminate(nil)
            }
            .accessibilityIdentifier("settings.quit")
        }
        .font(.system(size: 14))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 整行响应点击与悬停，开关类菜单项在尾部显示其实际状态。
private struct MenuActionRow: View {
    let title: String
    let icon: TablerIcon
    let checked: Bool?
    let action: () -> Void
    @State private var hovering = false

    init(_ title: String, icon: TablerIcon, checked: Bool? = nil, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.checked = checked
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                icon.sized(18)
                    .accessibilityHidden(true)
                Text(title)
                Spacer(minLength: 10)
                if let checked {
                    (checked ? TablerIcon.checked : .circle).sized(16)
                        .foregroundStyle(checked ? AppTheme.accent : .secondary)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            .background(.primary.opacity(hovering ? 0.09 : 0), in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityValue(checked.map { $0 ? "已开启" : "已关闭" } ?? "")
    }
}
