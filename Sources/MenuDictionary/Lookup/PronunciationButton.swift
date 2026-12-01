import SwiftUI

/// 用同一个 Tabler 喇叭轮廓逐层显示两道声波；仅在实际发声期间刷新。
struct PronunciationButton: View {
    static let textSpacing: CGFloat = 10

    let label: String
    let url: URL
    let playback: PronunciationPlayer
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let frames: [TablerIcon] = [.volumeBody, .volumeInnerWave, .volume]
    private static let frameDuration = 0.22

    private var startedAt: Date? {
        guard let playing = playback.playing, playing.url == url else { return nil }
        return playing.startedAt
    }

    var body: some View {
        Button { playback.play(url) } label: {
            Group {
                if let startedAt, !reduceMotion {
                    TimelineView(.periodic(from: startedAt, by: Self.frameDuration)) { context in
                        let elapsed = max(0, context.date.timeIntervalSince(startedAt))
                        let frame = Int((elapsed / Self.frameDuration).rounded()) % Self.frames.count
                        Self.frames[frame].sized(20)
                    }
                } else {
                    TablerIcon.volume.sized(20)
                }
            }
            .foregroundStyle(hovering || startedAt != nil ? AppTheme.accent : .secondary)
            .frame(width: 30, height: 28)
            .background(AppTheme.accent.opacity(hovering ? 0.14 : 0), in: .rect(cornerRadius: 6))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
        .accessibilityValue(startedAt == nil ? "" : "正在播放")
    }
}
