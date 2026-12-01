import Combine
import Sparkle

/// 整个应用共用一个更新会话，菜单和版本窗口订阅同一份状态。
@MainActor
final class AppUpdates: NSObject, ObservableObject, @preconcurrency SPUStandardUserDriverDelegate, SPUUpdaterDelegate {
    enum Status: Equatable {
        case idle, checking, current, ahead
        case available(String), unavailable(String), failed(String)
    }

    @Published private(set) var automaticChecks = false
    @Published private(set) var status = Status.idle
    var availableVersion: String? {
        if case let .available(version) = status { return version }
        return nil
    }
    private lazy var driver = VersionUpdateDriver(hostBundle: .main, delegate: self)
    private lazy var updater = SPUUpdater(
        hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: self
    )
    private var pendingPresentation = false
    private var readinessObservation: AnyCancellable?

    func start() {
        do {
            try updater.start()
        } catch {
            status = .failed(error.localizedDescription)
            return
        }
        // 后台会话可能正在下载或准备安装，等它可以交互时再将同一个提示带到前台。
        readinessObservation = updater.publisher(for: \.canCheckForUpdates)
            .filter { $0 }
            .sink { [weak self] _ in
                Task { @MainActor in self?.presentPendingUpdate() }
            }
        updater.publisher(for: \.automaticallyChecksForUpdates).assign(to: &$automaticChecks)
    }

    /// 从版本窗口发起一次交互式查询，发现新版时直接进入安装确认。
    func check() {
        driver.versionWindowIsOpen = true
        if updater.sessionInProgress {
            pendingPresentation = true
            presentPendingUpdate()
            if status == .idle { status = .checking }
            return
        }
        guard updater.canCheckForUpdates else {
            status = .failed("更新服务暂不可用")
            return
        }
        status = .checking
        updater.checkForUpdates()
    }

    func versionWindowDidClose() {
        driver.versionWindowIsOpen = false
        pendingPresentation = false
    }

    private func presentPendingUpdate() {
        guard pendingPresentation, availableVersion != nil, updater.canCheckForUpdates else { return }
        pendingPresentation = false
        updater.checkForUpdates()
    }

    func setAutomaticChecks(_ enabled: Bool) {
        updater.automaticallyChecksForUpdates = enabled
    }

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func updater(_ updater: SPUUpdater, didFindValidUpdate update: SUAppcastItem) {
        status = .available(update.displayVersionString)
    }

    /// Sparkle 会把没有可用更新也作为错误返回，只有版本相同才显示绿色确认。
    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
        let error = error as NSError
        pendingPresentation = false
        let code = error.userInfo[SPUNoUpdateFoundReasonKey] as? NSNumber
        switch code.flatMap({ SPUNoUpdateFoundReason(rawValue: $0.int32Value) }) {
        case .onLatestVersion: status = .current
        case .onNewerThanLatestVersion: status = .ahead
        default: status = .unavailable(error.localizedRecoverySuggestion ?? error.localizedDescription)
        }
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        if error != nil || availableVersion == nil { pendingPresentation = false }
        guard status == .checking else { return }
        status = error.map { .failed($0.localizedDescription) } ?? .idle
    }

    /// 安装提示被系统恢复时，同步菜单里的版本号。
    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        status = .available(update.displayVersionString)
    }

    func standardUserDriverWillFinishUpdateSession() {
        if availableVersion != nil { status = .idle }
    }
}
