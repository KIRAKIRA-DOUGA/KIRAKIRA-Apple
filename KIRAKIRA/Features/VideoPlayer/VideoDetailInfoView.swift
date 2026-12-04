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
                VideoDetailActions(reactions: $reactions)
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

                Label(video.videoCategory, systemImage: "square.grid.2x2")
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
