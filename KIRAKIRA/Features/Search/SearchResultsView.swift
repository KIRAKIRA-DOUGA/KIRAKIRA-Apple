import SwiftUI

struct SearchResultsView: View {
    let viewModel: SearchViewModel
    let animationNamespace: Namespace.ID

    var body: some View {
        Group {
            switch viewModel.results {
            case .idle, .loading(previous: .none):
                stateContainer { LoadingView() }
            case .empty:
                stateContainer { emptyResults }
            case .error(let message):
                stateContainer { ErrorView(errorMessage: message) }
            case .loading(previous: .some), .success:
                let videos = viewModel.sortedResults
                VideoListView(videos: videos.map { VideoCardItem($0) }, animationNamespace: animationNamespace)
                    .scrollDismissesKeyboard(.immediately)
                    .navigationSubtitle(Text(.searchResultCount(count: videos.count)))
            }
        }
        .refreshable {
            guard !viewModel.results.isLoading else { return }
            await viewModel.load()
        }
        .scrollBounceBehavior(.always, axes: .vertical)
    }

    private func stateContainer<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            content()
                .frame(maxWidth: .infinity)
                .containerRelativeFrame(.vertical) { height, _ in height }
        }
    }

    @ViewBuilder
    private var emptyResults: some View {
        if case .keyword(let keyword) = viewModel.submitted {
            ContentUnavailableView.search(text: keyword)
        } else {
            // `ContentUnavailableView.search` reads the (empty) field text and would show empty quotes.
            ContentUnavailableView {
                Label(.searchNoTagResults, systemImage: "magnifyingglass")
            } description: {
                Text(.searchNoTagResultsDescription)
            }
        }
    }
}
