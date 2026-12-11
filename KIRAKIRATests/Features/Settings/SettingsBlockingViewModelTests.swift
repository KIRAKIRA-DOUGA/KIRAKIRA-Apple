import Foundation
import Testing
@testable import KIRAKIRA

@Suite
@MainActor
struct SettingsBlockingViewModelTests {
    private func rule(_ value: String) -> BlockingRule {
        BlockingRule(category: .keyword, value: value, createdAt: .distantPast)
    }

    @Test
    func overviewReadsAllFiveFirstPagesConcurrentlyAndReusesThem() async {
        let categories = BlockingRuleCategory.allCases
        let gates = Dictionary(uniqueKeysWithValues: categories.map { ($0, BlockingAsyncGate<BlockingRulePage>()) })
        let service = MockBlockingService()
        service.loadHandler = { category, _, _, _ in try await #require(gates[category]).value() }
        let model = SettingsBlockingViewModel(service: service, session: MockBlockingSession())
        let keyword = model.rulesModel(for: .keyword)
        let first = rule("first")
        let load = Task { await model.loadIfNeeded() }
        for gate in gates.values { await gate.waitUntilStarted() }
        #expect(Set(service.reads.map(\.category)) == Set(categories))
        #expect(service.reads.count == categories.count)
        #expect(service.reads.allSatisfy { $0.page == 1 && $0.pageSize == 20 })
        #expect(keyword.state.value == nil)
        for (category, gate) in gates {
            gate.resume(.success(BlockingRulePage(
                entries: category == .keyword ? [first] : [],
                total: category == .keyword ? 2 : 0,
                page: 1
            )))
        }
        await load.value
        #expect(model.displayedCounts?.values == [.block: 0, .hide: 0, .tag: 0, .keyword: 2, .regex: 0])
        #expect(keyword.state.value?.entries == [first])
        #expect(model.rulesModel(for: .block).canAdd)
        #expect(!model.rulesModel(for: .block).canLoadMore)
        #expect(model.rulesModel(for: .keyword) === keyword)

        model.disappear()
        await keyword.loadIfNeeded()
        keyword.disappear()
        await model.loadIfNeeded()
        await keyword.loadIfNeeded()
        #expect(service.reads.count == categories.count)

        let second = rule("second")
        service.loadHandler = { _, page, _, _ in BlockingRulePage(entries: [second], total: 2, page: page) }
        keyword.loadMore()
        await keyword.waitForOperations()
        #expect(service.reads.last == .init(category: .keyword, page: 2, pageSize: 20, uid: 1))
        #expect(keyword.state.value?.entries == [first, second])
        #expect(service.writes.isEmpty)
    }

    @Test
    func directEntryLoadsOnlyTheRequestedCategory() async {
        let service = MockBlockingService()
        let model = SettingsBlockingViewModel(service: service, session: MockBlockingSession())
        let detail = model.rulesModel(for: .hide)
        await detail.loadIfNeeded()
        #expect(detail.canAdd)
        #expect(model.state.value == nil)
        #expect(service.reads == [.init(category: .hide, page: 1, pageSize: 20, uid: 1)])

        await detail.load()
        #expect(service.reads.map(\.category) == [.hide, .hide])
    }

    @Test
    func initialFailureCanRetryAndRefreshFailurePreservesCounts() async {
        let service = MockBlockingService()
        let first = rule("first")
        service.loadHandler = { category, page, _, _ in
            if category == .tag { throw URLError(.timedOut) }
            return BlockingRulePage(entries: [], total: 0, page: page)
        }
        let model = SettingsBlockingViewModel(service: service, session: MockBlockingSession())
        await model.load()
        #expect(model.state.errorMessage != nil)
        #expect(BlockingRuleCategory.allCases.allSatisfy { model.rulesModel(for: $0).state.value == nil })
        service.loadHandler = { category, page, _, _ in
            BlockingRulePage(entries: category == .keyword ? [first] : [], total: 3, page: page)
        }
        await model.load()
        let loaded = model.state.value
        service.loadHandler = { _, _, _, _ in throw URLError(.notConnectedToInternet) }
        await model.load()
        #expect(model.state.value == loaded)
        #expect(model.rulesModel(for: .keyword).state.value?.entries == [first])
        #expect(model.message != nil)
    }

    @Test
    func cancellationRestoresIdleOrPreviouslyLoadedCountsWithoutMessage() async {
        let service = MockBlockingService()
        let model = SettingsBlockingViewModel(service: service, session: MockBlockingSession())
        service.loadHandler = { _, _, _, _ in throw CancellationError() }
        await model.load()
        #expect(model.state.value == nil)
        #expect(!model.state.isLoading)
        #expect(model.state.errorMessage == nil)
        service.loadHandler = { _, page, _, _ in BlockingRulePage(entries: [], total: 2, page: page) }
        await model.load()
        let loaded = model.state.value
        service.loadHandler = { _, _, _, _ in throw CancellationError() }
        await model.load()
        #expect(model.state.value == loaded)
        #expect(model.message == nil)
    }

    @Test
    func lateReadAfterDisappearanceCannotReplaceNewLoadInSameSession() async {
        let gate = BlockingAsyncGate<BlockingRulePage>()
        let service = MockBlockingService()
        service.loadHandler = { category, page, _, _ in
            if category == .keyword { return try await gate.value() }
            return BlockingRulePage(entries: [], total: 0, page: page)
        }
        let model = SettingsBlockingViewModel(service: service, session: MockBlockingSession())
        let old = Task { await model.load() }
        await gate.waitUntilStarted()
        model.disappear()
        service.loadHandler = { _, page, _, _ in BlockingRulePage(entries: [], total: 7, page: page) }
        await model.load()
        gate.resume(.success(BlockingRulePage(entries: [], total: 99, page: 1)))
        await old.value
        #expect(Set(model.state.value?.values.values.map { $0 } ?? []) == [7])
        #expect(service.reads.filter { $0.category == .keyword }.count == 2)
        #expect(model.rulesModel(for: .keyword).state.value?.total == 7)
    }

    @Test
    func enteringDetailDuringOverviewRefreshDiscardsTheOldBatch() async {
        let service = MockBlockingService()
        let model = SettingsBlockingViewModel(service: service, session: MockBlockingSession())
        await model.loadIfNeeded()

        let gate = BlockingAsyncGate<BlockingRulePage>()
        service.loadHandler = { category, page, _, _ in
            if category == .keyword { return try await gate.value() }
            return BlockingRulePage(entries: [], total: 0, page: page)
        }
        let refresh = Task { await model.load() }
        await gate.waitUntilStarted()
        #expect(model.state.isRefreshing)

        model.disappear()
        let detail = model.rulesModel(for: .keyword)
        await detail.loadIfNeeded()
        #expect(detail.canAdd)
        #expect(service.reads.filter { $0.category == .keyword }.count == 2)

        let latest = rule("detail refresh")
        service.loadHandler = { _, page, _, _ in BlockingRulePage(entries: [latest], total: 1, page: page) }
        await detail.load()
        gate.resume(.success(BlockingRulePage(entries: [rule("stale")], total: 2, page: 1)))
        await refresh.value
        #expect(detail.state.value?.entries == [latest])
        #expect(model.displayedCounts?.values[.keyword] == 1)
        #expect(!model.state.isLoading)
    }

    @Test
    func overviewRefreshCannotReplaceACompletedDetailMutationWithAnOlderPage() async {
        let service = MockBlockingService()
        let model = SettingsBlockingViewModel(service: service, session: MockBlockingSession())
        await model.loadIfNeeded()
        let detail = model.rulesModel(for: .keyword)
        let gate = BlockingAsyncGate<BlockingRulePage>()
        service.loadHandler = { category, page, _, _ in
            if category == .keyword { return try await gate.value() }
            return BlockingRulePage(entries: [], total: 0, page: page)
        }
        let refresh = Task { await model.load() }
        await gate.waitUntilStarted()

        let confirmed = rule("confirmed")
        service.loadHandler = { category, page, _, _ in
            BlockingRulePage(entries: category == .keyword ? [confirmed] : [], total: category == .keyword ? 1 : 0, page: page)
        }
        detail.openEditor()
        detail.inputChanged(confirmed.value)
        detail.submitEditor()
        await detail.waitForOperations()
        #expect(model.displayedCounts?.values[.keyword] == 1)

        gate.resume(.success(BlockingRulePage(entries: [], total: 0, page: 1)))
        await refresh.value
        #expect(detail.state.value?.entries == [confirmed])
        #expect(model.displayedCounts?.values[.keyword] == 1)

        service.loadHandler = { _, page, _, _ in BlockingRulePage(entries: [], total: 0, page: page) }
        detail.remove(confirmed)
        await detail.waitForOperations()
        #expect(model.displayedCounts?.values[.keyword] == 0)
        #expect(service.writes.map(\.removing) == [false, true])
    }

    @Test
    func reentryConfirmsPendingWriteEvenAfterOverviewRefresh() async {
        let service = MockBlockingService()
        service.changeHandler = { _, _, _, _ in .unconfirmed }
        let model = SettingsBlockingViewModel(service: service, session: MockBlockingSession())
        await model.loadIfNeeded()
        let detail = model.rulesModel(for: .keyword)
        let attempted = rule("pending")

        detail.openEditor()
        detail.inputChanged(attempted.value)
        detail.submitEditor()
        await detail.waitForOperations()
        #expect(!detail.canAdd)
        detail.disappear()

        service.loadHandler = { category, page, _, _ in
            BlockingRulePage(entries: category == .keyword ? [attempted] : [], total: category == .keyword ? 1 : 0, page: page)
        }
        await model.load()
        #expect(detail.state.value?.entries == [])
        #expect(model.displayedCounts?.values[.keyword] == 0)

        await detail.loadIfNeeded()
        #expect(detail.state.value?.entries == [attempted])
        #expect(model.displayedCounts?.values[.keyword] == 1)
        #expect(detail.canAdd)
        #expect(service.writes.count == 1)
        #expect(service.reads.filter { $0.category == .keyword }.map(\.page) == [1, 0, 1, 0])
    }

    @Test
    func sessionChangeDiscardsOldCountsAndGuestDoesNotRead() async {
        let gate = BlockingAsyncGate<BlockingRulePage>()
        let service = MockBlockingService()
        let session = MockBlockingSession()
        let model = SettingsBlockingViewModel(service: service, session: session)
        await model.loadIfNeeded()
        let detail = model.rulesModel(for: .keyword)
        #expect(detail.canAdd)
        service.loadHandler = { category, page, _, _ in
            if category == .keyword { return try await gate.value() }
            return BlockingRulePage(entries: [], total: 0, page: page)
        }
        let old = Task { await model.load() }
        await gate.waitUntilStarted()
        session.transition(to: nil)
        model.synchronizeSession()
        let reads = service.reads.count
        gate.resume(.success(BlockingRulePage(entries: [], total: 99, page: 1)))
        await old.value
        await model.load()
        #expect(model.state.value == nil)
        #expect(!model.isSignedIn)
        #expect(detail.state.value == nil)
        await detail.loadIfNeeded()
        #expect(service.reads.count == reads)
    }

    @Test
    func reentryResumesInterruptedSynchronizationForConfirmedWrite() async {
        let service = MockBlockingService()
        let model = SettingsBlockingViewModel(service: service, session: MockBlockingSession())
        await model.loadIfNeeded()
        let detail = model.rulesModel(for: .keyword)
        let confirmed = rule("confirmed")
        service.loadHandler = { _, _, _, _ in throw CancellationError() }
        detail.openEditor()
        detail.inputChanged(confirmed.value)
        detail.submitEditor()
        await detail.waitForOperations()
        #expect(model.displayedCounts?.values[.keyword] == 1)

        detail.disappear()
        service.loadHandler = { _, page, _, _ in BlockingRulePage(entries: [confirmed], total: 1, page: page) }
        await detail.loadIfNeeded()
        await detail.loadIfNeeded()
        #expect(service.reads.filter { $0.category == .keyword }.map(\.page) == [1, 1, 1])
        #expect(service.writes.count == 1)
        #expect(detail.state.value?.entries == [confirmed])
    }

    @Test
    func unauthorizedReadRequiresNewSessionBeforeRetrying() async {
        let service = MockBlockingService()
        service.loadHandler = { _, _, _, _ in throw BlockingSettingsError.unauthorized }
        let session = MockBlockingSession()
        let model = SettingsBlockingViewModel(service: service, session: session)
        await model.load()
        let rejectedReads = service.reads.count
        await model.load()
        #expect(!model.isSignedIn)
        #expect(service.reads.count == rejectedReads)
        session.transition(to: BlockingTestSupport.credentials)
        service.loadHandler = { _, page, _, _ in BlockingRulePage(entries: [], total: 0, page: page) }
        await model.load()
        #expect(model.isSignedIn)
        #expect(service.reads.count == rejectedReads + 5)
    }

    @Test
    func detailAuthorizationFailureClearsEverySharedPage() async {
        let service = MockBlockingService()
        let session = MockBlockingSession()
        let model = SettingsBlockingViewModel(service: service, session: session)
        await model.loadIfNeeded()
        let detail = model.rulesModel(for: .keyword)
        service.loadHandler = { _, _, _, _ in throw BlockingSettingsError.unauthorized }
        await detail.load()
        #expect(!model.isSignedIn)
        #expect(model.displayedCounts == nil)
        for category in BlockingRuleCategory.allCases {
            let rules = model.rulesModel(for: category)
            #expect(!rules.isSignedIn)
            #expect(rules.state.value == nil)
            await rules.loadIfNeeded()
        }
        await model.loadIfNeeded()
        #expect(service.reads.count == 6)

        session.transition(to: BlockingTestSupport.credentials)
        model.synchronizeSession()
        #expect(model.isSignedIn)
        #expect(detail.isSignedIn)
        service.loadHandler = { _, page, _, _ in BlockingRulePage(entries: [], total: 0, page: page) }
        await model.loadIfNeeded()
        #expect(detail.canAdd)
        #expect(service.reads.count == 11)
    }
}
