import SwiftUI

struct HistoryVideoItemView: View {
    let item: BrowsingHistoryItem

    var body: some View {
        VideoRowLayout(
            imageId: item.image,
            uploader: item.uploader.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: .anonymousUser),
            title: item.title
        ) {
            if let progress = item.playbackProgress, progress > 0 {
                progressOverlay(progress)
            }
        } metadata: {
            metadataLabels
        }
        .accessibilityElement(children: .combine)
    }

    private func progressOverlay(_ progress: Double) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.32))
                Capsule()
                    .fill(.white)
                    .frame(width: max(3, proxy.size.width * progress))
            }
        }
        .frame(height: 3)
        .padding(.horizontal, 8)
        .padding(.bottom, 6)
        .padding(.top, 11)
        .background(
            LinearGradient(
                colors: [.clear, .black.opacity(0.55)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    @ViewBuilder
    private var metadataLabels: some View {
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
