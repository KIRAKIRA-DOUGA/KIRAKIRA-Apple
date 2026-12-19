import SwiftUI

extension EnvironmentValues {
    /// Set by the video player, whose content replaces the current video rather than zooming from a list.
    @Entry var isInsideVideoPlayer = false
}

struct VideoListView: View {
    @AppSetting(\.videoDisplayStyle) private var videoDisplayStyle
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let videos: [VideoCardItem]
    let animationNamespace: Namespace.ID
    let isEmbedded: Bool

    init(
        videos: [VideoCardItem],
        animationNamespace: Namespace.ID,
        isEmbedded: Bool = false
    ) {
        self.videos = videos
        self.animationNamespace = animationNamespace
        self.isEmbedded = isEmbedded
    }

    @ViewBuilder
    var body: some View {
        if isEmbedded {
            embeddedContent
        } else {
            switch videoDisplayStyle {
            case .row:
                rowList
            case .card, .smallCard:
                gridList
            }
        }
    }

    @ViewBuilder
    private var embeddedContent: some View {
        switch videoDisplayStyle {
        case .row:
            LazyVStack(spacing: 0) {
                ForEach(videos) { video in
                    VideoCardButton(videoID: video.videoId, imageID: video.image, style: videoDisplayStyle) {
                        videoContent(for: video, style: .row)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal)
                    .padding(.vertical, 8)

                    if video.id != videos.last?.id {
                        Divider()
                            .padding(.leading, 16 + VideoRowLayout<EmptyView, EmptyView>.separatorLeadingInset)
                    }
                }
            }
        case .card, .smallCard:
            LazyVGrid(
                columns: gridColumns,
                alignment: .leading,
                spacing: 20
            ) {
                ForEach(videos) { video in
                    VideoCardButton(videoID: video.videoId, imageID: video.image, style: videoDisplayStyle) {
                        videoContent(for: video, style: videoDisplayStyle)
                            .frame(alignment: .top)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, gridHorizontalPadding)
            .padding(.bottom, 16)
        }
    }

    private var rowList: some View {
        List {
            Section {
                ForEach(videos) { video in
                    VideoCardButton(videoID: video.videoId, imageID: video.image, style: videoDisplayStyle) {
                        videoContent(for: video, style: .row)
                    }
                    .alignmentGuide(.listRowSeparatorLeading) { _ in
                        VideoRowLayout<EmptyView, EmptyView>.separatorLeadingInset
                    }
                }
            }
            .listSectionSeparator(.hidden)
        }
        .listStyle(.plain)
    }

    private var gridList: some View {
        ScrollView {
            LazyVGrid(
                columns: gridColumns,
                alignment: .leading,
                spacing: 20
            ) {
                ForEach(videos) { video in
                    VideoCardButton(videoID: video.videoId, imageID: video.image, style: videoDisplayStyle) {
                        videoContent(for: video, style: videoDisplayStyle)
                            .frame(alignment: .top)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, gridHorizontalPadding)
            .padding(.vertical, 16)
        }
    }

    private var gridHorizontalPadding: CGFloat {
        if videoDisplayStyle == .smallCard && horizontalSizeClass != .regular && !dynamicTypeSize.isAccessibilitySize {
            return 12
        }
        return 16
    }

    private var gridColumns: [GridItem] {
        switch videoDisplayStyle {
        case .card:
            return [GridItem(.adaptive(minimum: 240, maximum: 480), spacing: 16)]
        case .smallCard:
            if dynamicTypeSize.isAccessibilitySize {
                return [GridItem(.flexible())]
            } else if horizontalSizeClass == .regular {
                return [GridItem(.adaptive(minimum: 180, maximum: 260), spacing: 16)]
            } else {
                return Array(repeating: GridItem(.flexible(), spacing: 12), count: 2)
            }
        case .row:
            return []
        }
    }

    @ViewBuilder
    private func videoContent(for video: VideoCardItem, style: ViewStyle) -> some View {
        VideoListItemView(
            video: video,
            style: style
        )
    }
}
