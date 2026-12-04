import Flow
import SwiftUI

struct HistoryVideoItemView: View {
    static let thumbnailWidth: CGFloat = 128
    static let contentSpacing: CGFloat = 8

    let item: BrowsingHistoryItem

    var body: some View {
        HStack(spacing: Self.contentSpacing) {
            thumbnail

            VStack(alignment: .leading, spacing: 8) {
                uploader

                Text(item.title)
                    .lineLimit(4)
                    .multilineTextAlignment(.leading)

                metadata
                    .labelReservedIconWidth(20)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var thumbnail: some View {
        CFImageView(imageId: item.image)
            .frame(width: Self.thumbnailWidth, height: 72)
            .overlay(alignment: .bottom) {
                if let progress = item.playbackProgress {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                        .padding(.horizontal, 8)
                        .padding(.bottom, 6)
                        .padding(.top, 10)
                        .background(
                            LinearGradient(
                                colors: [.clear, .black.opacity(0.33)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                }
            }
            .clipShape(.rect(cornerRadius: 12))
            .accessibilityHidden(true)
    }

    private var uploader: some View {
        Text(item.uploader.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: .anonymousUser))
            .lineLimit(1)
            .font(.caption2)
            .foregroundStyle(.secondary)
    }

    private var metadata: some View {
        HFlow(rowSpacing: 4) {
            Label {
                Text(item.lastUpdateDateTime, format: .smart)
            } icon: {
                Image(systemName: "clock.arrow.circlepath")
            }
            .lineLimit(1)

            if let position = item.playbackPosition, let duration = item.duration {
                Label {
                    Text(verbatim: "\(position.formatted(.timeInterval)) / \(duration.formatted(.timeInterval))")
                        .monospacedDigit()
                } icon: {
                    Image(systemName: "play.fill")
                }
                .lineLimit(1)
            } else if let duration = item.duration {
                Label {
                    Text(duration, format: .timeInterval)
                        .monospacedDigit()
                } icon: {
                    Image(systemName: "clock")
                }
                .lineLimit(1)
            }
        }
        .labelIconToTitleSpacing(4)
        .foregroundStyle(.secondary)
        .font(.caption2)
    }
}

#Preview {
    List {
        HistoryVideoItemView(
            item: BrowsingHistoryItem(
                category: .video,
                videoId: 1,
                title: "KIRAKIRA Video History Item Preview With a Longer Title",
                image: nil,
                uploadDate: .now,
                watchedCount: 1280,
                uploader: "kirakira",
                uploaderId: 1,
                duration: 245,
                description: nil,
                anchor: "110",
                lastUpdateDateTime: .now
            )
        )

        HistoryVideoItemView(
            item: BrowsingHistoryItem(
                category: .video,
                videoId: 2,
                title: "Short Title Without Progress",
                image: nil,
                uploadDate: .now,
                watchedCount: 42,
                uploader: "creator",
                uploaderId: 2,
                duration: 95,
                description: nil,
                anchor: nil,
                lastUpdateDateTime: .now.addingTimeInterval(-3600)
            )
        )
    }
    .listStyle(.plain)
}
