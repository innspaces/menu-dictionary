import SwiftUI

@MainActor
final class VersionInfoWindow {
    private let window: NSWindow

    init(updates: AppUpdates) {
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
            Toggle("自动检查更新", isOn: Binding(get: { updates.automaticChecks }, set: { updates.setAutomaticChecks($0) }))
                .toggleStyle(.switch)
            HStack {
                if let latest = updates.availableVersion {
                    Text("可更新至 \(latest)").foregroundStyle(.secondary)
                }
                Spacer()
                Button("检查更新…", action: updates.check)
                    .buttonStyle(.borderedProminent)
                    .disabled(!updates.canCheck)
            }
        }
        .tint(AppTheme.accent)
        .padding(20)
        .frame(width: 320)
        .fixedSize(horizontal: false, vertical: true)
    }
}
