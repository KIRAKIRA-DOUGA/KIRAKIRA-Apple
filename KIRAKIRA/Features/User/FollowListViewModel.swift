import Foundation

@MainActor
@Observable
final class FollowListViewModel {
    private var storedState: LoadingState<[FollowListUser]> = .idle
    private var storedTotalCount = 0
    private var storedIsLoadingMore = false

    private let pageSize = 50
    private var page = 0
    private var uid: Int?
    private var kind: FollowListKind?
    private var loadedSessionID: UUID?
    private var session: AuthSession?

    var state: LoadingState<[FollowListUser]> {
        loadedSessionID == session?.snapshot.id ? storedState : .idle
    }

    var totalCount: Int { loadedSessionID == session?.snapshot.id ? storedTotalCount : 0 }
    var isLoadingMore: Bool { loadedSessionID == session?.snapshot.id && storedIsLoadingMore }

    var items: [FollowListUser] { state.value ?? [] }
    var canLoadMore: Bool { items.count < totalCount }

    func load(
        uid: Int, kind: FollowListKind, apiService: any APIServiceProtocol, session: AuthSession
    ) async {
        if self.uid != uid || self.kind != kind || loadedSessionID != session.snapshot.id {
            storedState = .idle
        }
        self.session = session
        loadedSessionID = session.snapshot.id
        self.uid = uid
        self.kind = kind
        page = 0
        storedTotalCount = 0
        storedState.beginLoading()
        await requestPage(1, replacing: true, apiService: apiService, session: session)
    }

    func loadMoreIfNeeded(
        currentItem: FollowListUser, apiService: any APIServiceProtocol, session: AuthSession
    ) async {
        guard loadedSessionID == session.snapshot.id else { return }
        guard currentItem.id == items.last?.id, canLoadMore, !isLoadingMore else { return }
        await requestPage(page + 1, replacing: false, apiService: apiService, session: session)
    }

    private func requestPage(
        _ requestedPage: Int, replacing: Bool, apiService: any APIServiceProtocol, session: AuthSession
    ) async {
        let snapshot = session.snapshot
        guard let uid, let kind else { return }
        if !replacing { storedIsLoadingMore = true }
        defer {
            if session.snapshot.id == snapshot.id, loadedSessionID == snapshot.id {
                storedIsLoadingMore = false
            }
        }

        do {
            let endpoint: Endpoint<GetFollowListResponseDTO> =
                switch kind {
                case .following:
                    .getFollowingList(uid: uid, page: requestedPage, pageSize: pageSize)
                case .followers:
                    .getFollowerList(uid: uid, page: requestedPage, pageSize: pageSize)
                }
            let response = try await apiService.request(
                endpoint, credentials: snapshot.credentials, bootstrapHint: snapshot.bootstrapHint
            )
            try Task.checkCancellation()
            guard session.snapshot.id == snapshot.id, loadedSessionID == snapshot.id,
                self.uid == uid, self.kind == kind
            else { return }
            guard response.success else { throw UserFeatureError.server(response.message) }

            storedTotalCount = response.totalCount ?? 0
            page = requestedPage
            let newItems = response.result ?? []
            let allItems = replacing ? newItems : items + newItems
            storedState = allItems.isEmpty ? .empty : .success(allItems)
        } catch is CancellationError {
            guard session.snapshot.id == snapshot.id, loadedSessionID == snapshot.id else { return }
            storedState.cancelLoading()
        } catch {
            guard session.snapshot.id == snapshot.id, loadedSessionID == snapshot.id else { return }
            if replacing {
                storedState = .error(error.localizedDescription)
            }
        }
    }
}
