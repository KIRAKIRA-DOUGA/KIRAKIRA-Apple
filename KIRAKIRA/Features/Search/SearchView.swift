import SwiftUI

struct SearchView: View {
    @Environment(AppServices.self) private var services
    let animationNamespace: Namespace.ID
    let focusTrigger: Int
    private let injectedViewModel: SearchViewModel?

    init(animationNamespace: Namespace.ID, focusTrigger: Int = 0, viewModel: SearchViewModel? = nil) {
        self.animationNamespace = animationNamespace
        self.focusTrigger = focusTrigger
        self.injectedViewModel = viewModel
    }

    var body: some View {
        SearchContentView(
            animationNamespace: animationNamespace,
            focusTrigger: focusTrigger,
            services: services,
            injectedViewModel: injectedViewModel
        )
    }
}

private struct SearchContentView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppSetting(\.videoDisplayStyle) private var videoDisplayStyle
    let services: AppServices
    @State private var viewModel: SearchViewModel
    let animationNamespace: Namespace.ID
    let focusTrigger: Int

    private let columns: [GridItem] = [
        GridItem(.adaptive(minimum: 140), spacing: 10)
    ]

    init(
        animationNamespace: Namespace.ID,
        focusTrigger: Int,
        services: AppServices,
        injectedViewModel: SearchViewModel?
    ) {
        self.animationNamespace = animationNamespace
        self.focusTrigger = focusTrigger
        self.services = services
        viewModel =
            injectedViewModel ?? SearchViewModel(apiService: services.apiService, session: services.auth.session)
    }

    private struct LoadKey: Hashable {
        let criteria: SearchCriteria?
        let submission: Int
        let sessionID: UUID
    }

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemGroupedBackground).ignoresSafeArea())
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: viewModel.submitted)
                .navigationTitle(.search)
                .toolbarTitleDisplayMode(.inlineLarge)
                .modifier(SearchInputModifier(viewModel: viewModel, focusTrigger: focusTrigger))
                .scrollDismissesKeyboard(.never)
                .task(
                    id: LoadKey(
                        criteria: viewModel.submitted,
                        submission: viewModel.submissionID,
                        sessionID: services.auth.session.snapshot.id
                    )
                ) {
                    viewModel.sessionDidChange()
                    await viewModel.loadIfNeeded()
                }
                .navigationDestination(for: Category.self) { category in
                    CategoryVideoListView(category: category, animationNamespace: animationNamespace)
                }
                .toolbar {
                    if viewModel.showsResults, viewModel.results.value != nil {
                        ToolbarItem(placement: .topBarTrailing) {
                            sortAndViewMenu
                        }
                    }
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        if viewModel.showsResults {
            SearchResultsView(viewModel: viewModel, animationNamespace: animationNamespace)
        } else {
            home
        }
    }

    // MARK: - Search home

    private var home: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if !viewModel.history.isEmpty {
                    SearchHistoryView(viewModel: viewModel)
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text(.category)
                        .font(.headline)
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(Category.allCases) { category in
                            NavigationLink(value: category) {
                                CategoryCard(name: category.name, icon: category.systemImage, color: category.color)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical)
        }
        .scrollBounceBehavior(.always, axes: .vertical)
    }

    // MARK: - Toolbar

    private var sortAndViewMenu: some View {
        @Bindable var viewModel = viewModel
        return Menu {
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
                    Text(style.displayName).tag(style)
                }
            } label: {
                Text(.searchViewStyle)
            }
            .pickerStyle(.inline)
        } label: {
            Label(.searchSortAndView, systemImage: "line.3.horizontal.decrease")
        }
    }
}

private struct CategoryCard: View {
    let name: String
    let icon: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading) {
            Image(systemName: icon)
                .symbolVariant(.fill)
                .font(.title3)
                .foregroundStyle(color)
            Spacer()
            Text(name)
                .bold()
        }
        .padding()
        .frame(maxWidth: .infinity, minHeight: 100, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
        .contentShape(.rect(cornerRadius: 20))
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

@MainActor
private final class PreviewSearchSession: SearchSessionProviding {
    let sessionID = UUID()
    var searchHistoryOwner: String { "preview" }
}

@MainActor
private struct PreviewSearchService: VideoSearchServiceProtocol {
    func searchVideos(keyword: String) async throws -> [ThumbVideoItem] { [] }
    func searchVideos(tagIDs: [Int]) async throws -> [ThumbVideoItem] { [] }
    func searchTags(query: String) async throws -> [VideoTag] { [] }
}

#Preview(traits: .commonPreviewTrait) {
    @Previewable @Namespace var animationNamespace

    SearchView(
        animationNamespace: animationNamespace,
        viewModel: SearchViewModel(service: PreviewSearchService(), session: PreviewSearchSession())
    )
}
