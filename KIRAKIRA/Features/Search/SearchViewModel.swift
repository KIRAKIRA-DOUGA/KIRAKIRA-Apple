import Foundation

@MainActor
protocol SearchSessionProviding: AnyObject {
    var sessionID: UUID { get }
    var searchHistoryOwner: String { get }
}

extension AuthSession: SearchSessionProviding {
    var searchHistoryOwner: String { credentials?.uuid ?? "guest" }
}

@MainActor
@Observable
final class SearchViewModel {
    var query = ""
    var scope: SearchMode = .keyword
    var tokens: [VideoTag] = []
    private(set) var submitted: SearchCriteria?
    /// Changes on every submission, so resubmitting the same keyword still starts a new search.
    private(set) var submissionID = 0
    private(set) var results: LoadingState<[ThumbVideoItem]> = .idle
    private(set) var tagSuggestions: LoadingState<[VideoTag]> = .idle
    private(set) var history: [SearchHistoryEntry] = []
    private(set) var sort: SearchSort = .relevance
    private(set) var order: SearchOrder = .descending

    private let service: any VideoSearchServiceProtocol
    private let historyStore: SearchHistoryStore
    private let session: any SearchSessionProviding
    private let tagLookupDelay: Duration
    private var syncedRevision: UUID?
    private var completedSubmission: Int?

    var sortedResults: [ThumbVideoItem] {
        sortedSearchVideos(results.value ?? [], sort: sort, order: order)
    }

    init(
        service: any VideoSearchServiceProtocol,
        historyStore: SearchHistoryStore? = nil,
        session: any SearchSessionProviding,
        tagLookupDelay: Duration = .milliseconds(300)
    ) {
        self.service = service
        self.historyStore = historyStore ?? SearchHistoryStore()
        self.session = session
        self.tagLookupDelay = tagLookupDelay
    }

    convenience init(
        apiService: any APIServiceProtocol,
        session: AuthSession,
        historyStore: SearchHistoryStore? = nil,
        tagLookupDelay: Duration = .milliseconds(300)
    ) {
        self.init(
            service: VideoSearchService(apiService: apiService, session: session),
            historyStore: historyStore,
            session: session,
            tagLookupDelay: tagLookupDelay
        )
    }

    func submitKeyword() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            clearResults()
            return
        }
        query = trimmed
        let criteria = SearchCriteria.keyword(trimmed)
        // A new query must not present the previous query's results as its own "previous".
        if criteria != submitted { results = .idle }
        submitted = criteria
        submissionID += 1
        history = historyStore.record(SearchHistoryEntry(keyword: trimmed, tags: []), owner: session.searchHistoryOwner)
    }

    func tokensChanged() {
        let tagIDs = Set(tokens.map(\.tagId).filter { $0 > 0 }).sorted()
        guard !tagIDs.isEmpty else {
            clearResults()
            return
        }
        let criteria = SearchCriteria.tags(tagIDs)
        guard criteria != submitted else { return }
        submitted = criteria
        submissionID += 1
        history = historyStore.record(
            SearchHistoryEntry(keyword: nil, tags: tokens.filter { $0.tagId > 0 }),
            owner: session.searchHistoryOwner
        )
    }

    func selectScope(_ newScope: SearchMode) {
        guard newScope != scope else { return }
        scope = newScope
        scopeChanged()
    }

    func submitTagQuery() {
        // Submitting with an empty field (e.g. right after picking a suggestion) must not add another tag.
        guard scope == .tag,
            !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            case .success(let tags) = tagSuggestions,
            let tag = tags.first
        else { return }
        addTag(tag)
    }

    func addTag(_ tag: VideoTag) {
        guard scope == .tag else { return }
        if !tokens.contains(where: { $0.tagId == tag.tagId }) {
            tokens.append(tag)
        }
        query = ""
        tagSuggestions = .idle
        tokensChanged()
    }

    private func scopeChanged() {
        clearResults()
        if scope == .tag, !tokens.isEmpty {
            tokensChanged()
        }
    }

    func useHistory(_ entry: SearchHistoryEntry) {
        if let keyword = entry.keyword {
            scope = .keyword
            tokens = []
            query = keyword
            submitKeyword()
        } else {
            scope = .tag
            query = ""
            tokens = entry.tags
            tokensChanged()
        }
    }

    func removeHistory(_ entry: SearchHistoryEntry) {
        history = historyStore.remove(id: entry.id, owner: session.searchHistoryOwner)
    }

    func clearHistory() {
        historyStore.clear(owner: session.searchHistoryOwner)
        history = []
    }

    func selectSort(_ newValue: SearchSort) {
        sort = newValue
    }

    func selectOrder(_ newValue: SearchOrder) {
        order = newValue
    }

    /// `.task` also runs when the tab or a covered screen reappears; only a real session transition resets the search.
    func sessionDidChange() {
        guard syncedRevision != session.sessionID else { return }
        syncedRevision = session.sessionID
        query = ""
        tokens = []
        clearResults()
        tagSuggestions = .idle
        history = historyStore.entries(owner: session.searchHistoryOwner)
    }

    /// Skips a reload when the view reappears after this submission already loaded.
    func loadIfNeeded() async {
        guard completedSubmission != submissionID else { return }
        await load()
    }

    func load() async {
        guard let criteria = submitted else { return }
        let revision = session.sessionID
        let submission = submissionID
        results.beginLoading()

        do {
            let videos: [ThumbVideoItem]
            switch criteria {
            case .keyword(let keyword):
                videos = try await service.searchVideos(keyword: keyword)
            case .tags(let tagIDs):
                videos = try await service.searchVideos(tagIDs: tagIDs)
            }
            try Task.checkCancellation()
            guard submitted == criteria, session.sessionID == revision else { return }
            results = videos.isEmpty ? .empty : .success(videos)
            completedSubmission = submission
        } catch is CancellationError {
            // A cancelled superseded query must not touch the new query's loading state.
            guard submitted == criteria, session.sessionID == revision else { return }
            results.cancelLoading()
        } catch {
            guard submitted == criteria, session.sessionID == revision else { return }
            results = .error(error.localizedDescription)
        }
    }

    func lookupTags() async {
        guard scope == .tag else { return }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            tagSuggestions = .idle
            return
        }
        let revision = session.sessionID
        do {
            try await Task.sleep(for: tagLookupDelay)
        } catch {
            return
        }
        guard isCurrentLookup(query: trimmed, revision: revision) else { return }
        tagSuggestions.beginLoading()

        do {
            let tags = try await service.searchTags(query: trimmed)
            try Task.checkCancellation()
            guard isCurrentLookup(query: trimmed, revision: revision) else { return }
            let selected = Set(tokens.map(\.tagId))
            let filtered = tags.filter { !selected.contains($0.tagId) }
            tagSuggestions = filtered.isEmpty ? .empty : .success(filtered)
        } catch is CancellationError {
            guard isCurrentLookup(query: trimmed, revision: revision) else { return }
            tagSuggestions.cancelLoading()
        } catch {
            guard isCurrentLookup(query: trimmed, revision: revision) else { return }
            tagSuggestions = .error(error.localizedDescription)
        }
    }

    private func isCurrentLookup(query: String, revision: UUID) -> Bool {
        scope == .tag
            && self.query.trimmingCharacters(in: .whitespacesAndNewlines) == query
            && session.sessionID == revision
    }

    private func clearResults() {
        submitted = nil
        completedSubmission = nil
        results = .idle
    }
}
