import Foundation
import Testing

@testable import KIRAKIRA

@Suite
@MainActor
final class SearchViewModelTests {
    private let suiteName: String
    private let defaults: UserDefaults

    init() throws {
        let suiteName = "SearchViewModelTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        self.suiteName = suiteName
        self.defaults = defaults
    }

    deinit {
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func makeViewModel(
        service: MockVideoSearchService? = nil,
        session: MockSearchSession? = nil
    ) -> SearchViewModel {
        SearchViewModel(
            service: service ?? MockVideoSearchService(),
            historyStore: SearchHistoryStore(defaults: defaults),
            session: session ?? MockSearchSession(),
            tagLookupDelay: .zero
        )
    }

    @Test
    func submitTrimsQueryAndRecordsHistory() async {
        let service = MockVideoSearchService()
        let model = makeViewModel(service: service)
        model.query = "  kirakira  "
        model.submit()
        #expect(model.query == "kirakira")
        #expect(model.submitted == .keyword("kirakira"))
        #expect(model.results == .idle)
        #expect(model.history.map(\.keyword) == ["kirakira"])
        await model.load()
        #expect(model.results == .empty)
        #expect(service.keywordCalls == 1)
    }

    @Test
    func emptySubmitClearsResults() async {
        let service = MockVideoSearchService()
        service.keywordHandler = { _ in [SearchTestSupport.video(1)] }
        let model = makeViewModel(service: service)
        model.query = "a"
        model.submit()
        await model.load()
        #expect(model.results.value?.map(\.videoId) == [1])
        model.query = "   "
        model.submit()
        #expect(model.submitted == nil)
        #expect(model.results == .idle)
    }

    @Test
    func clearingKeywordWithoutSubmittingReturnsToSearchHome() async {
        let model = makeViewModel()
        for cleared in ["", "  "] {
            model.query = "previous"
            model.submit()
            await model.loadIfNeeded()
            model.query = cleared
            #expect(model.submitted == nil)
            #expect(model.results == .idle)
        }
    }

    @Test
    func changedTagCombinationDoesNotReusePreviousResults() async {
        let service = MockVideoSearchService()
        service.tagHandler = { _ in [SearchTestSupport.video(1)] }
        let model = makeViewModel(service: service)
        service.suggestionHandler = { _ in [SearchTestSupport.tag(2)] }
        model.useHistory(SearchHistoryEntry(keyword: nil, tags: [SearchTestSupport.tag(1)]))
        await model.loadIfNeeded()
        #expect(model.results.value?.count == 1)
        model.query = "tag"
        await model.lookupTags()
        model.searchTokens.append(SearchTestSupport.tag(2))
        #expect(model.submitted == .tags([1, 2]))
        #expect(model.results == .idle)
    }

    @Test
    func tokenRemovalCallbackDoesNotClearKeywordHistorySubmission() {
        let model = makeViewModel()
        model.useHistory(SearchHistoryEntry(keyword: nil, tags: [SearchTestSupport.tag(1)]))
        model.scope = .keyword
        #expect(model.searchTokens.isEmpty)
        model.useHistory(SearchHistoryEntry(keyword: "live", tags: []))
        model.searchTokens = []  // A delayed write from the search field.
        #expect(model.searchTokens.isEmpty)
        #expect(model.submitted == .keyword("live"))
    }

    @Test
    func oldSuggestionCannotBeSubmittedOrTappedWhileDebouncing() async {
        let service = MockVideoSearchService()
        let old = SearchTestSupport.tag(1)
        service.suggestionHandler = { _ in [old] }
        let model = makeViewModel(service: service)
        model.scope = .tag
        model.query = "old"
        await model.lookupTags()
        model.query = "new"
        model.submit()
        model.searchTokens.append(old)
        #expect(model.tagSuggestions == .idle)
        #expect(model.searchTokens.isEmpty)
        #expect(model.query == "new")
    }

    @Test
    func returningToSameTagQueryIgnoresEarlierLookup() async {
        let service = MockVideoSearchService()
        let gate = AsyncGate<[VideoTag]>()
        service.suggestionHandler = { _ in try await gate.value() }
        let model = makeViewModel(service: service)
        model.scope = .tag
        model.query = "one"
        let old = Task { await model.lookupTags() }
        await gate.waitUntilStarted()
        model.query = "two"
        model.query = "one"
        service.suggestionHandler = { _ in [SearchTestSupport.tag(2)] }
        await model.lookupTags()
        gate.resume(.success([SearchTestSupport.tag(1)]))
        await old.value
        #expect(model.tagSuggestions == .success([SearchTestSupport.tag(2)]))
    }

    @Test
    func resubmissionOfSameKeywordOwnsResultsAfterLateRefresh() async {
        let service = MockVideoSearchService()
        let model = makeViewModel(service: service)
        service.keywordHandler = { _ in [SearchTestSupport.video(1)] }
        model.query = "same"
        model.submit()
        await model.loadIfNeeded()

        let gate = AsyncGate<[ThumbVideoItem]>()
        service.keywordHandler = { _ in try await gate.value() }
        let refresh = Task { await model.load() }
        await gate.waitUntilStarted()
        service.keywordHandler = { _ in [SearchTestSupport.video(3)] }
        model.submit()
        await model.loadIfNeeded()
        gate.resume(.success([SearchTestSupport.video(2)]))
        await refresh.value
        #expect(model.results.value?.map(\.videoId) == [3])
        #expect(service.keywordCalls == 3)
    }

    @Test
    func newQueryResetsResultsButRefreshKeepsPreviousVisible() async {
        let service = MockVideoSearchService()
        let first = [SearchTestSupport.video(1)]
        let gate = AsyncGate<[ThumbVideoItem]>()
        let nextGate = AsyncGate<[ThumbVideoItem]>()
        service.keywordHandler = { _ in first }
        let model = makeViewModel(service: service)

        model.query = "one"
        model.submit()
        await model.load()
        #expect(model.results == .success(first))

        // A refresh of the same query keeps previous results visible while loading.
        service.keywordHandler = { _ in try await gate.value() }
        let refresh = Task { await model.load() }
        await gate.waitUntilStarted()
        #expect(model.results == .loading(previous: first))
        gate.resume(.success(first))
        await refresh.value

        // A new query never shows the previous query's results as "previous".
        model.query = "two"
        model.submit()
        #expect(model.results == .idle)
        #expect(model.submitted == .keyword("two"))
        service.keywordHandler = { _ in try await nextGate.value() }
        let next = Task { await model.load() }
        await nextGate.waitUntilStarted()
        #expect(model.results == .loading(previous: nil))
        nextGate.resume(.success([SearchTestSupport.video(2)]))
        await next.value
        #expect(model.results.value?.map(\.videoId) == [2])
    }

    @Test
    func resubmittingSameKeywordStartsNewSearchAndKeepsResultsVisible() async {
        let service = MockVideoSearchService()
        let videos = [SearchTestSupport.video(1)]
        service.keywordHandler = { _ in videos }
        let model = makeViewModel(service: service)
        model.query = "same"
        model.submit()
        await model.loadIfNeeded()
        let firstSubmission = model.submissionID

        model.query = "same"
        model.submit()

        #expect(model.submissionID != firstSubmission)
        #expect(model.results == .success(videos))
        await model.loadIfNeeded()
        #expect(service.keywordCalls == 2)
    }

    @Test
    func loadIfNeededSkipsCompletedSubmissionButRetriesCancelledOne() async {
        let service = MockVideoSearchService()
        service.keywordHandler = { _ in throw CancellationError() }
        let model = makeViewModel(service: service)
        model.query = "one"
        model.submit()
        await model.loadIfNeeded()

        service.keywordHandler = { _ in [SearchTestSupport.video(1)] }
        await model.loadIfNeeded()
        await model.loadIfNeeded()

        #expect(service.keywordCalls == 2)
        #expect(model.results.value?.map(\.videoId) == [1])
    }

    @Test
    func tagCriteriaAfterCompletedKeywordSearchLoads() async {
        let service = MockVideoSearchService()
        service.keywordHandler = { _ in [SearchTestSupport.video(1)] }
        service.tagHandler = { _ in [SearchTestSupport.video(2)] }
        let model = makeViewModel(service: service)
        model.query = "one"
        model.submit()
        await model.loadIfNeeded()

        model.useHistory(SearchHistoryEntry(keyword: nil, tags: [SearchTestSupport.tag(3)]))
        await model.loadIfNeeded()

        #expect(service.tagCalls == 1)
        #expect(model.results.value?.map(\.videoId) == [2])
    }

    @Test
    func sessionDidChangeKeepsSearchWithoutSessionTransition() async {
        let service = MockVideoSearchService()
        service.keywordHandler = { _ in [SearchTestSupport.video(1)] }
        let session = MockSearchSession()
        let model = makeViewModel(service: service, session: session)
        model.sessionDidChange()
        model.query = "kept"
        model.submit()
        await model.loadIfNeeded()

        // Reappearing (tab switch or closing the player) reruns the session task with the same sessionID.
        model.sessionDidChange()
        #expect(model.submitted == .keyword("kept"))
        #expect(model.results.value?.map(\.videoId) == [1])

        session.transition(to: "other-user")
        model.sessionDidChange()
        #expect(model.submitted == nil)
        #expect(model.results == .idle)
        #expect(model.query == "")
    }

    @Test
    func loadSuccessEmptyAndError() async {
        let service = MockVideoSearchService()
        let model = makeViewModel(service: service)
        service.keywordHandler = { _ in [SearchTestSupport.video(7)] }
        model.query = "ok"
        model.submit()
        await model.load()
        #expect(model.results == .success([SearchTestSupport.video(7)]))

        service.keywordHandler = { _ in [] }
        model.query = "none"
        model.submit()
        await model.load()
        #expect(model.results == .empty)

        service.keywordHandler = { _ in throw VideoSearchError.rejected }
        model.query = "fail"
        model.submit()
        await model.load()
        #expect(model.results.errorMessage == VideoSearchError.rejected.localizedDescription)
        #expect(service.keywordCalls == 3)
    }

    @Test
    func cancellationRestoresPreviousResultsOrIdle() async {
        let service = MockVideoSearchService()
        service.keywordHandler = { _ in throw CancellationError() }
        let model = makeViewModel(service: service)
        model.query = "first"
        model.submit()
        await model.load()
        #expect(model.results == .idle)

        let videos = [SearchTestSupport.video(1)]
        service.keywordHandler = { _ in videos }
        await model.load()
        #expect(model.results == .success(videos))

        service.keywordHandler = { _ in throw CancellationError() }
        await model.load()
        #expect(model.results == .success(videos))
    }

    @Test
    func sessionChangeDuringRequestDiscardsResult() async {
        let service = MockVideoSearchService()
        let session = MockSearchSession()
        let gate = AsyncGate<[ThumbVideoItem]>()
        service.keywordHandler = { _ in try await gate.value() }
        let model = makeViewModel(service: service, session: session)
        model.query = "one"
        model.submit()
        let load = Task { await model.load() }
        await gate.waitUntilStarted()
        session.transition(to: "other-user")
        model.sessionDidChange()
        gate.resume(.success([SearchTestSupport.video(1)]))
        await load.value
        #expect(model.results == .idle)
        #expect(model.results.value == nil)
    }

    @Test
    func tokenChangesBuildSortedCriteriaAndRecordHistory() {
        let service = MockVideoSearchService()
        let model = makeViewModel(service: service)
        let tags = [3, 1, 0, 3].map { SearchTestSupport.tag($0) }
        model.useHistory(SearchHistoryEntry(keyword: nil, tags: tags))
        #expect(model.searchTokens.map(\.tagId) == [3, 1])
        #expect(model.submitted == .tags([1, 3]))
        #expect(model.history.count == 1)
        #expect(model.history.first?.id == "tags:1,3")

        let submission = model.submissionID
        model.searchTokens.reverse()
        #expect(model.submissionID == submission)
        #expect(model.history.count == 1)

        model.searchTokens = []
        #expect(model.submitted == nil)
        #expect(model.results == .idle)
        #expect(service.tagCalls == 0)
    }

    @Test
    func selectScopeResubmitsExistingTokensAndSameScopeIsNoOp() {
        let service = MockVideoSearchService()
        let model = makeViewModel(service: service)
        model.useHistory(SearchHistoryEntry(keyword: nil, tags: [SearchTestSupport.tag(2)]))
        model.scope = .keyword
        model.searchTokens = []

        // Selecting the current scope changes nothing.
        model.scope = .keyword
        #expect(model.submitted == nil)

        model.scope = .tag
        #expect(model.submitted == .tags([2]))

        model.scope = .keyword
        #expect(model.submitted == nil)
        #expect(model.results == .idle)
    }

    @Test
    func submitAcceptsOnlyAnUnambiguousExactTagName() async {
        let service = MockVideoSearchService()
        let suggestions = [SearchTestSupport.tag(2, name: "tagged"), SearchTestSupport.tag(5, name: "Tag")]
        service.suggestionHandler = { _ in suggestions }
        let model = makeViewModel(service: service)
        model.scope = .tag
        model.query = "ta"
        await model.lookupTags()
        model.submit()
        #expect(model.searchTokens.isEmpty)
        #expect(model.query == "ta")
        #expect(model.tagSuggestions == .success(suggestions))

        model.query = " TAG "
        await model.lookupTags()
        model.submit()
        #expect(model.searchTokens.map(\.tagId) == [5])
        #expect(model.query == "")
        #expect(model.submitted == .tags([5]))

        model.query = "tagged"
        await model.lookupTags()
        model.submit()
        model.query = "ta"
        await model.lookupTags()
        #expect(model.tagSuggestions == .empty)
        model.submit()
        #expect(model.searchTokens.count == 2)
        #expect(model.query == "ta")
    }

    @Test
    func duplicateExactNamesRequireAnExplicitChoice() async {
        let service = MockVideoSearchService()
        let tags = [SearchTestSupport.tag(1, name: "Live"), SearchTestSupport.tag(2, name: "live")]
        service.suggestionHandler = { _ in tags }
        let model = makeViewModel(service: service)
        model.scope = .tag
        model.query = "live"
        await model.lookupTags()
        model.submit()
        #expect(model.searchTokens.isEmpty)
        #expect(model.tagSuggestions == .success(tags))
        model.searchTokens.append(tags[1])
        #expect(model.submitted == .tags([2]))
    }

    @Test
    func returnWaitsOnlyForTheCurrentLookup() async {
        let service = MockVideoSearchService()
        service.suggestionHandler = { [SearchTestSupport.tag(1, name: $0)] }
        let model = makeViewModel(service: service)
        model.scope = .tag
        model.query = "old"
        model.submit()
        model.query = "new"
        await model.lookupTags()
        #expect(model.searchTokens.isEmpty)

        model.query = "early"
        model.submit()
        await model.lookupTags()
        #expect(model.submitted == .tags([1]))

        let gate = AsyncGate<[VideoTag]>()
        service.suggestionHandler = { _ in try await gate.value() }
        model.query = "second"
        let lookup = Task { await model.lookupTags() }
        await gate.waitUntilStarted()
        model.submit()
        gate.resume(.success([SearchTestSupport.tag(2, name: "second")]))
        await lookup.value
        #expect(model.submitted == .tags([1, 2]))
        #expect(model.query.isEmpty)
    }

    @Test
    func refiningTagsReplacesOnlyNewIntermediateSearches() async {
        let service = MockVideoSearchService()
        let tags = [1, 2, 3].map { SearchTestSupport.tag($0) }
        service.suggestionHandler = { _ in tags }
        let model = makeViewModel(service: service)
        model.scope = .tag
        for tag in tags {
            model.query = "tag"
            await model.lookupTags()
            model.searchTokens.append(tag)
        }
        #expect(model.history.map(\.id) == ["tags:1,2,3"])
        model.searchTokens = []
        model.useHistory(model.history[0])
        model.searchTokens.removeLast()
        #expect(model.history.map(\.id) == ["tags:1,2", "tags:1,2,3"])
        let reopened = makeViewModel()
        reopened.sessionDidChange()
        #expect(reopened.history == model.history)
    }

    @Test
    func leavingSearchEndsPendingSubmissionAndKeepsThePreviousCombination() async {
        let service = MockVideoSearchService()
        let tags = [SearchTestSupport.tag(1), SearchTestSupport.tag(2)]
        service.suggestionHandler = { _ in tags }
        let model = makeViewModel(service: service)
        model.scope = .tag
        model.query = "tag1"
        await model.lookupTags()
        model.submit()
        model.query = "tag2"
        model.submit()
        model.endSearchEditing()

        await model.lookupTags()
        #expect(model.submitted == .tags([1]))
        model.submit()
        #expect(model.history.map(\.id) == ["tags:1,2", "tags:1"])
    }

    @Test
    func keywordDraftHidesUnrelatedResultsAndRestoresMatchingResults() async {
        let model = makeViewModel()
        model.query = "old"
        model.submit()
        await model.loadIfNeeded()
        #expect(model.showsResults)
        model.query = "ol"
        #expect(!model.showsResults)
        #expect(model.keywordSuggestions == ["old"])
        model.isComposingIME = true
        #expect(model.keywordSuggestions.isEmpty)
        model.isComposingIME = false
        model.query = "old"
        #expect(model.showsResults)
        #expect(model.keywordSuggestions.isEmpty)
        #expect(model.results == .empty)
    }

    @Test
    func cancelledRefreshRestoresEmptyResults() async {
        let service = MockVideoSearchService()
        let model = makeViewModel(service: service)
        model.query = "none"
        model.submit()
        await model.loadIfNeeded()
        #expect(model.results == .empty)
        service.keywordHandler = { _ in throw CancellationError() }
        await model.load()
        await model.loadIfNeeded()
        #expect(model.results == .empty)
    }

    @Test
    func addTagSelectsOnlyTappedSuggestionEvenIfSubmitFollows() async {
        let service = MockVideoSearchService()
        let suggestions = [SearchTestSupport.tag(2), SearchTestSupport.tag(5)]
        service.suggestionHandler = { _ in suggestions }
        let model = makeViewModel(service: service)
        model.scope = .tag
        model.query = "ta"
        await model.lookupTags()

        model.searchTokens.append(suggestions[1])
        // The system may submit the search after a suggestion is picked; that must not add the first suggestion.
        model.submit()

        #expect(model.searchTokens.map(\.tagId) == [5])
        #expect(model.query == "")
        #expect(model.tagSuggestions == .idle)
        #expect(model.submitted == .tags([5]))

        model.searchTokens.append(suggestions[1])
        #expect(model.searchTokens.map(\.tagId) == [5])
    }

    @Test
    func useHistoryKeywordAndTags() {
        let service = MockVideoSearchService()
        let model = makeViewModel(service: service)

        let keyword = SearchHistoryEntry(keyword: "怀旧", tags: [])
        model.useHistory(keyword)
        #expect(model.scope == .keyword)
        #expect(model.query == "怀旧")
        #expect(model.submitted == .keyword("怀旧"))

        let tags = SearchHistoryEntry(keyword: nil, tags: [SearchTestSupport.tag(2), SearchTestSupport.tag(5)])
        model.useHistory(tags)
        #expect(model.scope == .tag)
        #expect(model.searchTokens.map(\.tagId) == [2, 5])
        #expect(model.submitted == .tags([2, 5]))
    }

    @Test
    func useHistoryAcrossScopesKeepsSubmissionAndRecordsOnce() {
        let service = MockVideoSearchService()
        let model = makeViewModel(service: service)

        // From tag scope, a keyword entry must submit without being cleared by the scope switch.
        model.scope = .tag
        model.useHistory(SearchHistoryEntry(keyword: "live", tags: []))
        #expect(model.scope == .keyword)
        #expect(model.submitted == .keyword("live"))
        #expect(model.history.filter { $0.id == "keyword:live" }.count == 1)

        // From keyword scope, a tag entry must submit and record exactly once.
        let historyCount = model.history.count
        model.useHistory(SearchHistoryEntry(keyword: nil, tags: [SearchTestSupport.tag(4)]))
        #expect(model.scope == .tag)
        #expect(model.submitted == .tags([4]))
        #expect(model.history.count == historyCount + 1)
        #expect(model.history.filter { $0.id == "tags:4" }.count == 1)
    }

    @Test(arguments: ["new", "old"], [false, true])
    func supersededQueryFailureDoesNotTouchNewLoadingState(nextQuery: String, cancelled: Bool) async {
        let service = MockVideoSearchService()
        let oldGate = AsyncGate<[ThumbVideoItem]>()
        let newGate = AsyncGate<[ThumbVideoItem]>()
        service.keywordHandler = { _ in try await oldGate.value() }
        let model = makeViewModel(service: service)

        model.query = "old"
        model.submit()
        let oldLoad = Task { await model.load() }
        await oldGate.waitUntilStarted()

        service.keywordHandler = { _ in try await newGate.value() }
        model.query = nextQuery
        model.submit()
        let newLoad = Task { await model.load() }
        await newGate.waitUntilStarted()
        #expect(model.results == .loading(previous: nil))

        let error: Error = cancelled ? CancellationError() : VideoSearchError.rejected
        oldGate.resume(.failure(error))
        await oldLoad.value
        #expect(model.results == .loading(previous: nil))
        #expect(model.submitted == .keyword(nextQuery))

        newGate.resume(.success([SearchTestSupport.video(9)]))
        await newLoad.value
        #expect(model.results == .success([SearchTestSupport.video(9)]))
    }

    @Test
    func lookupTagsFiltersSelectedTokensAndRequiresTagScope() async {
        let service = MockVideoSearchService()
        let suggestions = [SearchTestSupport.tag(1), SearchTestSupport.tag(2), SearchTestSupport.tag(3)]
        service.suggestionHandler = { _ in suggestions }
        let model = makeViewModel(service: service)

        // Keyword scope never queries suggestions.
        model.scope = .keyword
        model.query = "tag"
        await model.lookupTags()
        #expect(service.suggestionCalls == 0)
        #expect(model.tagSuggestions == .idle)

        // Empty query returns to idle without a request.
        model.scope = .tag
        model.query = "   "
        await model.lookupTags()
        #expect(service.suggestionCalls == 0)
        #expect(model.tagSuggestions == .idle)

        model.useHistory(SearchHistoryEntry(keyword: nil, tags: [SearchTestSupport.tag(2)]))
        model.query = "tag"
        await model.lookupTags()
        #expect(service.suggestionCalls == 1)
        #expect(model.tagSuggestions == .success([suggestions[0], suggestions[2]]))

        service.suggestionHandler = { _ in throw URLError(.timedOut) }
        await model.lookupTags()
        #expect(model.tagSuggestions.errorMessage != nil)
    }

    @Test
    func imeCompositionDefersTagLookupAndBlocksProvisionalKeywordSubmit() async {
        let service = MockVideoSearchService()
        var queriedText: [String] = []
        service.suggestionHandler = { query in
            queriedText.append(query)
            return [SearchTestSupport.tag(1, name: "全部")]
        }
        let model = makeViewModel(service: service)

        // Keyword scope pauses suggestions and refuses provisional IME submission.
        model.query = "全bu"
        model.isComposingIME = true
        #expect(model.keywordSuggestions.isEmpty)
        model.submit()
        #expect(model.submitted == nil)
        #expect(model.history.isEmpty)

        model.isComposingIME = false
        model.query = "全部"
        model.submit()
        #expect(model.submitted == .keyword("全部"))

        // Tag scope skips lookup while composing, and re-triggers once composition ends.
        model.scope = .tag
        model.query = "全bu"
        model.isComposingIME = true
        let composingLookupID = model.tagLookupID
        await model.lookupTags()
        #expect(service.suggestionCalls == 0)
        #expect(model.tagSuggestions == .idle)

        // Committing the exact same text (e.g. confirming literal Latin characters) must still trigger a lookup.
        model.isComposingIME = false
        #expect(model.query == "全bu")
        #expect(model.tagLookupID != composingLookupID)

        model.query = "全部"
        await model.lookupTags()
        #expect(queriedText == ["全部"])
        #expect(model.tagSuggestions == .success([SearchTestSupport.tag(1, name: "全部")]))
    }

    @Test
    func imeCompositionDiscardsInFlightTagLookup() async {
        let service = MockVideoSearchService()
        let gate = AsyncGate<[VideoTag]>()
        service.suggestionHandler = { _ in try await gate.value() }
        let model = makeViewModel(service: service)
        model.scope = .tag
        model.query = "全"

        let lookup = Task { await model.lookupTags() }
        await gate.waitUntilStarted()
        model.isComposingIME = true
        gate.resume(.success([SearchTestSupport.tag(1)]))
        await lookup.value

        #expect(model.tagSuggestions == .idle)
    }

    @Test
    func tokenCompletionInvalidatesSuggestionsBeforeQueryClears() async {
        let service = MockVideoSearchService()
        let suggestions = [SearchTestSupport.tag(2), SearchTestSupport.tag(5)]
        service.suggestionHandler = { _ in suggestions }
        let model = makeViewModel(service: service)
        model.scope = .tag
        model.query = "tag2"
        await model.lookupTags()

        // Native `.searchCompletion(tag)` writes the token before clearing `query`.
        model.searchTokens.append(suggestions[1])
        #expect(model.query.isEmpty)
        #expect(model.tagSuggestions == .idle)
        model.submit()

        #expect(model.searchTokens.map(\.tagId) == [5])
        #expect(model.tagSuggestions == .idle)
        #expect(model.submitted == .tags([5]))
    }

    @Test
    func recentTagHistoryPreservesMultiTagEntriesAndClearsOnSelection() {
        let store = SearchHistoryStore(defaults: defaults)
        let session = MockSearchSession()
        let owner = session.searchHistoryOwner
        let entries = [
            SearchHistoryEntry(keyword: nil, tags: [SearchTestSupport.tag(1)]),
            SearchHistoryEntry(keyword: "kw", tags: []),
            SearchHistoryEntry(keyword: nil, tags: [SearchTestSupport.tag(2), SearchTestSupport.tag(3)]),
            SearchHistoryEntry(keyword: nil, tags: [SearchTestSupport.tag(4), SearchTestSupport.tag(5)]),
            SearchHistoryEntry(keyword: nil, tags: [SearchTestSupport.tag(6)]),
            SearchHistoryEntry(keyword: nil, tags: [SearchTestSupport.tag(7)]),
            SearchHistoryEntry(keyword: nil, tags: [SearchTestSupport.tag(8)]),
            SearchHistoryEntry(keyword: nil, tags: [SearchTestSupport.tag(9), SearchTestSupport.tag(10)]),
        ]
        for entry in entries {
            _ = store.record(entry, owner: owner)
        }

        let model = SearchViewModel(
            service: MockVideoSearchService(),
            historyStore: store,
            session: session,
            tagLookupDelay: .zero
        )
        model.sessionDidChange()
        model.scope = .tag

        #expect(model.recentTagHistory.count == 6)
        #expect(model.recentTagHistory.first?.tags.map(\.tagId) == [9, 10])
        #expect(model.recentTagHistory.allSatisfy { $0.keyword == nil && !$0.tags.isEmpty })

        let chosen = model.recentTagHistory[0]
        model.useHistory(chosen)

        #expect(model.searchTokens == chosen.tags)
        #expect(model.submitted == .tags([9, 10]))
        #expect(model.recentTagHistory.isEmpty)
    }
}
