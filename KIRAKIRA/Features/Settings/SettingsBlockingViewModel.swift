import Foundation

@MainActor
protocol BlockingSessionProviding: AnyObject {
    var sessionID: UUID { get }
    var credentials: Credentials? { get }
}

extension AuthSession: BlockingSessionProviding {}

struct BlockingCounts: Equatable {
    let values: [BlockingRuleCategory: Int]
}

@MainActor
@Observable
final class SettingsBlockingViewModel {
    private(set) var state: LoadingState<BlockingCounts> = .idle
    private(set) var revision: UUID?
    private(set) var message: String?
    private var requiresSignIn = false
    private let service: any BlockingSettingsServiceProtocol
    private let session: any BlockingSessionProviding
    @ObservationIgnored private var rules: [BlockingRuleCategory: SettingsBlockingRulesViewModel] = [:]
    private var lease: UUID?

    init(service: any BlockingSettingsServiceProtocol, session: any BlockingSessionProviding,
         relationships: RelationshipStore? = nil) {
        self.service = service
        self.session = session
        rules = Dictionary(uniqueKeysWithValues: BlockingRuleCategory.allCases.map { category in
            let model = SettingsBlockingRulesViewModel(
                category: category, service: service, session: session, relationships: relationships
            ) { [weak self] in
                self?.invalidateAuthorization()
            }
            return (category, model)
        })
    }

    convenience init(apiService: any APIServiceProtocol, session: AuthSession, relationships: RelationshipStore) {
        self.init(service: BlockingSettingsService(apiService: apiService), session: session, relationships: relationships)
    }

    var sessionID: UUID { session.sessionID }
    var isCurrentSession: Bool { revision == sessionID }
    var isSignedIn: Bool { session.credentials != nil && !requiresSignIn }

    var displayedCounts: BlockingCounts? {
        guard isCurrentSession, isSignedIn, var counts = state.value?.values else { return nil }
        for (category, model) in rules {
            if let page = model.state.value { counts[category] = page.total }
        }
        return BlockingCounts(values: counts)
    }

    func rulesModel(for category: BlockingRuleCategory) -> SettingsBlockingRulesViewModel {
        rules[category]!
    }

    func synchronizeSession() {
        guard !isCurrentSession else { return }
        disappear()
        revision = session.sessionID
        state = .idle
        requiresSignIn = false
        for model in rules.values { model.synchronizeSession() }
    }

    func loadIfNeeded() async {
        synchronizeSession()
        guard state.value == nil else { return }
        await load()
    }

    func load() async {
        synchronizeSession()
        guard let credentials = session.credentials, isSignedIn, !state.isLoading, !Task.isCancelled else { return }
        let expected = session.sessionID
        let operation = UUID()
        lease = operation
        state.beginLoading()
        clearMessage()
        for model in rules.values { model.beginOverviewRead(operation) }
        defer { finishOverviewRead(operation) }
        do {
            let pages = try await withThrowingTaskGroup(of: (BlockingRuleCategory, BlockingRulePage).self) { group in
                for category in BlockingRuleCategory.allCases {
                    group.addTask { @MainActor in
                        try Task.checkCancellation()
                        guard self.isCurrent(operation, revision: expected) else { throw CancellationError() }
                        do {
                            let page = try await self.service.load(
                                category: category, page: 1, pageSize: SettingsBlockingRulesViewModel.pageSize,
                                credentials: credentials
                            )
                            return (category, page)
                        } catch {
                            if !Task.isCancelled, self.isCurrent(operation, revision: expected),
                               BlockingSettingsError.isUnauthorized(error) {
                                self.invalidateAuthorization()
                            }
                            throw error
                        }
                    }
                }
                var pages: [BlockingRuleCategory: BlockingRulePage] = [:]
                for try await (category, page) in group { pages[category] = page }
                return pages
            }
            try Task.checkCancellation()
            guard isCurrent(operation, revision: expected) else { return }
            for (category, page) in pages {
                rulesModel(for: category).acceptOverviewPage(page, operation: operation)
            }
            state = .success(BlockingCounts(values: pages.mapValues(\.total)))
        } catch {
            guard isCurrent(operation, revision: expected) else { return }
            if error is CancellationError || Task.isCancelled {
                state.cancelLoading()
            } else if state.value != nil {
                state.cancelLoading()
                message = error.localizedDescription
            } else {
                state = .error(error.localizedDescription)
            }
        }
    }

    func disappear() {
        if let lease { finishOverviewRead(lease) }
        state.cancelLoading()
        clearMessage()
    }

    func clearMessage() { message = nil }

    private func isCurrent(_ operation: UUID, revision expected: UUID) -> Bool {
        lease == operation && revision == expected && isCurrentSession
    }

    private func finishOverviewRead(_ operation: UUID) {
        guard lease == operation else { return }
        lease = nil
        for model in rules.values { model.endOverviewRead(operation) }
    }

    private func invalidateAuthorization() {
        synchronizeSession()
        disappear()
        requiresSignIn = true
        state = .idle
        for model in rules.values { model.rejectAuthorization() }
    }
}
