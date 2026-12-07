import SwiftUI

/// 侧栏和系统菜单共用模板图标，选中时由所在容器提供前景色。
struct EngineIcon: View {
    let engine: Engine?
    let selected: Bool

    private static let brands: [String: NSImage] = {
        let bundle = Bundle.main.url(forResource: "Brands", withExtension: nil) == nil ? Bundle.module : Bundle.main
        var images: [String: NSImage] = [:]
        for (id, name) in ["openai": "openai", "anthropic": "claude", "deepseek": "deepseek"] {
            guard let url = bundle.url(forResource: name, withExtension: "svg", subdirectory: "Brands"),
                  let image = NSImage(contentsOf: url) else { continue }
            image.isTemplate = true
            images[id] = image
        }
        return images
    }()

    static func image(_ engine: Engine?) -> NSImage {
        guard let engine else { return TablerIcon.vocabulary.image }
        return brands[engine.id] ?? TablerIcon.plug.image
    }

    private var tint: Color {
        if selected { return .white }
        switch engine?.id {
        case "anthropic": return Color(red: 0.86, green: 0.47, blue: 0.32)
        case "deepseek": return Color(red: 0.27, green: 0.52, blue: 1)
        default: return .primary
        }
    }

    var body: some View {
        Image(nsImage: Self.image(engine)).renderingMode(.template)
            .resizable().scaledToFit().frame(width: 18, height: 18)
            .foregroundStyle(tint).accessibilityHidden(true)
    }
}
