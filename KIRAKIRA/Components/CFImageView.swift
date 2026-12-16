import Kingfisher
import SwiftUI
import os

enum CFImageURLBuilder {
    private static let deliveryBaseURL = URL(
        string: "https://kirafile.com/cdn-cgi/imagedelivery/Gyz90amG54C4b_dtJiRpYg/"
    )!

    static func url(for imageId: String?, pixelWidth: Int? = nil) -> URL? {
        guard let imageId, !imageId.isEmpty else { return nil }

        let baseURL = deliveryBaseURL.appendingPathComponent(imageId)
        if let pixelWidth {
            return baseURL.appendingPathComponent("w=\(pixelWidth),f=auto")
        }
        return baseURL.appendingPathComponent("f=auto")
    }
}

struct CFImageView: View {
    let imageId: String?
    let contentMode: SwiftUI.ContentMode?
    private static let widths = [240, 480, 720, 1080, 2160]

    init(imageId: String?, contentMode: SwiftUI.ContentMode? = nil) {
        self.imageId = imageId
        self.contentMode = contentMode
    }

    /// Reuse a decoded thumbnail without starting a disk read or another download during a zoom.
    static func cachedImage(for imageId: String?, cache: ImageCache = .default) -> UIImage? {
        guard let imageId, !imageId.isEmpty else { return nil }
        for width in widths.reversed().map(Optional.some) + [nil] {
            if let url = CFImageURLBuilder.url(for: imageId, pixelWidth: width),
                let image = cache.retrieveImageInMemoryCache(forKey: url.cacheKey) {
                return image
            }
        }
        return nil
    }

    @Environment(\.displayScale) var displayScale

    var body: some View {
        GeometryReader { geometry in
            let pixels = ceil(geometry.size.width * displayScale)
            let width = Self.widths.first { pixels < CGFloat($0) }
            let image = KFImage(CFImageURLBuilder.url(for: imageId, pixelWidth: width))
                .placeholder {
                    Rectangle()
                        .fill(Color(.tertiarySystemFill))
                }
                .cancelOnDisappear(true)
                .fade(duration: 0.25)

            if let contentMode {
                image
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .frame(width: geometry.size.width, height: geometry.size.height)
            } else {
                image
                    .resizable(resizingMode: .stretch)
            }
        }
    }
}

struct UserAvatarView: View {
    let imageId: String?

    var body: some View {
        Group {
            if let imageId, !imageId.isEmpty {
                CFImageView(imageId: imageId, contentMode: .fill)
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
            }
        }
        .clipShape(.circle)
    }
}

#Preview {
    CFImageView(imageId: "video-cover-1-bgIW1F8TToVkXmH0xY5GoiUWuHWtt0j8-1722614549190")
}
