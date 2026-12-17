import Foundation

@MainActor
@Observable
final class DanmakuViewModel {
    private var storedState: LoadingState<[DanmakuDTO]> = .idle
    private(set) var contentRevision = 0
    private var session: AuthSession?
    private var loadedSessionID: UUID?

    var state: LoadingState<[DanmakuDTO]> {
        guard session?.snapshot.id == loadedSessionID else { return .idle }
        return storedState
    }

    func fetch(of id: Int, apiService: any APIServiceProtocol, session: AuthSession) async {
        guard !Task.isCancelled else { return }
        let snapshot = session.snapshot
        if loadedSessionID != snapshot.id { storedState = .idle }
        self.session = session
        loadedSessionID = snapshot.id
        storedState.beginLoading()

        do {
            let response: DanmakuResponseDTO = try await apiService.request(
                .getVideoDanmaku(id: id), credentials: snapshot.credentials, bootstrapHint: snapshot.bootstrapHint
            )
            try Task.checkCancellation()
            guard session.snapshot.id == snapshot.id else { return }
            contentRevision += 1
            storedState = response.danmaku.isEmpty ? .empty : .success(response.danmaku)
        } catch is CancellationError {
            guard session.snapshot.id == snapshot.id else { return }
            storedState.cancelLoading()
        } catch {
            guard session.snapshot.id == snapshot.id else { return }
            storedState = .error(error.localizedDescription)
        }
    }
}
