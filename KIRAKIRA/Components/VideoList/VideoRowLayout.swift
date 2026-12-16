import Flow
import SwiftUI

struct VideoRowLayout<ThumbnailOverlay: View, Metadata: View>: View {
    static var thumbnailWidth: CGFloat { 128 }
    static var contentSpacing: CGFloat { 12 }
    static var separatorLeadingInset: CGFloat { thumbnailWidth + contentSpacing }

    let imageId: String?
    let uploader: String?
    let title: String
    @ViewBuilder let thumbnailOverlay: () -> ThumbnailOverlay
    @ViewBuilder let metadata: () -> Metadata

    init(
        imageId: String?,
        uploader: String?,
        title: String,
        @ViewBuilder thumbnailOverlay: @escaping () -> ThumbnailOverlay,
        @ViewBuilder metadata: @escaping () -> Metadata
    ) {
        self.imageId = imageId
        self.uploader = uploader
        self.title = title
        self.thumbnailOverlay = thumbnailOverlay
        self.metadata = metadata
    }

    var body: some View {
        HStack(spacing: Self.contentSpacing) {
            CFImageView(imageId: imageId, contentMode: .fill)
                .frame(width: Self.thumbnailWidth, height: 72)
                .overlay(alignment: .bottom) {
                    thumbnailOverlay()
                }
                .clipShape(.rect(cornerRadius: ViewStyle.row.thumbnailCornerRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: ViewStyle.row.thumbnailCornerRadius, style: .continuous)
                        .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5)
                }
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                if let uploader, !uploader.isEmpty {
                    Text(uploader)
                        .lineLimit(1)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Text(title)
                    .font(.subheadline.weight(.medium))
                    .lineSpacing(2)
                    .lineLimit(4)
                    .multilineTextAlignment(.leading)

                HFlow(itemSpacing: 12, rowSpacing: 4) {
                    metadata()
                }
                .labelIconToTitleSpacing(3)
                .labelReservedIconWidth(12)
                .foregroundStyle(.secondary)
                .font(.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }
}

extension VideoRowLayout where ThumbnailOverlay == EmptyView {
    init(
        imageId: String?,
        uploader: String?,
        title: String,
        @ViewBuilder metadata: @escaping () -> Metadata
    ) {
        self.init(
            imageId: imageId,
            uploader: uploader,
            title: title,
            thumbnailOverlay: { EmptyView() },
            metadata: metadata
        )
    }
}
