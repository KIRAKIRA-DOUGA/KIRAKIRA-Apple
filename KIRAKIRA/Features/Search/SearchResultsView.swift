import SwiftUI

struct SearchResultsView: View {
    @AppSetting(\.videoDisplayStyle) private var videoDisplayStyle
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
                ScrollView {
                    VStack(spacing: 0) {
                        resultsHeader
                        VideoListView(
                            videos: videos.map { VideoCardItem($0) },
                            animationNamespace: animationNamespace,
                            isEmbedded: true
                        )
                    }
                }
                .scrollDismissesKeyboard(.immediately)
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

    private var resultsHeader: some View {
        @Bindable var viewModel = viewModel
        return HStack {
            Spacer()
            Menu {
                Picker(selection: $viewModel.sort) {
                    ForEach(SearchSort.allCases) { sort in
                        Text(sort.title).tag(sort)
                    }
                } label: {
                    Text(.searchSortBy)
                }
                .pickerStyle(.inline)

                if viewModel.sort != .relevance {
                    Picker(selection: $viewModel.order) {
                        ForEach(SearchOrder.allCases) { order in
                            Text(order.title).tag(order)
                        }
                    } label: {
                        Text(.searchSortOrder)
                    }
                    .pickerStyle(.inline)
                }

                Picker(selection: $videoDisplayStyle) {
                    ForEach(ViewStyle.allCases) { style in
                        Label(style.displayName, systemImage: style.systemImage).tag(style)
                    }
                } label: {
                    Text(.searchViewStyle)
                }
                .pickerStyle(.inline)
            } label: {
                HStack(spacing: 4) {
                    Text(viewModel.sort.title)
                    Image(systemName: "chevron.up.chevron.down")
                        .imageScale(.small)
                        .accessibilityHidden(true)
                }
                .font(.subheadline)
                .foregroundStyle(Color(.secondaryLabel))
                .padding(.vertical, 12)
                .padding(.leading, 12)
                .contentShape(.rect)
            }
            .accessibilityLabel(.searchSortBy)
            .accessibilityValue(viewModel.sort.title)
        }
        .padding(.horizontal, 16)
    }
}

extension ViewStyle {
    fileprivate var systemImage: String {
        switch self {
        case .card: "rectangle"
        case .smallCard: "square.grid.2x2"
        case .row: "rectangle.grid.1x3"
        }
    }
}

extension SearchSort {
    fileprivate var title: LocalizedStringResource {
        switch self {
        case .relevance: .searchSortRelevance
        case .uploadDate: .searchSortUploadDate
        case .views: .searchSortViews
        case .duration: .searchSortDuration
        }
    }
}

extension SearchOrder {
    fileprivate var title: LocalizedStringResource {
        switch self {
        case .descending: .searchOrderDescending
        case .ascending: .searchOrderAscending
        }
    }
}
