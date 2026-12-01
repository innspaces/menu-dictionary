import AppKit
import Observation
import ServiceManagement

/// 持久化轻词的外观偏好，从 macOS 读取实际的登录项状态。
@MainActor
@Observable
final class Preferences {
    enum Appearance: String, CaseIterable {
        case system, light, dark

        var title: String {
            switch self {
            case .system: "跟随系统"
            case .light: "浅色"
            case .dark: "深色"
            }
        }

        var symbol: TablerIcon {
            switch self {
            case .system: .desktop
            case .light: .sun
            case .dark: .moon
            }
        }

        var nativeAppearance: NSAppearance? {
            switch self {
            case .system: nil
            case .light: NSAppearance(named: .aqua)
            case .dark: NSAppearance(named: .darkAqua)
            }
        }
    }

    private static let appearanceKey = "lookupAppearance"
    var lastPanelQuery: String {
        get { UserDefaults.standard.string(forKey: "lastPanelQuery") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "lastPanelQuery") }
    }
    private(set) var loginStatus: SMAppService.Status = .notRegistered
    var loginError: String?
    var appearance: Appearance {
        didSet {
            UserDefaults.standard.set(appearance.rawValue, forKey: Self.appearanceKey)
            applyAppearance()
        }
    }

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.appearanceKey)
        appearance = saved.flatMap(Appearance.init(rawValue:)) ?? .system
    }

    var isLaunchAtLoginEnabled: Bool { loginStatus == .enabled }
    var isLaunchAtLoginRegistered: Bool { isLaunchAtLoginEnabled || loginStatus == .requiresApproval }

    /// 统一应用玻璃面板、文字和设置窗口的外观。
    func applyAppearance() {
        NSApp.appearance = appearance.nativeAppearance
    }

    /// 同步系统设置中的变更，避免用本地开关推断登录项状态。
    func refreshLoginStatus() {
        loginStatus = SMAppService.mainApp.status
    }

    /// 让 macOS 注册或移除轻词登录项，并读取操作后的状态。
    func setLaunchAtLogin(_ enabled: Bool) {
        refreshLoginStatus()
        guard enabled != isLaunchAtLoginRegistered else { return }

        loginError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            loginError = error.localizedDescription
        }
        refreshLoginStatus()
    }
}
