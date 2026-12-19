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
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            if query.isEmpty { isComposingIME = false }
            if scope == .tag {
                invalidateSuggestions()
            } else if trimmedQuery.isEmpty {
                clearResults()
            }
        }
    }
    var scope: SearchMode = .keyword {
        didSet {
            guard scope != oldValue else { return }
            isComposingIME = false
            invalidateSuggestions()
            clearResults()
            if scope == .tag, !tokens.isEmpty { submitTags() }
        }
    }
    var isComposingIME = false {
        didSet {
            // Committing marked text can leave the string unchanged.
            if scope == .tag, oldValue != isComposingIME { invalidateSuggestions() }
        }
    }

    private var tokens: [VideoTag] = []

    /// SwiftUI can write an empty token list after switching back to keywords.
    var searchTokens: [VideoTag] {
        get { scope == .tag ? tokens : [] }
        set {
            guard scope == .tag else { return }
            // Ignore a late tap on a suggestion from a previous query.
            let additions = newValue.filter { !tokens.contains($0) }
            if !additions.isEmpty {
                let available = tagSuggestions.value ?? recentTagSuggestions
                guard additions.allSatisfy(available.contains) else { return }
                // Clear the draft before a native completion can also trigger Return.
                query = ""
            }
            setTags(newValue)
        }
    }

    private(set) var submitted: SearchCriteria?
    /// Changes on every submission, so resubmitting the same keyword still starts a new search.
    private(set) var submissionID = 0
    private(set) var results: LoadingState<[ThumbVideoItem]> = .idle
    private(set) var tagSuggestions: LoadingState<[VideoTag]> = .idle
    private(set) var tagLookupID = UUID()
    private(set) var history: [SearchHistoryEntry] = []
    var sort: SearchSort = .relevance
    var order: SearchOrder = .descending

    private let service: any VideoSearchServiceProtocol
    private let historyStore: SearchHistoryStore
    private let session: any SearchSessionProviding
    private let tagLookupDelay: Duration
    private var syncedRevision: UUID?
    private var completedSubmission: Int?

    private var pendingTagSubmit = false
    private var editingHistoryID: String?

    var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var showsResults: Bool {
        switch submitted {
        case .keyword(let keyword): !isComposingIME && trimmedQuery == keyword
        case .tags: true
        case nil: false
        }
    }

    var keywordSuggestions: [String] {
        let text = trimmedQuery
        guard !isComposingIME, submitted != .keyword(text) else { return [] }
        return Array(
            history.lazy.compactMap(\.keyword).filter {
                if text.isEmpty { return true }
                return $0.localizedCaseInsensitiveContains(text) && $0.caseInsensitiveCompare(text) != .orderedSame
            }.prefix(6)
        )
    }

    var recentTagSuggestions: [VideoTag] {
        guard scope == .tag, !isComposingIME, trimmedQuery.isEmpty, tokens.isEmpty, case .idle = tagSuggestions else {
            return []
        }
        var seen = Set<Int>()
        var result: [VideoTag] = []
        for entry in history where entry.keyword == nil {
            for tag in entry.tags where tag.tagId > 0 && seen.insert(tag.tagId).inserted {
                result.append(tag)
                if result.count == 6 { return result }
            }
        }
        return result
    }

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

    func submit() {
        guard !isComposingIME else { return }
        let text = trimmedQuery
        switch scope {
        case .keyword:
            guard !text.isEmpty else {
                clearResults()
                return
            }
            query = text
            submit(.keyword(text), entry: SearchHistoryEntry(keyword: text, tags: []))
        case .tag:
            guard !text.isEmpty else { return }
            switch tagSuggestions {
            case .idle, .loading:
                // Return during the debounce or request belongs only to this lookup.
                pendingTagSubmit = true
            case .success(let tags):
                let matches = tags.filter { $0.hasName(text) }
                guard matches.count == 1 else { return }
                searchTokens += matches
            case .empty, .error:
                break
            }
        }
    }

    private func setTags(_ tags: [VideoTag]) {
        var seen = Set<Int>()
        tokens = tags.filter { $0.tagId > 0 && seen.insert($0.tagId).inserted }
        submitTags()
    }

    private func submitTags() {
        invalidateSuggestions()
        guard !tokens.isEmpty else {
            clearResults()
            return
        }
        let criteria = SearchCriteria.tags(tokens.map(\.tagId).sorted())
        guard criteria != submitted else { return }
        submit(criteria, entry: SearchHistoryEntry(keyword: nil, tags: tokens))
    }

    private func submit(_ criteria: SearchCriteria, entry: SearchHistoryEntry) {
        if criteria != submitted { results = .idle }
        submitted = criteria
        submissionID += 1

        // Replace only intermediate combinations created during this edit, never an older saved search.
        let isNewTagSearch = entry.keyword == nil && !history.contains { $0.id == entry.id }
        history = historyStore.record(entry, owner: session.searchHistoryOwner, replacing: editingHistoryID)
        editingHistoryID = isNewTagSearch ? entry.id : nil
    }

    func useHistory(_ entry: SearchHistoryEntry) {
        isComposingIME = false
        tokens = []
        editingHistoryID = nil
        if let keyword = entry.keyword {
            scope = .keyword
            query = keyword
            submit()
        } else {
            scope = .tag
            query = ""
            setTags(entry.tags)
        }
    }

    func removeHistory(_ entry: SearchHistoryEntry) {
        history = historyStore.remove(id: entry.id, owner: session.searchHistoryOwner)
    }

    func clearHistory() {
        historyStore.clear(owner: session.searchHistoryOwner)
        history = []
    }

    func endSearchEditing() {
        // A later visit can restore the same text and tokens, but starts a new edit.
        pendingTagSubmit = false
        editingHistoryID = nil
    }

    /// `.task` also runs when the tab or a covered screen reappears; only a real session transition resets the search.
    func sessionDidChange() {
        guard syncedRevision != session.sessionID else { return }
        syncedRevision = session.sessionID
        isComposingIME = false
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
        guard let criteria = submitted, !Task.isCancelled else { return }
        let revision = session.sessionID
        let submission = submissionID
        // A pull-to-refresh can outlive a new submission of the very same criteria.
        var isCurrent: Bool { submissionID == submission && submitted == criteria && session.sessionID == revision }
        let previous = results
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
            guard isCurrent else { return }
            results = videos.isEmpty ? .empty : .success(videos)
            completedSubmission = submission
        } catch is CancellationError {
            // A cancelled superseded query must not touch the new query's loading state.
            guard isCurrent else { return }
            // Empty and error states have no previous value. Returning to idle would leave the spinner up.
            if previous.isLoading {
                results.cancelLoading()
            } else {
                results = previous
            }
        } catch {
            guard isCurrent else { return }
            results = .error(error.localizedDescription)
        }
    }

    private func invalidateSuggestions() {
        // Invalidate synchronously, before SwiftUI starts the next debounced lookup.
        tagSuggestions = .idle
        pendingTagSubmit = false
        tagLookupID = UUID()
    }

    func lookupTags() async {
        // Wait for CJK IME marked text (such as uncommitted Pinyin) to commit before querying tags.
        guard scope == .tag, !isComposingIME else { return }
        let trimmed = trimmedQuery
        guard !trimmed.isEmpty else {
            tagSuggestions = .idle
            return
        }
        let revision = session.sessionID
        let lookup = tagLookupID
        var isCurrent: Bool { tagLookupID == lookup && session.sessionID == revision && !isComposingIME }
        do {
            try await Task.sleep(for: tagLookupDelay)
        } catch {
            return
        }
        guard isCurrent, !Task.isCancelled else { return }
        tagSuggestions.beginLoading()

        do {
            let tags = try await service.searchTags(query: trimmed)
            try Task.checkCancellation()
            guard isCurrent else { return }
            let selected = Set(tokens.map(\.tagId))
            let filtered = tags.filter { !selected.contains($0.tagId) }
            tagSuggestions = filtered.isEmpty ? .empty : .success(filtered)
            if pendingTagSubmit {
                pendingTagSubmit = false
                submit()
            }
        } catch is CancellationError {
            guard isCurrent else { return }
            tagSuggestions.cancelLoading()
        } catch {
            guard isCurrent else { return }
            tagSuggestions = .error(error.localizedDescription)
        }
    }

    private func clearResults() {
        editingHistoryID = nil
        submitted = nil
        completedSubmission = nil
        results = .idle
    }
}

extension VideoTag {
    fileprivate func hasName(_ text: String) -> Bool {
        tagNameList.contains { group in
            group.tagName.contains { $0.name.caseInsensitiveCompare(text) == .orderedSame }
        }
    }
}
