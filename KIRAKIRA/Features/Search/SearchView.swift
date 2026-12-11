import Flow
import SwiftUI

struct SearchView: View {
    @Environment(AppServices.self) private var services
    let animationNamespace: Namespace.ID
    private let injectedViewModel: SearchViewModel?

    init(animationNamespace: Namespace.ID, viewModel: SearchViewModel? = nil) {
        self.animationNamespace = animationNamespace
        self.injectedViewModel = viewModel
    }

    var body: some View {
        SearchContentView(
            animationNamespace: animationNamespace,
            services: services,
            injectedViewModel: injectedViewModel
        )
    }
}

private struct SearchContentView: View {
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppSetting(\.videoDisplayStyle) private var videoDisplayStyle
    let services: AppServices
    @State private var viewModel: SearchViewModel
    @State private var isConfirmingHistoryClear = false
    let animationNamespace: Namespace.ID

    private let columns: [GridItem] = [
        GridItem(.adaptive(minimum: 140), spacing: 10),
    ]

    init(animationNamespace: Namespace.ID, services: AppServices, injectedViewModel: SearchViewModel?) {
        self.animationNamespace = animationNamespace
        self.services = services
        viewModel = injectedViewModel ?? SearchViewModel(apiService: services.apiService, session: services.auth.session)
    }

    private struct LoadKey: Hashable {
        let criteria: SearchCriteria?
        let submission: Int
        let sessionID: UUID
    }

    private struct TagLookupKey: Hashable {
        let scope: SearchMode
        let query: String
    }

    var body: some View {
        @Bindable var viewModel = viewModel

        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemGroupedBackground).ignoresSafeArea())
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: viewModel.submitted)
                .navigationTitle(.search)
                .toolbarTitleDisplayMode(.inlineLarge)
                .searchable(
                    text: $viewModel.query,
                    tokens: searchTokens,
                    prompt: Text(viewModel.scope == .keyword ? .searchPromptKeyword : .searchPromptTag)
                ) { tag in
                    Text(verbatim: tag.displayName(locale: locale))
                }
                .searchScopes(scopeBinding, activation: .onSearchPresentation) {
                    ForEach(SearchMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .searchSuggestions {
                    searchSuggestions
                }
                .onSubmit(of: .search) {
                    switch viewModel.scope {
                    case .keyword:
                        viewModel.submitKeyword()
                    case .tag:
                        viewModel.submitTagQuery()
                    }
                }
                .onChange(of: viewModel.tokens.map(\.tagId)) {
                    viewModel.tokensChanged()
                }
                .task(id: services.auth.session.snapshot.id) {
                    viewModel.sessionDidChange()
                }
                .task(
                    id: LoadKey(
                        criteria: viewModel.submitted,
                        submission: viewModel.submissionID,
                        sessionID: services.auth.session.snapshot.id
                    )
                ) {
                    await viewModel.loadIfNeeded()
                }
                .task(id: TagLookupKey(scope: viewModel.scope, query: viewModel.query)) {
                    await viewModel.lookupTags()
                }
                .navigationDestination(for: Category.self) { category in
                    CategoryVideoListView(category: category, animationNamespace: animationNamespace)
                }
                .toolbar {
                    if viewModel.results.value != nil {
                        ToolbarItem(placement: .topBarTrailing) {
                            sortAndViewMenu
                        }
                    }
                }
        }
    }

    /// Tokens belong to the tag scope; a keyword search never shows stale tokens,
    /// and a keyword-scope write must not erase the selected tags.
    private var searchTokens: Binding<[VideoTag]> {
        Binding(
            get: { viewModel.scope == .tag ? viewModel.tokens : [] },
            set: { if viewModel.scope == .tag { viewModel.tokens = $0 } },
        )
    }

    private var scopeBinding: Binding<SearchMode> {
        Binding(
            get: { viewModel.scope },
            set: { viewModel.selectScope($0) },
        )
    }

    @ViewBuilder
    private var content: some View {
        if viewModel.submitted == nil {
            home
        } else {
            results
        }
    }

    // MARK: - Search home

    private var home: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if !viewModel.history.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(.searchRecent)
                                .font(.headline)
                            Spacer()
                            Button(.searchHistoryClear) {
                                isConfirmingHistoryClear = true
                            }
                            .font(.subheadline)
                            .confirmationDialog(
                                .searchHistoryClearTitle,
                                isPresented: $isConfirmingHistoryClear,
                                titleVisibility: .visible
                            ) {
                                Button(.searchHistoryClearAction, role: .destructive) {
                                    viewModel.clearHistory()
                                }
                                Button(.actionCancel, role: .cancel) {}
                            }
                        }
                        GlassEffectContainer {
                            HFlow(itemSpacing: 8, rowSpacing: 8) {
                                ForEach(viewModel.history) { entry in
                                    historyChip(entry)
                                }
                            }
                        }
                    }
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

    private func historyChip(_ entry: SearchHistoryEntry) -> some View {
        Button {
            viewModel.useHistory(entry)
        } label: {
            if let keyword = entry.keyword {
                Label(keyword, systemImage: "magnifyingglass")
                    .lineLimit(1)
            } else {
                tagHistoryLabel(entry.tags.map { $0.displayName(locale: locale) })
            }
        }
        .buttonStyle(.glass)
        .contextMenu {
            Button(.searchHistoryRemove, systemImage: "trash", role: .destructive) {
                viewModel.removeHistory(entry)
            }
        }
    }

    /// Shows each tag of a history entry as its own pill, collapsing long selections into a "+N" pill.
    private func tagHistoryLabel(_ names: [String]) -> some View {
        let visible = names.prefix(3)
        let hidden = names.count - visible.count
        return HStack(spacing: 6) {
            Image(systemName: "tag")
            ForEach(Array(visible.enumerated()), id: \.offset) { _, name in
                tagPill(Text(verbatim: name))
            }
            if hidden > 0 {
                tagPill(Text(verbatim: "+\(hidden)"))
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(names, format: .list(type: .and)))
    }

    private func tagPill(_ text: Text) -> some View {
        text
            .font(.subheadline)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(.fill.tertiary, in: Capsule())
    }

    // MARK: - Results

    private var results: some View {
        Group {
            switch viewModel.results {
            case .idle, .loading(previous: .none):
                stateContainer { LoadingView() }
            case .empty:
                stateContainer { emptyResults }
            case .error(let message):
                stateContainer { ErrorView(errorMessage: message) }
            case .loading(previous: .some), .success:
                VideoListView(videos: viewModel.sortedResults, animationNamespace: animationNamespace)
                    .navigationSubtitle(Text(.searchResultCount(count: viewModel.sortedResults.count)))
            }
        }
        .refreshable {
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

    // MARK: - Suggestions

    @ViewBuilder
    private var searchSuggestions: some View {
        switch viewModel.scope {
        case .keyword:
            ForEach(keywordSuggestions) { entry in
                Button {
                    viewModel.useHistory(entry)
                } label: {
                    Label(entry.keyword ?? "", systemImage: "clock.arrow.circlepath")
                }
            }
        case .tag:
            switch viewModel.tagSuggestions {
            case .loading:
                HStack {
                    ProgressView()
                    Text(String(viewModel.query.trimmingCharacters(in: .whitespacesAndNewlines)))
                        .foregroundStyle(.secondary)
                }
            case .success(let tags):
                ForEach(tags) { tag in
                    Button {
                        viewModel.addTag(tag)
                    } label: {
                        tagSuggestionRow(tag)
                    }
                }
            case .empty:
                Text(.searchTagsEmpty)
                    .foregroundStyle(.secondary)
            case .error(let message):
                Text(message)
                    .foregroundStyle(.secondary)
            case .idle:
                EmptyView()
            }
        }
    }

    private func tagSuggestionRow(_ tag: VideoTag) -> some View {
        let name = tag.displayName(locale: locale)
        let original = tag.tagNameList
            .flatMap(\.tagName)
            .first { $0.isOriginalTagName && $0.name != name }?.name
        return Label {
            VStack(alignment: .leading) {
                Text(verbatim: name)
                if let original {
                    Text(verbatim: original)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        } icon: {
            Image(systemName: "tag")
        }
    }

    private var keywordSuggestions: [SearchHistoryEntry] {
        let trimmed = viewModel.query.trimmingCharacters(in: .whitespacesAndNewlines)
        return Array(
            viewModel.history.lazy
                .filter { entry in
                    guard let keyword = entry.keyword else { return false }
                    return trimmed.isEmpty || keyword.localizedCaseInsensitiveContains(trimmed)
                }
                .prefix(6)
        )
    }

    // MARK: - Toolbar

    private var sortAndViewMenu: some View {
        Menu {
            Picker(selection: sortBinding) {
                ForEach(SearchSort.allCases) { sort in
                    Text(sort.title).tag(sort)
                }
            } label: {
                Text(.searchSortBy)
            }
            .pickerStyle(.inline)

            if viewModel.sort != .relevance {
                Picker(selection: orderBinding) {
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

    private var sortBinding: Binding<SearchSort> {
        Binding(
            get: { viewModel.sort },
            set: { viewModel.selectSort($0) },
        )
    }

    private var orderBinding: Binding<SearchOrder> {
        Binding(
            get: { viewModel.order },
            set: { viewModel.selectOrder($0) },
        )
    }
}

private struct CategoryCard: View {
    let name: String
    let icon: String
    let color: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 20)
            .foregroundStyle(Color(.secondarySystemGroupedBackground))
            .frame(minHeight: 100)
            .overlay(alignment: .leading) {
                HStack {
                    VStack(alignment: .leading, spacing: 8) {
                        Image(systemName: icon)
                            .font(.title3)
                            .foregroundStyle(color)
                            .frame(width: 36, height: 36)
                            .background(color.opacity(0.15), in: Circle())
                        Spacer()
                        Text(name)
                            .bold()
                    }
                    .padding()
                    Spacer()
                }
            }
    }
}

private extension SearchMode {
    var title: LocalizedStringResource {
        switch self {
        case .keyword: .searchScopeKeyword
        case .tag: .searchScopeTag
        }
    }
}

private extension SearchSort {
    var title: LocalizedStringResource {
        switch self {
        case .relevance: .searchSortRelevance
        case .uploadDate: .searchSortUploadDate
        case .views: .searchSortViews
        case .duration: .searchSortDuration
        }
    }
}

private extension SearchOrder {
    var title: LocalizedStringResource {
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
