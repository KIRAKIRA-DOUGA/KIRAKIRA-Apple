import Flow
import SwiftUI

struct VideoCardItem: Identifiable, Equatable {
    let videoId: Int
    let title: String
    let image: String?
    let uploader: String?
    let watchedCount: Int?
    let duration: TimeInterval?
    let uploadDate: Date?

    var id: Int { videoId }

    init(
        videoId: Int,
        title: String,
        image: String?,
        uploader: String?,
        watchedCount: Int?,
        duration: TimeInterval?,
        uploadDate: Date?
    ) {
        self.videoId = videoId
        self.title = title
        self.image = image
        self.uploader = uploader
        self.watchedCount = watchedCount
        self.duration = duration
        self.uploadDate = uploadDate
    }

    init(_ video: ThumbVideoItem, includeUploader: Bool = true, includeUploadDate: Bool = true) {
        self.videoId = video.videoId
        self.title = video.title
        self.image = video.image
        if includeUploader {
            let trimmed = video.uploaderNickname?.trimmingCharacters(in: .whitespacesAndNewlines)
            self.uploader = trimmed?.isEmpty == false ? trimmed : String(localized: .anonymousUser)
        } else {
            self.uploader = nil
        }
        self.watchedCount = video.watchedCount
        self.duration = video.duration
        self.uploadDate = includeUploadDate ? video.uploadDate : nil
    }
}

struct VideoListItemView: View {
    let video: VideoCardItem
    let style: ViewStyle

    init(video: VideoCardItem, style: ViewStyle) {
        self.video = video
        self.style = style
    }

    var body: some View {
        switch style {
        case .row:
            rowLayout
        case .card, .smallCard:
            cardLayout
        }
    }

    @ViewBuilder
    private var rowLayout: some View {
        VideoRowLayout(imageId: video.image, uploader: video.uploader, title: video.title) {
            metadataLabels
        }
    }

    @ViewBuilder
    private var cardLayout: some View {
        VStack(alignment: .leading, spacing: style == .smallCard ? 8 : 12) {
            CFImageView(imageId: video.image, contentMode: .fill)
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(.rect(cornerRadius: style.thumbnailCornerRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: style.thumbnailCornerRadius, style: .continuous)
                        .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5)
                }

            VStack(alignment: .leading, spacing: style == .smallCard ? 4 : 8) {
                VStack(alignment: .leading, spacing: 4) {
                    if let uploader = video.uploader, !uploader.isEmpty {
                        uploaderView(uploader)
                    }

                    Text(video.title)
                        .font(titleFont)
                        .lineSpacing(2)
                        .lineLimit(2, reservesSpace: style == .smallCard)
                        .multilineTextAlignment(.leading)
                }

                metadata
            }
        }
    }

    @ViewBuilder
    private var metadata: some View {
        HFlow(itemSpacing: style == .smallCard ? 8 : 12, rowSpacing: 4) {
            metadataLabels
        }
        .labelIconToTitleSpacing(3)
        .labelReservedIconWidth(12)
        .foregroundStyle(.secondary)
        .font(secondaryFont)
    }

    @ViewBuilder
    private var metadataLabels: some View {
        if let watchedCount = video.watchedCount {
            Label {
                Text(watchedCount, format: .number)
            } icon: {
                Image(systemName: "play")
            }
            .lineLimit(1)
        }

        if let duration = video.duration {
            Label {
                Text(duration, format: .timeInterval)
            } icon: {
                Image(systemName: "clock")
            }
            .lineLimit(1)
        }

        if let uploadDate = video.uploadDate {
            Label {
                Text(uploadDate, format: .smart)
            } icon: {
                Image(systemName: "calendar")
            }
            .lineLimit(1)
        }
    }
    
    @ViewBuilder
    private func uploaderView(_ name: String) -> some View {
        Text(name)
            .lineLimit(1)
            .font(secondaryFont)
            .foregroundStyle(.secondary)
    }

    private var titleFont: Font {
        style == .card ? .callout.weight(.semibold) : .subheadline.weight(.medium)
    }

    private var secondaryFont: Font {
        style == .smallCard ? .caption2 : .caption
    }
}

#Preview(traits: .commonPreviewTrait) {
    MainView()
}
