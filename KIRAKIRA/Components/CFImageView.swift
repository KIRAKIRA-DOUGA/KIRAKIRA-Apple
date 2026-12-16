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
    private nonisolated static let widths = [240, 480, 720, 1080, 2160]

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

    private nonisolated enum RequestedWidth: Equatable, Sendable {
        case pending
        case constrained(Int)
        case original

        var pixelWidth: Int? {
            switch self {
            case .constrained(let width): width
            case .pending, .original: nil
            }
        }
    }

    @Environment(\.displayScale) var displayScale
    @State private var requestedWidth: RequestedWidth = .pending

    var body: some View {
        let scale = displayScale
        Rectangle()
            .fill(Color(.tertiarySystemFill))
            .overlay {
                if requestedWidth != .pending {
                    let image = KFImage(CFImageURLBuilder.url(for: imageId, pixelWidth: requestedWidth.pixelWidth))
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
                    } else {
                        image
                            .resizable(resizingMode: .stretch)
                    }
                }
            }
            .transaction { $0.animation = nil }
            .clipped()
            .onGeometryChange(for: RequestedWidth.self) { proxy in
                let width = proxy.size.width
                guard width > 0 else { return .pending }
                let pixels = ceil(width * scale)
                if let bucket = Self.widths.first(where: { pixels < CGFloat($0) }) {
                    return .constrained(bucket)
                }
                return .original
            } action: { newWidth in
                guard newWidth != .pending else { return }
                requestedWidth = newWidth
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
