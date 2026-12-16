import SwiftUI

struct CategoryVideoListView: View {
    @Environment(AppServices.self) private var services
    @State private var viewModel = HomeVideoViewModel()
    let category: Category
    let animationNamespace: Namespace.ID

    var body: some View {
        VideoListView(
            videos: (viewModel.state.value ?? []).map { VideoCardItem($0) },
            animationNamespace: animationNamespace,
        )
        .opacity(viewModel.state.value != nil ? 1 : 0)
        .overlay {
            switch viewModel.state {
            case .success, .loading(previous: .some):
                EmptyView()
            case .idle, .loading:
                LoadingView()
            case .error(let msg):
                ErrorView(errorMessage: msg)
            case .empty:
                EmptyView()
            }
        }
        .animation(.easeInOut(duration: 0.25), value: viewModel.state)
        .navigationTitle(category.name)
        .task(id: services.auth.session.snapshot.id) {
            await viewModel.fetch(apiService: services.apiService, session: services.auth.session)
        }
        .refreshable {
            await viewModel.fetch(apiService: services.apiService, session: services.auth.session)
        }
    }
}

#Preview(traits: .commonPreviewTrait) {
    @Previewable @Namespace var animationNamespace

    NavigationStack {
        CategoryVideoListView(category: .animation, animationNamespace: animationNamespace)
    }
}
