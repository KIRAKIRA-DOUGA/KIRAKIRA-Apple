import SwiftUI
import UIKit

struct VideoDetailTabs<Info: View>: View {
    let videoId: Int
    let showsInfoTab: Bool
    let addsTopPadding: Bool
    let commentViewModel: CommentViewModel
    let danmakuViewModel: DanmakuViewModel
    @Bindable var pageState: VideoDetailPageState
    let isPresented: Bool
    var pull: VideoPullDismissal? = nil
    var canSwipeBack: Bool = false
    var onSwipeBack: (() -> Void)? = nil
    var onOpenUser: (Int) -> Void = { _ in }
    @ViewBuilder let info: (_ isActive: Bool) -> Info
    @Environment(AppServices.self) private var services
    @Environment(\.locale) private var locale
    @State private var pickerHeight: CGFloat = 0
    @State private var pickerEdge = UIScrollEdgeElementContainerInteraction()
    @State private var backDriver = VideoHorizontalBackDriver()

    private struct Layout: Equatable {
        let pickerHeight: CGFloat
        let isPresented: Bool
        let locale: Locale
    }

    private var leadingBackHandler: PagerLeadingBackHandler? {
        guard let pull, let onSwipeBack else { return nil }
        return PagerLeadingBackHandler(
            isEnabled: canSwipeBack,
            shouldBegin: { pan, isRightToLeft in
                backDriver.pull = pull
                backDriver.onCommit = onSwipeBack
                return backDriver.shouldBegin(pan, isRightToLeft: isRightToLeft)
            },
            shouldRecognizeSimultaneously: { pan, other in
                backDriver.shouldRecognizeSimultaneously(pan, with: other)
            },
            handleAction: { pan, isRightToLeft in
                backDriver.pull = pull
                backDriver.onCommit = onSwipeBack
                backDriver.handleAction(pan, isRightToLeft: isRightToLeft)
            }
        )
    }

    var body: some View {
        let tabSelection = Binding(
            get: { pageState.activeTab(showsInfoTab: showsInfoTab) },
            set: { pageState.select($0, showsInfoTab: showsInfoTab) }
        )
        let tabs: [VideoDetailTab] = showsInfoTab ? [.info, .comments, .danmakus] : [.comments, .danmakus]

        PageViewController(
            tabs: tabs, selection: tabSelection,
            layout: Layout(pickerHeight: pickerHeight, isPresented: isPresented, locale: locale),
            pickerEdge: pickerEdge,
            leadingBackHandler: leadingBackHandler
        ) { [pickerHeight, services, locale] tab, selected in
            page(tab, isActive: isPresented && selected)
                .safeAreaBar(edge: .top) {
                    // Reserve the fixed picker's actual height inside this page's scroll-edge context.
                    VStack(spacing: 8) {
                        Color.clear.frame(height: pickerHeight).allowsHitTesting(false)
                        if tab == .comments { commentActions }
                    }
                }
                .scrollEdgeEffectHidden(false, for: .top)
                .scrollEdgeEffectStyle(.soft, for: .top)
                .environment(services)
                .environment(\.locale, locale)
        }
        .id(tabs)
        .id(ObjectIdentifier(pageState))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(.container, edges: .bottom)
        .overlay(alignment: .top) {
            PickerEdgeContainer(interaction: pickerEdge) {
                PagePicker(title: .videoTabPicker, tabs: tabs, selection: tabSelection) { tab in
                    switch tab {
                    case .info: .videoTabInfo
                    case .comments: .videoTabComment
                    case .danmakus: .videoTabDanmaku
                    }
                }
                .environment(\.locale, locale)
            }
            .padding(.top, addsTopPadding ? 8 : nil)
            .padding(.horizontal)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { pickerHeight = $0 }
        }
    }

    @ViewBuilder
    private func page(_ tab: VideoDetailTab, isActive: Bool) -> some View {
        switch tab {
        case .info:
            info(isActive)
        case .comments:
            CommentsView(
                videoId: videoId, commentViewModel: commentViewModel, sendContent: $pageState.commentDraft,
                scrollState: pageState.commentsScroll, isActive: isActive, onOpenUser: onOpenUser
            )
        case .danmakus:
            DanmakuView(
                videoId: videoId, danmakuViewModel: danmakuViewModel,
                scrollState: pageState.danmakuScroll, isActive: isActive
            )
        }
    }

    private var commentActions: some View {
        HStack {
            Spacer()
            Button {} label: { Text(verbatim: "1 / 6") }
            Button {} label: { Label(.videoSortByTime, systemImage: "arrow.down") }
        }
        .font(.caption)
        .padding(.horizontal)
        .buttonStyle(.glass)
    }
}

/// The fixed picker is outside the individual pages' hosting hierarchies. UIKit
/// needs the actual controls, not just the transparent space reserved below them.
private struct PickerEdgeContainer<Content: View>: UIViewControllerRepresentable {
    let interaction: UIScrollEdgeElementContainerInteraction
    @ViewBuilder let content: () -> Content

    func makeUIViewController(context: Context) -> UIHostingController<Content> {
        let host = UIHostingController(rootView: content())
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        interaction.edge = .top
        host.view.addInteraction(interaction)
        return host
    }

    func updateUIViewController(_ host: UIHostingController<Content>, context: Context) {
        host.rootView = content()
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize, uiViewController host: UIHostingController<Content>, context: Context
    ) -> CGSize? {
        guard let width = proposal.width, width.isFinite else { return nil }
        return host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
    }
}
