import Kingfisher
import SwiftUI

enum CFImageURLBuilder {
    private static let deliveryBaseURL = URL(
        string: "https://kirafile.com/cdn-cgi/imagedelivery/Gyz90amG54C4b_dtJiRpYg/"
    )!

    static func url(for imageId: String?, pixelWidth: Int? = nil) -> URL? {
        guard let imageId, !imageId.isEmpty else { return nil }

        let baseURL = deliveryBaseURL.appending(component: imageId)
        if let pixelWidth {
            return baseURL.appending(component: "w=\(pixelWidth),f=auto")
        }
        return baseURL.appending(component: "f=auto")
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
        for width in [nil] + widths.reversed().map(Optional.some) {
            if let url = CFImageURLBuilder.url(for: imageId, pixelWidth: width),
                let image = cache.retrieveImageInMemoryCache(forKey: url.cacheKey)
            {
                return image
            }
        }
        return nil
    }

    nonisolated enum RequestedWidth: Equatable, Comparable, Sendable {
        case pending
        case constrained(Int)
        case original

        var pixelWidth: Int? {
            switch self {
            case .constrained(let width): width
            case .pending, .original: nil
            }
        }

        private var sortKey: Int {
            switch self {
            case .pending: -1
            case .constrained(let width): width
            case .original: .max
            }
        }

        static func < (lhs: Self, rhs: Self) -> Bool {
            lhs.sortKey < rhs.sortKey
        }
    }

    nonisolated static func requestedWidth(for width: CGFloat, scale: CGFloat) -> RequestedWidth {
        guard width > 0 else { return .pending }
        let pixels = ceil(width * scale)
        if let bucket = widths.first(where: { pixels <= CGFloat($0) }) {
            return .constrained(bucket)
        }
        return .original
    }

    @Environment(\.displayScale) private var displayScale
    @State private var measuredWidth: RequestedWidth = .pending
    @State private var requestedWidth: RequestedWidth = .pending

    var body: some View {
        let scale = displayScale
        Rectangle()
            .fill(Color(.tertiarySystemFill))
            .overlay {
                if requestedWidth != .pending,
                    let url = CFImageURLBuilder.url(for: imageId, pixelWidth: requestedWidth.pixelWidth)
                {
                    let image = KFImage(url)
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
            .transaction(value: requestedWidth) { $0.animation = nil }
            .clipped()
            .accessibilityHidden(true)
            .onGeometryChange(for: RequestedWidth.self) { proxy in
                Self.requestedWidth(for: proxy.size.width, scale: scale)
            } action: { newWidth in
                guard newWidth != .pending else { return }
                measuredWidth = newWidth
                // Never downgrade an already-loaded image when a window shrinks;
                // changing the URL would tear down KFImage and refetch a lower-res copy.
                if newWidth > requestedWidth {
                    requestedWidth = newWidth
                }
            }
            .onChange(of: imageId) {
                requestedWidth = measuredWidth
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
        .accessibilityHidden(true)
    }
}

#Preview {
    CFImageView(imageId: "video-cover-1-bgIW1F8TToVkXmH0xY5GoiUWuHWtt0j8-1722614549190")
}
