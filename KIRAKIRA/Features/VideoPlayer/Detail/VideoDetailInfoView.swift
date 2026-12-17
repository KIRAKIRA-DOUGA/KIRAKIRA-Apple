import SwiftUI

struct VideoDetailInfoView: View {
    let video: VideoItem
    @Bindable var pageState: VideoDetailPageState
    let isActive: Bool
    let onOpenUser: (Int) -> Void
    let onOpenTag: (Int) -> Void
    let onShowLogin: () -> Void

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 16) {
                VideoDetailUploaderView(
                    uploader: video.uploaderInfo,
                    onOpenUser: onOpenUser,
                    onShowLogin: onShowLogin
                )
                metadata
                VStack(alignment: .leading, spacing: 2) {
                    VideoDetailActions(videoId: video.videoId, title: video.title, reactions: $pageState.reactions)

                    if !video.description.allSatisfy(\.isWhitespace) {
                        Text(video.description)
                            .textSelection(.enabled)
                            .padding(.top, 10)
                    }

                    if !video.tags.isEmpty {
                        VideoTagsView(tags: video.tags, onOpenTag: onOpenTag)
                    }
                }
            }
            .padding()
        }
        .modifier(PageScrollRestoration(state: pageState.infoScroll, isActive: isActive))
    }

    private var metadata: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(video.title)
                .font(.title2)
                .bold()
                .textSelection(.enabled)

            HStack(spacing: 20) {
                if let watchedCount = video.watchedCount {
                    Label {
                        Text(watchedCount, format: .number)
                    } icon: {
                        Image(systemName: "play")
                    }
                }

                if let uploadDate = video.uploadDate {
                    Label {
                        Text(uploadDate, format: .smart)
                    } icon: {
                        Image(systemName: "calendar")
                    }
                }

                VideoCategoryLabel(code: video.videoCategory)
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .contentTransition(.numericText())
        }
    }
}

fileprivate struct VideoCategoryLabel: View {
    let code: String
    @Environment(\.locale) private var locale

    var body: some View {
        if !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Label {
                if let category = VideoCategory(rawValue: code) {
                    Text(localizedTitle(for: category))
                } else {
                    Text(verbatim: code)
                }
            } icon: {
                Image(systemName: "square.grid.2x2")
            }
        }
    }

    private func localizedTitle(for category: VideoCategory) -> LocalizedStringResource {
        var title = category.title
        title.locale = locale
        return title
    }
}
