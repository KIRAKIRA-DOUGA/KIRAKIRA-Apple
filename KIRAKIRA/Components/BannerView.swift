import SwiftUI
import VariableBlur

struct BannerView: View {
    let imageId: String?
    let height: CGFloat
    let stretch: CGFloat

    init(imageId: String? = nil, height: CGFloat = 200, stretch: CGFloat = 0) {
        self.imageId = imageId
        self.height = height
        self.stretch = stretch
    }

    var body: some View {
        let totalHeight = height + max(0, stretch)
        Color.clear
            .frame(height: totalHeight)
            .overlay {
                bannerImage
            }
            .clipped()
            .overlay(alignment: .bottom) {
                VariableBlurView(
                    maxBlurRadius: 10,
                    direction: .blurredBottomClearTop
                )
                .frame(height: 50)
            }
            .mask(
                LinearGradient(
                    colors: [.black, .black.opacity(0)],
                    startPoint: .center,
                    endPoint: .bottom
                )
            )
            .backgroundExtensionEffect()
    }

    @ViewBuilder
    private var bannerImage: some View {
        if let imageId, !imageId.isEmpty {
            CFImageView(imageId: imageId, contentMode: .fill)
        } else {
            Image("DefaultBanner")
                .resizable()
                .scaledToFill()
        }
    }
}

#Preview {
    BannerView()
}
