import Foundation

@MainActor
@Observable
final class HomeVideoViewModel {
    private var storedState: LoadingState<[ThumbVideoItem]> = .idle
    private var session: AuthSession?
    private var loadedSessionID: UUID?

    var state: LoadingState<[ThumbVideoItem]> {
        guard session?.snapshot.id == loadedSessionID else { return .idle }
        return storedState
    }

    func fetch(apiService: any APIServiceProtocol, session: AuthSession) async {
        guard !Task.isCancelled else { return }
        let snapshot = session.snapshot
        if loadedSessionID != snapshot.id { storedState = .idle }
        self.session = session
        loadedSessionID = snapshot.id
        storedState.beginLoading()

        do {
            let response: ThumbVideoResponseDTO = try await apiService.request(
                .getHomeVideos, credentials: snapshot.credentials, bootstrapHint: snapshot.bootstrapHint
            )
            try Task.checkCancellation()
            guard session.snapshot.id == snapshot.id else { return }
            storedState = response.videos.isEmpty ? .empty : .success(response.videos)
        } catch is CancellationError {
            guard session.snapshot.id == snapshot.id else { return }
            storedState.cancelLoading()
        } catch {
            guard session.snapshot.id == snapshot.id else { return }
            storedState = .error(error.localizedDescription)
        }
    }
}
