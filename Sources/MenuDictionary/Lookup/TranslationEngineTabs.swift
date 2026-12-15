import SwiftUI

/// 标签保留在阅读区标题上，缓存命中、流式输出和错误提示只替换下面的内容。
struct TranslationEngineTabs: View {
    let model: LookupModel
    let engines: [Engine?]
    @Namespace private var selection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered: String?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 2) {
                ForEach(engines, id: \.?.id) { engine in
                    tab(engine)
                }
            }
            .fixedSize()
            .padding(3)
            .background(.primary.opacity(0.045), in: .rect(cornerRadius: 9))
            .overlay {
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(.primary.opacity(0.12))
                    .allowsHitTesting(false)
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: model.displayedEngineID)

            // 自定义引擎很多或名字很长时，保留完整的可选列表。
            Menu {
                ForEach(engines, id: \.?.id) { engine in
                    Button {
                        model.compareTranslation(using: engine)
                    } label: {
                        if engine?.id == model.displayedEngineID {
                            Label(engine?.name ?? "有道", systemImage: "checkmark")
                        } else {
                            Text(verbatim: engine?.name ?? "有道")
                        }
                    }
                    .disabled(engine == nil && !model.supportsYoudaoComparison)
                }
            } label: {
                Text(verbatim: engines.compactMap { $0 }.first { $0.id == model.displayedEngineID }?.name ?? "有道")
                    .lineLimit(1)
            }
            .frame(maxWidth: 136)
            .help("临时对照当前译文，不更改默认引擎")
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("切换译文引擎")
    }

    private func tab(_ engine: Engine?) -> some View {
        let title = engine?.name ?? "有道"
        let active = engine?.id == model.displayedEngineID
        let disabled = engine == nil && !model.supportsYoudaoComparison
        return Button {
            model.compareTranslation(using: engine)
        } label: {
            Text(verbatim: title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(active ? .primary : .secondary)
                .lineLimit(1)
                .padding(.horizontal, 11)
                .frame(height: 26)
                .background {
                    if active {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(AppTheme.activeTab)
                            .shadow(color: .black.opacity(0.13), radius: 1.5, y: 1)
                            .matchedGeometryEffect(id: "active", in: selection)
                    } else if hovered == title {
                        RoundedRectangle(cornerRadius: 6).fill(.primary.opacity(0.06))
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hovered = title } else if hovered == title { hovered = nil }
        }
        .disabled(disabled)
        .accessibilityIdentifier("translation.engine." + (engine?.id ?? "youdao"))
        .accessibilityAddTraits(active ? .isSelected : [])
        .help(disabled ? "有道暂不支持所选语言" : "临时查看\(title)的译文，不更改默认引擎")
    }
}
