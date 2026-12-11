import SwiftUI

struct VideoDetailInfoView: View {
    let video: VideoItem
    let animationNamespace: Namespace.ID
    @Binding var reactions: VideoDetailActions.Reactions
    let onShowLogin: () -> Void
    let onEditTags: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VideoDetailUploaderView(
                    uploader: video.uploaderInfo,
                    animationNamespace: animationNamespace,
                    onShowLogin: onShowLogin
                )
                metadata
                VideoDetailActions(videoId: video.videoId, title: video.title, reactions: $reactions)
                if !video.tags.isEmpty {
                    VideoTagsView(tags: video.tags)
                }
                tags
            }
            .padding()
        }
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

            Text(video.description)
                .textSelection(.enabled)
        }
    }

    private var tags: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Button(action: onEditTags) {
                Text(.videoOpenTagEditor)
            }
        }
        .scrollClipDisabled()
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
