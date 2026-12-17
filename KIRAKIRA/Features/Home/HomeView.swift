import SwiftUI

struct HomeView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.horizontalSizeClass) private var horizontalSize
    @Environment(\.isSplashFinished) private var isSplashFinished
    @State private var homeVideoViewModel = HomeVideoViewModel()
    let animationNamespace: Namespace.ID

    var body: some View {
        NavigationStack {
            // The request starts at launch, but the grid is built only after the launch reveal: its
            // first layout takes tens of milliseconds on the main thread, enough to drop a reveal frame.
            VideoListView(
                videos: displayedVideos,
                animationNamespace: animationNamespace
            )
            .opacity(homeVideoViewModel.state.value != nil && isSplashFinished ? 1 : 0)
            .overlay {
                switch homeVideoViewModel.state {
                case .success where isSplashFinished,
                    .loading(previous: .some) where isSplashFinished:
                    EmptyView()
                case .idle, .loading, .success:
                    LoadingView()
                case .error(let msg):
                    ErrorView(errorMessage: msg)
                default:
                    EmptyView()
                }
            }
            .animation(.easeInOut(duration: 0.25), value: homeVideoViewModel.state)
            .animation(.easeInOut(duration: 0.25), value: isSplashFinished)
            .navigationBarTitleDisplayMode(.large)
            .task(id: services.auth.session.snapshot.id) {
                await homeVideoViewModel.fetch(apiService: services.apiService, session: services.auth.session)
            }
            .refreshable {
                await homeVideoViewModel.fetch(apiService: services.apiService, session: services.auth.session)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    LogoIcon()
                        .frame(width: 48, height: 48)
                        .foregroundStyle(.accent)
                        .padding(.leading, -2)
                }
                .sharedBackgroundVisibility(.hidden)

                ToolbarItem(placement: .largeTitle) {
                    HStack {
                        Image("BrandingText")
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(height: 28)
                            .padding(.vertical)

                        Spacer()
                    }
                    .foregroundStyle(.accent)
                }

                if horizontalSize == .compact {
                    ProfileToolbarItem()
                }
            }
        }
    }

    private var displayedVideos: [VideoCardItem] {
        guard isSplashFinished, let videos = homeVideoViewModel.state.value else { return [] }
        return videos.map { VideoCardItem($0, includeUploadDate: false) }
    }
}

#Preview(traits: .commonPreviewTrait) {
    @Previewable @State var isPlayerExpanded: Bool = true
    @Previewable @Namespace var animationNamespace

    HomeView(animationNamespace: animationNamespace)
}
