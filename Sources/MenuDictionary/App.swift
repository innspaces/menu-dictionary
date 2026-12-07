import AppKit
import Carbon.HIToolbox
import SwiftUI

@main
@MainActor
struct MenuDictionaryApp {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        LegacyPreferences.migrateIfNeeded()
        let controller = MenuBarController()
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }
}

/// 管理菜单栏入口、查词面板和翻译窗口。
@MainActor
private final class MenuBarController: NSObject, NSApplicationDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let bookIcon = MenuBookIcon()
    private let client = YoudaoClient()
    private let preferences = Preferences()
    private lazy var panel = MenuBarPanel()
    private let detailWindow = LookupDetailWindow()
    private let updates = AppUpdates()
    private lazy var versionWindow = VersionInfoWindow(updates: updates)
    private var lookup: LookupModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureApplicationMenu()
        updates.start()
        guard let button = statusItem.button else { return }
        button.image = bookIcon.resting
        button.setAccessibilityLabel("轻词")
        button.toolTip = "轻词"
        button.target = self
        button.action = #selector(toggleLookup(_:))
        button.sendAction(on: [.leftMouseDown, .rightMouseDown])

        preferences.applyAppearance()
        preferences.refreshLoginStatus()
        // 启用登录启动后，冷启动只显示菜单栏图标，避免每次登录时抢焦点。
        guard !preferences.isLaunchAtLoginEnabled else { return }
        DispatchQueue.main.async { [weak self, weak button] in
            if let button { self?.showLookup(attachedTo: button) }
        }
    }

    /// 常规窗口的编辑和关闭快捷键通过系统响应链交给当前窗口。
    private func configureApplicationMenu() {
        let main = NSMenu()
        let appMenu = NSMenu(title: "轻词")
        main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = appMenu
        appMenu.addItem(withTitle: "设置…", action: #selector(showSettings(_:)), keyEquivalent: ",").target = self
        appMenu.addItem(withTitle: "退出轻词", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenu(title: "编辑")
        main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = edit
        edit.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let windows = NSMenu(title: "窗口")
        main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = windows
        windows.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = main
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let lookup { preferences.lastPanelQuery = lookup.query }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        WindowPresenter.didActivate()
        preferences.refreshLoginStatus()
    }

    /// 从访达再次打开应用时，优先聚焦正在使用的普通窗口。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if WindowPresenter.handleReopen() { return false }
        // 系统的重新打开事件可能晚于激活完成，保留最前方的设置窗口。
        if flag, let window = sender.orderedWindows.first(where: { $0.isVisible && $0.canBecomeMain }) {
            window.makeKeyAndOrderFront(nil)
            return false
        }
        if detailWindow.reopenIfPresent() { return false }
        if let button = statusItem.button {
            showLookup(attachedTo: button)
        }
        return false
    }

    /// 左键切换查词面板，右键显示设置和退出。
    @objc private func toggleLookup(_ button: NSStatusBarButton) {
        let wasVisible = panel.isVisible
        if let event = NSApp.currentEvent, event.type == .rightMouseDown {
            showSettings(nil)
        } else if panel.isVisible {
            panel.dismiss()
        } else {
            showLookup(attachedTo: button)
        }
        if !wasVisible && panel.isVisible { bookIcon.turn(on: button) }
    }

    /// 为每次打开建立新查词会话，并把平台事件转换为查词操作。
    private func showLookup(attachedTo button: NSStatusBarButton) {
        guard !panel.isVisible else { return }

        preferences.refreshLoginStatus()
        let model = LookupModel(client: client, initialQuery: preferences.lastPanelQuery) { [weak self] model, text in
            guard let self, self.lookup === model else { return }
            // 先转交会话，再收起弹层，详情窗口可以复用已返回的译文。
            self.lookup = nil
            self.panel.dismiss()
            self.detailWindow.present(model, query: text)
        }
        lookup = model
        let content = LookupView(model: model, preferences: preferences, dismissPanel: { [weak self] in self?.panel.dismiss() }) { [weak self] in
            guard let self else { return }
            self.panel.dismiss()
            self.detailWindow.showMainWindow(client: self.client)
        } onShowVersionInfo: { [weak self] in
            self?.panel.dismiss()
            self?.versionWindow.show()
        }

        panel.present(
            content.environmentObject(updates),
            title: "轻词查词",
            under: button,
            width: LookupView.width,
            shouldFitContent: { model.showsMenu || model.hasDisplayContent }
        ) { [weak self] event in
            self?.handleLookupKey(event) == true
        } onDismiss: { [weak self] in
            if let self, let button = self.statusItem.button { self.bookIcon.reset(on: button) }
            self?.preferences.lastPanelQuery = model.query
            self?.lookup?.cancel()
            self?.lookup = nil
        }
    }

    /// 处理查词面板的方向键、退出键和设置快捷键。
    private func handleLookupKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if event.charactersIgnoringModifiers == ",", modifiers == .command {
            showSettings(nil)
            return true
        }
        guard modifiers.isEmpty else { return false }
        switch Int(event.keyCode) {
        case kVK_Escape:
            panel.dismiss()
            return true
        case kVK_UpArrow:
            return lookup?.moveSelection(by: -1) == true
        case kVK_DownArrow:
            return lookup?.moveSelection(by: 1) == true
        default:
            return false
        }
    }

    /// 设置快捷键和右键菜单共用空输入面板里的设置项。
    @objc private func showSettings(_ sender: Any?) {
        preferences.refreshLoginStatus()
        if panel.isVisible {
            lookup?.showMenu()
        } else if let button = statusItem.button {
            showLookup(attachedTo: button)
        }
    }
}
