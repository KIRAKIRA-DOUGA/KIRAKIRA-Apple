import SwiftUI

struct FollowingFeedView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSize

    var body: some View {
        NavigationStack {
            ContentUnavailableView(.featureNotAvailableYet, systemImage: "rectangle.stack")
                .toolbar {
                    if horizontalSize == .compact {
                        ProfileToolbarItem()
                    }
                }
                .navigationTitle(.maintabFollowing)
                .toolbarTitleDisplayMode(.inlineLarge)
        }
    }
}

#Preview(traits: .commonPreviewTrait) {
    MainView()
}
