import SwiftUI

/// 仅打包轻词用到的 Tabler Outline 图标。模板图像按当前按钮的前景色绘制。
enum TablerIcon: String, View, CaseIterable {
    case plug, vocabulary, search, sun, moon, contrast, power, logout, circle, copy, volume
    case clear = "x"
    case language
    case desktop = "device-desktop"
    case mainWindow = "app-window"
    case externalLink = "external-link"
    case checked = "circle-check"
    case alignLeft = "align-left"
    case enter = "corner-down-left"
    case info = "info-circle"
    case volumeBody = "volume-body"
    case volumeInnerWave = "volume-inner-wave"
    case volumeOuterWave = "volume-outer-wave"

    @MainActor private static let images: [Self: NSImage] = Dictionary(uniqueKeysWithValues: allCases.map { icon in
        let bundle = Bundle.main.url(forResource: "Tabler", withExtension: nil) == nil ? Bundle.module : Bundle.main
        guard let url = bundle.url(forResource: icon.rawValue, withExtension: "svg", subdirectory: "Tabler"),
              let image = NSImage(contentsOf: url) else { preconditionFailure("Missing Tabler icon: \(icon.rawValue)") }
        image.isTemplate = true
        return (icon, image)
    })

    @MainActor var image: NSImage { Self.images[self]! }

    var body: some View {
        Image(nsImage: image)
            .renderingMode(.template)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .accessibilityHidden(true)
    }

    func sized(_ size: CGFloat) -> some View {
        self.frame(width: size, height: size)
    }
}
