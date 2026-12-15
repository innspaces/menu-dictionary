import SwiftUI

/// 用同一个 Tabler 喇叭轮廓逐层显示两道声波；仅在实际发声期间刷新。
struct PronunciationButton: View {
    static let textSpacing: CGFloat = 10

    let label: String
    let url: URL
    let playback: PronunciationPlayer
    var accentTitle: String? = nil
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var active: Bool { playback.playing == url }

    var body: some View {
        Button { playback.play(url) } label: {
            HStack(spacing: 6) {
                if let accentTitle {
                    Text(accentTitle).font(.system(size: 14, weight: .medium))
                }
                waves
            }
            .foregroundStyle(hovering || active ? AppTheme.accentText : .secondary)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: active)
            .padding(.horizontal, accentTitle == nil ? 5 : 7)
            .frame(height: 30)
            .background(AppTheme.selection.opacity(hovering || active ? 1 : 0), in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(SpeakerPressStyle(reduceMotion: reduceMotion))
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
        .accessibilityValue(!active ? "" : "正在播放")
    }

    private var waves: some View {
        ZStack {
            if active, !reduceMotion {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
                    let elapsed = playback.playbackTime
                    ZStack {
                        TablerIcon.volumeBody.sized(20)
                        TablerIcon.volumeInnerWave.sized(20).opacity(waveOpacity(at: elapsed))
                        TablerIcon.volumeOuterWave.sized(20).opacity(waveOpacity(at: elapsed - 0.14))
                    }
                }
                .transition(.opacity)
            } else {
                TablerIcon.volume.sized(20)
                    .transition(.opacity)
            }
        }
        .frame(width: 20, height: 20)
    }

    /// 两道声波沿同一节奏依次亮起，下载等待期间保持静止。
    private func waveOpacity(at elapsed: TimeInterval) -> Double {
        let phase = max(0, elapsed) / 0.76
        return 0.16 + 0.84 * (1 - cos(phase * 2 * .pi)) / 2
    }
}

private struct SpeakerPressStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.88 : 1)
            .animation(reduceMotion ? nil : .snappy(duration: 0.13), value: configuration.isPressed)
    }
}
