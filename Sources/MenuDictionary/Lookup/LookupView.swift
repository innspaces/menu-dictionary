import SwiftUI

/// 让菜单和联想按内容取高，词条保留独立滚动区。所有状态共用顶部输入框。
struct LookupView: View {
    static let width: CGFloat = 308
    private let readingHeight: CGFloat = 388
    let model: LookupModel
    let preferences: Preferences
    let dismissPanel: () -> Void
    let onShowMainWindow: () -> Void
    let onShowVersionInfo: () -> Void
    @State private var lastResultHeight: CGFloat = 0
    @FocusState private var searchFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var showsDetail: Bool {
        if case .result = model.content { return true }
        return false
    }

    var body: some View {
        VStack(spacing: 8) {
            LookupSearchField(
                query: Binding(get: { model.panelQuery }, set: { model.updateQuery($0) }),
                focus: $searchFocused,
                onSubmit: model.submit
            )
            .fixedSize(horizontal: false, vertical: true)
            if model.showsMenu || model.hasDisplayContent {
                result
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        if height > 0 { lastResultHeight = height }
                    }
            } else {
                // 原生玻璃也会读取内容的理想高度，请求期间保留刚才已经显示的空间。
                Color.clear.frame(height: lastResultHeight)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .padding(10)
        .frame(maxHeight: .infinity, alignment: .top)
        .defaultFocus($searchFocused, true)
        .onAppear { searchFocused = true }
    }

    @ViewBuilder
    private var result: some View {
        if model.showsMenu {
            let menu = SettingsView(preferences: preferences, dismissPanel: dismissPanel, onShowMainWindow: onShowMainWindow, onShowVersionInfo: onShowVersionInfo)
            ViewThatFits(in: .vertical) {
                menu.fixedSize(horizontal: false, vertical: true)
                ScrollView { menu }
            }
        } else if model.content.suggestions != nil || showsDetail {
            let entries = model.content.suggestions
            let height = entries.map { CGFloat($0.count) * SuggestionList.rowHeight } ?? readingHeight
            // 只有输入框下方的内容交叠过渡；面板按最终高度定位一次。
            ZStack(alignment: .topLeading) {
                if let entries {
                    ScrollViewReader { proxy in
                        ScrollView {
                            SuggestionList(entries: entries, selectedIndex: model.selectedIndex) { suggestion in
                                model.open(suggestion)
                                searchFocused = true
                            }
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .onChange(of: model.selectedIndex) { _, index in
                            if let index { proxy.scrollTo(index) }
                        }
                    }
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
                } else {
                    LookupResponseView(model: model)
                        .transition(.asymmetric(insertion: .opacity, removal: .identity))
                        .zIndex(1)
                }
            }
            .animation(showsDetail && !reduceMotion ? .easeOut(duration: 0.13) : nil, value: showsDetail)
            .frame(idealHeight: height, maxHeight: height, alignment: .topLeading)
            .clipped()
        } else {
            LookupResponseView(model: model)
        }
    }
}
