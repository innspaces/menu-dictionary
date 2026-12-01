import Sparkle

/// 查询进度、无更新和查询错误由版本窗口显示，安装确认和安装过程沿用 Sparkle。
@MainActor
final class VersionUpdateDriver: SPUStandardUserDriver {
    var versionWindowIsOpen = false
    private var checkingFeed = false

    override func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        checkingFeed = true
    }

    override func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        checkingFeed = false
        acknowledgement()
    }

    override func showUpdateFound(with item: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        checkingFeed = false
        if state.userInitiated && !versionWindowIsOpen {
            reply(.dismiss)
        } else {
            super.showUpdateFound(with: item, state: state, reply: reply)
        }
    }

    override func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        if checkingFeed {
            checkingFeed = false
            acknowledgement()
        } else {
            super.showUpdaterError(error, acknowledgement: acknowledgement)
        }
    }
}
