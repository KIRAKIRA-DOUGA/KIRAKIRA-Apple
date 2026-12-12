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
        model.submitKeyword()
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
        model.submitKeyword()
        await model.load()
        #expect(model.results.value?.map(\.videoId) == [1])
        model.query = "   "
        model.submitKeyword()
        #expect(model.submitted == nil)
        #expect(model.results == .idle)
    }

    @Test
    func clearingKeywordWithoutSubmittingReturnsToSearchHome() async {
        let model = makeViewModel()
        for cleared in ["", "  "] {
            model.query = "previous"
            model.submitKeyword()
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
        model.selectScope(.tag)
        model.tokens = [SearchTestSupport.tag(1)]
        model.tokensChanged()
        await model.loadIfNeeded()
        #expect(model.results.value?.count == 1)
        model.tokens.append(SearchTestSupport.tag(2))
        model.tokensChanged()
        #expect(model.submitted == .tags([1, 2]))
        #expect(model.results == .idle)
    }

    @Test
    func tokenRemovalCallbackDoesNotClearKeywordHistorySubmission() {
        let model = makeViewModel()
        model.useHistory(SearchHistoryEntry(keyword: nil, tags: [SearchTestSupport.tag(1)]))
        model.selectScope(.keyword)
        #expect(!model.tokens.isEmpty)
        model.useHistory(SearchHistoryEntry(keyword: "live", tags: []))
        #expect(model.tokens.isEmpty)
        model.tokensChanged() // SwiftUI observes removal after the history button action.
        #expect(model.submitted == .keyword("live"))
    }

    @Test
    func oldSuggestionCannotBeSubmittedOrTappedWhileDebouncing() async {
        let service = MockVideoSearchService()
        let old = SearchTestSupport.tag(1)
        service.suggestionHandler = { _ in [old] }
        let model = makeViewModel(service: service)
        model.selectScope(.tag)
        model.query = "old"
        await model.lookupTags()
        model.query = "new"
        model.submitTagQuery()
        model.addTag(old)
        #expect(model.tagSuggestions == .idle)
        #expect(model.tokens.isEmpty)
        #expect(model.query == "new")
    }

    @Test
    func returningToSameTagQueryIgnoresEarlierLookup() async {
        let service = MockVideoSearchService()
        let gate = BlockingAsyncGate<[VideoTag]>()
        service.suggestionHandler = { _ in try await gate.value() }
        let model = makeViewModel(service: service)
        model.selectScope(.tag)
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
        model.submitKeyword()
        await model.loadIfNeeded()

        let gate = BlockingAsyncGate<[ThumbVideoItem]>()
        service.keywordHandler = { _ in try await gate.value() }
        let refresh = Task { await model.load() }
        await gate.waitUntilStarted()
        service.keywordHandler = { _ in [SearchTestSupport.video(3)] }
        model.submitKeyword()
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
        let gate = BlockingAsyncGate<[ThumbVideoItem]>()
        let nextGate = BlockingAsyncGate<[ThumbVideoItem]>()
        service.keywordHandler = { _ in first }
        let model = makeViewModel(service: service)

        model.query = "one"
        model.submitKeyword()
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
        model.submitKeyword()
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
        model.submitKeyword()
        await model.loadIfNeeded()
        let firstSubmission = model.submissionID

        model.query = "same"
        model.submitKeyword()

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
        model.submitKeyword()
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
        model.submitKeyword()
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
        model.submitKeyword()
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
        model.submitKeyword()
        await model.load()
        #expect(model.results == .success([SearchTestSupport.video(7)]))

        service.keywordHandler = { _ in [] }
        model.query = "none"
        model.submitKeyword()
        await model.load()
        #expect(model.results == .empty)

        service.keywordHandler = { _ in throw VideoSearchError.rejected }
        model.query = "fail"
        model.submitKeyword()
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
        model.submitKeyword()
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
        let gate = BlockingAsyncGate<[ThumbVideoItem]>()
        service.keywordHandler = { _ in try await gate.value() }
        let model = makeViewModel(service: service, session: session)
        model.query = "one"
        model.submitKeyword()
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
    func tokensChangedBuildsSortedCriteriaAndRecordsHistory() {
        let service = MockVideoSearchService()
        let model = makeViewModel(service: service)
        model.scope = .tag
        model.tokens = [SearchTestSupport.tag(3), SearchTestSupport.tag(1), SearchTestSupport.tag(0)]
        model.tokensChanged()
        #expect(model.submitted == .tags([1, 3]))
        #expect(model.history.count == 1)
        #expect(model.history.first?.id == "tags:1,3")

        model.tokensChanged()
        #expect(model.history.count == 1)

        model.tokens = []
        model.tokensChanged()
        #expect(model.submitted == nil)
        #expect(model.results == .idle)
        #expect(service.tagCalls == 0)
    }

    @Test
    func selectScopeResubmitsExistingTokensAndSameScopeIsNoOp() {
        let service = MockVideoSearchService()
        let model = makeViewModel(service: service)
        model.tokens = [SearchTestSupport.tag(2)]

        // Selecting the current scope changes nothing.
        model.selectScope(.keyword)
        #expect(model.submitted == nil)

        model.selectScope(.tag)
        #expect(model.submitted == .tags([2]))

        model.selectScope(.keyword)
        #expect(model.submitted == nil)
        #expect(model.results == .idle)
    }

    @Test
    func submitTagQueryAppendsFirstSuggestionAndClearsQuery() async {
        let service = MockVideoSearchService()
        let suggestions = [SearchTestSupport.tag(2), SearchTestSupport.tag(5)]
        service.suggestionHandler = { _ in suggestions }
        let model = makeViewModel(service: service)
        model.selectScope(.tag)
        model.query = "ta"
        await model.lookupTags()
        #expect(model.tagSuggestions == .success(suggestions))

        model.submitTagQuery()
        #expect(model.tokens.map(\.tagId) == [2])
        #expect(model.query == "")
        #expect(model.submitted == .tags([2]))

        // With every suggestion already selected there is nothing to submit.
        model.tokens = [suggestions[0], suggestions[1]]
        model.query = "ta"
        await model.lookupTags()
        #expect(model.tagSuggestions == .empty)
        model.submitTagQuery()
        #expect(model.tokens.count == 2)
        #expect(model.query == "ta")
    }

    @Test
    func addTagSelectsOnlyTappedSuggestionEvenIfSubmitFollows() async {
        let service = MockVideoSearchService()
        let suggestions = [SearchTestSupport.tag(2), SearchTestSupport.tag(5)]
        service.suggestionHandler = { _ in suggestions }
        let model = makeViewModel(service: service)
        model.selectScope(.tag)
        model.query = "ta"
        await model.lookupTags()

        model.addTag(suggestions[1])
        // The system may submit the search after a suggestion is picked; that must not add the first suggestion.
        model.submitTagQuery()

        #expect(model.tokens.map(\.tagId) == [5])
        #expect(model.query == "")
        #expect(model.tagSuggestions == .idle)
        #expect(model.submitted == .tags([5]))

        model.addTag(suggestions[1])
        #expect(model.tokens.map(\.tagId) == [5])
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
        #expect(model.tokens.map(\.tagId) == [2, 5])
        #expect(model.submitted == .tags([2, 5]))
    }

    @Test
    func useHistoryAcrossScopesKeepsSubmissionAndRecordsOnce() {
        let service = MockVideoSearchService()
        let model = makeViewModel(service: service)

        // From tag scope, a keyword entry must submit without being cleared by the scope switch.
        model.selectScope(.tag)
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
        let oldGate = BlockingAsyncGate<[ThumbVideoItem]>()
        let newGate = BlockingAsyncGate<[ThumbVideoItem]>()
        service.keywordHandler = { _ in try await oldGate.value() }
        let model = makeViewModel(service: service)

        model.query = "old"
        model.submitKeyword()
        let oldLoad = Task { await model.load() }
        await oldGate.waitUntilStarted()

        service.keywordHandler = { _ in try await newGate.value() }
        model.query = nextQuery
        model.submitKeyword()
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

        model.query = "tag"
        model.tokens = [SearchTestSupport.tag(2)]
        await model.lookupTags()
        #expect(service.suggestionCalls == 1)
        #expect(model.tagSuggestions == .success([suggestions[0], suggestions[2]]))

        service.suggestionHandler = { _ in throw URLError(.timedOut) }
        await model.lookupTags()
        #expect(model.tagSuggestions.errorMessage != nil)
    }
}
