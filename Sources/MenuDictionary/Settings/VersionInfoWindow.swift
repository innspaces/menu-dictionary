import SwiftUI

@MainActor
final class VersionInfoWindow {
    private let window: NSWindow
    private let updates: AppUpdates

    init(updates: AppUpdates) {
        self.updates = updates
        let controller = NSHostingController(rootView: VersionInfoView(updates: updates))
        window = NSWindow(contentViewController: controller)
        window.styleMask = [.titled, .closable]
        window.title = "版本信息"
        window.titlebarSeparatorStyle = .none
        window.isReleasedWhenClosed = false
        window.center()
    }

    func show() {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        updates.check()
    }
}

private struct VersionInfoView: View {
    @ObservedObject var updates: AppUpdates
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    private let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 4) {
                    Text("轻词").font(.title2.bold())
                    Text("版本 \(version)（构建 \(build)）").foregroundStyle(.secondary)
                }
            }
            MenuSeparator()
            SettingsSwitchRow(title: "自动检查更新", isOn: Binding(get: { updates.automaticChecks }, set: { updates.setAutomaticChecks($0) }))
            HStack {
                statusText.font(.callout)
                Spacer()
                Button(updates.availableVersion == nil ? "检查更新" : "更新…") {
                    if updates.availableVersion != nil { updates.install() } else { updates.check() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!updates.canCheck || updates.status == .checking)
            }
        }
        .tint(AppTheme.accent)
        .padding(20)
        .frame(width: 320)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var statusText: some View {
        switch updates.status {
        case .idle: EmptyView()
        case .checking: Text("正在检查更新…").foregroundStyle(.secondary)
        case .current: Text("已是最新版本").foregroundStyle(.green)
        case .ahead: Text("当前版本高于发布版").foregroundStyle(.secondary)
        case .available(let version): Text("发现新版本 \(version)")
        case .unavailable(let reason): Text("暂无适用的更新").help(reason)
        case .failed(let reason): Text("检查失败，请重试").help(reason)
        }
    }
}
