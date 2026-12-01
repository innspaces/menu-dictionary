import Combine
import Sparkle

/// 整个应用共用一个更新会话，菜单和版本窗口订阅同一份状态。
@MainActor
final class AppUpdates: NSObject, ObservableObject, @preconcurrency SPUStandardUserDriverDelegate, SPUUpdaterDelegate {
    enum Status: Equatable {
        case idle, checking, current, ahead
        case available(String), unavailable(String), failed(String)
    }

    @Published private(set) var canCheck = false
    @Published private(set) var automaticChecks = false
    @Published private(set) var status = Status.idle
    var availableVersion: String? {
        if case let .available(version) = status { return version }
        return nil
    }
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: self, userDriverDelegate: self
    )

    func start() {
        controller.startUpdater()
        let updater = controller.updater
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        updater.publisher(for: \.automaticallyChecksForUpdates).assign(to: &$automaticChecks)
    }

    /// 查询签名清单，只在用户选择安装时进入 Sparkle 的交互流程。
    func check() {
        let updater = controller.updater
        if updater.sessionInProgress {
            if status == .idle { status = .checking }
            return
        }
        guard canCheck else {
            status = .failed("更新服务暂不可用")
            return
        }
        status = .checking
        updater.checkForUpdateInformation()
    }

    func install() {
        guard availableVersion != nil, canCheck else { return }
        controller.checkForUpdates(nil)
    }

    func setAutomaticChecks(_ enabled: Bool) {
        controller.updater.automaticallyChecksForUpdates = enabled
    }

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func updater(_ updater: SPUUpdater, didFindValidUpdate update: SUAppcastItem) {
        status = .available(update.displayVersionString)
    }

    /// Sparkle 会把没有可用更新也作为错误返回，只有版本相同才显示绿色确认。
    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
        let error = error as NSError
        let code = error.userInfo[SPUNoUpdateFoundReasonKey] as? NSNumber
        switch code.flatMap({ SPUNoUpdateFoundReason(rawValue: $0.int32Value) }) {
        case .onLatestVersion: status = .current
        case .onNewerThanLatestVersion: status = .ahead
        default: status = .unavailable(error.localizedRecoverySuggestion ?? error.localizedDescription)
        }
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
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
