import AVFoundation
import Foundation
import Observation

/// 按需下载发音并播放，同一面板内只保留一个播放任务。
@MainActor
@Observable
final class PronunciationPlayer: NSObject, @preconcurrency AVAudioPlayerDelegate {
    struct Playback {
        let url: URL
        let startedAt: Date
    }

    private(set) var playing: Playback?
    private(set) var errorMessage: String?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var player: AVAudioPlayer?

    /// 切换词音时先停止之前的播放，再解析新的音频。
    func play(_ url: URL) {
        stop()
        errorMessage = nil
        task = Task { [weak self] in
            do {
                let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
                let (data, response) = try await URLSession.shared.data(for: request)
                try Task.checkCancellation()
                guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                    throw URLError(.badServerResponse)
                }
                guard let self else { return }
                let player = try AVAudioPlayer(data: data)
                player.delegate = self
                guard player.play() else { throw URLError(.cannotDecodeContentData) }
                self.player = player
                playing = Playback(url: url, startedAt: .now)
            } catch {
                guard !Task.isCancelled else { return }
                self?.errorMessage = "暂时无法播放发音"
            }
        }
    }

    /// 关闭词条时取消下载并停止声音。
    func stop() {
        task?.cancel()
        task = nil
        player?.delegate = nil
        player?.stop()
        player = nil
        playing = nil
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        finish(player, successfully: flag)
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        finish(player, successfully: false)
    }

    /// 只清理当前播放器，避免较早的结束回调抹掉刚切换的发音状态。
    private func finish(_ player: AVAudioPlayer, successfully: Bool) {
        guard player === self.player else { return }
        stop()
        if !successfully { errorMessage = "暂时无法播放发音" }
    }
}
