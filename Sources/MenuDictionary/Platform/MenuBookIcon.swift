import AppKit

/// 菜单栏保留原生模板图标的着色与点击区域。翻页只更新图像，结束后恢复 Tabler 原图。
@MainActor
final class MenuBookIcon {
    let resting: NSImage
    private lazy var frames = (1..<16).map { pageFrame(progress: Double($0) / 16) }
    private var animation: Task<Void, Never>?

    init() {
        resting = TablerIcon.vocabulary.image.copy() as! NSImage
        resting.size = NSSize(width: 19, height: 19)
        resting.isTemplate = true
    }

    func turn(on button: NSStatusBarButton) {
        reset(on: button)
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        animation = Task { [weak button, frames, resting] in
            for frame in frames {
                guard !Task.isCancelled else { return }
                if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { break }
                button?.image = frame
                do { try await Task.sleep(for: .milliseconds(24)) } catch { return }
            }
            button?.image = resting
        }
    }

    func reset(on button: NSStatusBarButton) {
        animation?.cancel()
        animation = nil
        button.image = resting
    }

    /// 纸页绕书脊向左翻，外沿在经过书脊时略微抬高。坐标沿用原图的 24 点画布。
    private func pageFrame(progress: Double) -> NSImage {
        let angle = .pi * (1 - cos(.pi * progress)) / 2
        let width = 8.6 * cos(angle)
        let lift = 2.3 * sin(angle)
        let edge = 12 + width
        let image = NSImage(size: resting.size, flipped: true) { [resting] bounds in
            resting.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            defer { context.restoreGState() }
            context.scaleBy(x: bounds.width / 24, y: bounds.height / 24)
            let page = CGMutablePath()
            page.move(to: CGPoint(x: 12, y: 5))
            page.addQuadCurve(to: CGPoint(x: edge, y: 3 - lift), control: CGPoint(x: 12 + width * 0.45, y: 2.5 - lift))
            page.addLine(to: CGPoint(x: edge, y: 19 - lift))
            page.addQuadCurve(to: CGPoint(x: 12, y: 21), control: CGPoint(x: 12 + width * 0.4, y: 18 - lift))
            page.closeSubpath()
            context.saveGState()
            context.addPath(page)
            context.clip()
            context.clear(CGRect(x: 0, y: 0, width: 24, height: 24))
            context.restoreGState()
            context.setStrokeColor(NSColor.black.cgColor)
            context.setLineJoin(.round)
            context.setLineWidth(1.6)
            context.addPath(page)
            context.strokePath()
            return true
        }
        image.isTemplate = true
        return image
    }
}
