import SwiftUI

struct TranslationBar: View {
    let model: LookupModel
    @Binding var pinnedSource: NSRange?
    let hint: String?

    private var translation: TextTranslation? {
        guard model.resultQuery == model.query, case .result(.translation(let result)) = model.content else { return nil }
        return result
    }

    var body: some View {
        let choices = model.translationEngines
        let hasTabs = choices.count > 1
        HStack(spacing: 8) {
            TargetHeading(model: model).fixedSize()
            if pinnedSource != nil {
                Button { pinnedSource = nil } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "pin.fill")
                        Text(hint ?? "已锁定").lineLimit(1)
                        TablerIcon.clear.sized(11)
                    }
                }
                .font(.caption)
                .foregroundStyle(AppTheme.accentText)
                .buttonStyle(.plain)
                .help("取消锁定")
                .accessibilityLabel("取消锁定")
            } else if let translation, translation.alignment.source.count > 1, !hasTabs || hint != nil {
                ViewThatFits(in: .horizontal) {
                    Text(hint ?? "悬停对照，单击锁定").font(.caption).foregroundStyle(.secondary).fixedSize()
                    Color.clear.frame(width: 0, height: 0)
                }
            }
            Spacer(minLength: 0)
            if let translation {
                CopyTranslationButton(text: translation.translation, showsLabel: !hasTabs)
                    .id(model.resultRevision)
            }
            if hasTabs {
                TranslationEngineTabs(model: model, engines: choices)
            }
        }
        .frame(minHeight: hasTabs ? 32 : 26)
    }
}

/// 编辑区、空译文和已有译文使用相同的图标尺寸与对齐方式。
struct TranslationHeading: View {
    let title: LocalizedStringKey
    let icon: TablerIcon

    var body: some View {
        HStack(spacing: 7) {
            icon.sized(16)
                .foregroundStyle(.secondary)
            Text(title)
        }
    }
}

/// 空白、翻译中和完成后都允许切换目标语言。
struct TargetHeading: View {
    let model: LookupModel

    var body: some View {
        HStack(spacing: 8) {
            TranslationHeading(title: "译文", icon: .language)
                .font(.headline)
                .foregroundStyle(.secondary)
            LanguageMenu(model: model, side: .target)
            if model.usesYoudao && model.direction.viaChinese {
                Text("经中文转译").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// 两个方向共用菜单，自动项同时标明当前识别或推导出的语言。
struct LanguageMenu: View {
    enum Side { case source, target }

    let model: LookupModel
    let side: Side

    private var selection: PassageLanguage? {
        side == .source ? model.sourceOverride : model.target
    }

    private var automaticTitle: String {
        if side == .source {
            guard let code = model.detectedSource else { return "自动" }
            return "自动（" + PassageLanguage.sourceTitle(for: code) + "）"
        }
        return "自动（" + PassageDirection(source: model.direction.source, target: nil).target.title + "）"
    }

    private func title(_ language: PassageLanguage) -> String {
        side == .source ? language.sourceTitle : language.title
    }

    private var label: String {
        if let selection { return title(selection) }
        return side == .source ? automaticTitle : model.direction.target.title
    }

    var body: some View {
        Menu {
            option(nil, title: automaticTitle)
            Divider()
            ForEach(PassageLanguage.allCases, id: \.self) { language in
                option(language, title: title(language))
                    .disabled(model.usesYoudao && !language.supportsYoudao)
            }
        } label: {
            Text(label)
                .font(.headline)
                .foregroundStyle(AppTheme.accentText)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel(side == .source ? "原文语言" : "目标语言")
        .accessibilityValue(label)
        .help("切换后自动重新翻译")
    }

    private func option(_ value: PassageLanguage?, title: String) -> some View {
        Button {
            switch side {
            case .source: model.selectSource(value)
            case .target: model.selectTarget(value)
            }
        } label: {
            if selection == value {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }
}
