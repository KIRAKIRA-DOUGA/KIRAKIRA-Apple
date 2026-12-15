import SwiftUI

enum UserViewTab: Hashable, CaseIterable {
    case videos, collections

    var title: LocalizedStringResource {
        switch self {
        case .videos: .videos
        case .collections: .userCollections
        }
    }
}

/// Keep the profile and picker in the navigation stack. Only the content
/// below the picker moves horizontally.
struct UserProfilePages<Header: View>: View {
    let viewModel: UserProfileViewModel
    let animationNamespace: Namespace.ID
    @ViewBuilder let header: () -> Header
    let refresh: () async -> Void

    @Environment(\.openVideo) private var openVideo
    @Environment(\.isInsideVideoPlayer) private var isInsideVideoPlayer
    @Environment(\.locale) private var locale
    @State private var selection: UserViewTab = .videos
    @State private var pickerHeight: CGFloat = 0
    @State private var position = ScrollPosition()
    @State private var scroll = UserPageOffsets()

    private struct Layout: Equatable {
        let openVideo: OpenVideoAction
        let isInsideVideoPlayer: Bool
        let locale: Locale
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                    header()
                        .padding(.top, -geometry.safeAreaInsets.top)
                        .visualEffect { content, proxy in
                            let remaining = proxy.frame(in: .scrollView).maxY
                            return content.opacity(min(1, max(0, remaining / max(1, geometry.safeAreaInsets.top))))
                        }
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { scroll.headerHeight = $0 }

                    Section {
                        content(viewport: max(0, geometry.size.height - pickerHeight))
                    } header: {
                        PagePicker(title: .userTabPicker, tabs: UserViewTab.allCases, selection: $selection) { $0.title }
                            .padding(.horizontal)
                            .padding(.vertical, 8)
                            .background(.background)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { pickerHeight = $0 }
                    }
                }
            }
            .scrollBounceBehavior(.always, axes: .vertical)
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self) {
                max(0, $0.contentOffset.y + $0.contentInsets.top)
            } action: { _, offset in
                scroll.offset = offset
            }
            .refreshable { await refresh() }
        }
    }

    // Give the outer scroll view the full content height, but only host one
    // viewport. A full-height pager would eagerly load every video thumbnail.
    private func content(viewport: CGFloat) -> some View {
        Color.clear
            .frame(height: max(viewport, scroll.heights[scroll.visible] ?? 0))
            .overlay(alignment: .top) {
                pages
                    .frame(height: viewport)
                    .visualEffect { [pickerHeight] effect, proxy in
                        effect.offset(y: max(0, pickerHeight - proxy.frame(in: .scrollView).minY))
                    }
            }
            .onChange(of: viewport, initial: true) { scroll.viewport = viewport }
    }

    private var pages: some View {
        PageViewController(
            tabs: UserViewTab.allCases, selection: $selection,
            layout: Layout(openVideo: openVideo, isInsideVideoPlayer: isInsideVideoPlayer, locale: locale),
            onSettled: { tab in
                if let target = scroll.settle(on: tab) {
                    position.scrollTo(y: target)
                }
            }
        ) { [openVideo, isInsideVideoPlayer, locale, scroll] tab, _ in
            Color.clear.overlay(alignment: .top) {
                page(tab)
                    .environment(\.openVideo, openVideo)
                    .environment(\.isInsideVideoPlayer, isInsideVideoPlayer)
                    .environment(\.locale, locale)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { scroll.heights[tab] = $0 }
                    .modifier(PageOffset(scroll: scroll, tab: tab))
            }
        }
    }

    // Isolate per-frame observations from the profile and the list's view builder.
    private struct PageOffset: ViewModifier {
        let scroll: UserPageOffsets
        let tab: UserViewTab

        func body(content: Content) -> some View {
            content.offset(y: -scroll.depth(for: tab))
        }
    }

    @ViewBuilder
    private func page(_ tab: UserViewTab) -> some View {
        switch tab {
        case .videos:
            switch viewModel.videosState {
            case .idle, .loading(previous: nil):
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 160)
            case .success(let videos), .loading(previous: .some(let videos)):
                VideoListView(
                    videos: videos,
                    animationNamespace: animationNamespace,
                    uploaderNameOverride: viewModel.profile?.displayName,
                    isEmbedded: true
                )
            case .empty:
                ContentUnavailableView(.userNoVideos, systemImage: "play.rectangle.on.rectangle")
                    .frame(minHeight: 240)
            case .error(let message):
                ErrorView(errorMessage: message)
                    .frame(minHeight: 240)
                    .refreshable { await refresh() }
            }
        case .collections:
            ContentUnavailableView(.featureNotAvailableYet, systemImage: "star")
                .frame(minHeight: 240)
        }
    }
}

/// The visible part of the profile is shared. Only scrolling past the
/// pinned picker is specific to a page.
@MainActor @Observable
final class UserPageOffsets {
    private(set) var visible: UserViewTab = .videos
    var heights: [UserViewTab: CGFloat] = [:]
    var viewport: CGFloat = 0
    var headerHeight: CGFloat = 0
    var offset: CGFloat = 0
    private var positions: [UserViewTab: CGFloat] = [:]

    func depth(for tab: UserViewTab) -> CGFloat {
        guard offset + 0.5 >= headerHeight else { return 0 }
        if tab == visible { return max(0, offset - headerHeight) }
        let limit = max(0, (heights[tab] ?? 0) - viewport)
        return min(positions[tab] ?? 0, limit)
    }

    func settle(on tab: UserViewTab) -> CGFloat? {
        guard tab != visible else { return nil }
        let target = min(offset, headerHeight) + depth(for: tab)
        positions[visible] = max(0, offset - headerHeight)
        visible = tab
        guard abs(target - offset) > 0.5 else { return nil }
        offset = target
        return target
    }
}
