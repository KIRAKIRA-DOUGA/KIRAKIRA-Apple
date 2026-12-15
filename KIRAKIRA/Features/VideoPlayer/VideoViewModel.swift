import Foundation

@MainActor
@Observable
final class VideoViewModel {
    private var storedState: LoadingState<VideoItem> = .idle
    private var session: AuthSession?
    private var loadedSessionID: UUID?

    var state: LoadingState<VideoItem> {
        guard session?.snapshot.id == loadedSessionID else { return .idle }
        return storedState
    }

    func fetchVideo(of id: Int, apiService: any APIServiceProtocol, session: AuthSession) async {
        guard !Task.isCancelled else { return }
        let snapshot = session.snapshot
        if loadedSessionID != snapshot.id { storedState = .idle }
        self.session = session
        loadedSessionID = snapshot.id
        storedState.beginLoading()

        do {
            let response: GetVideoByKvidResponseDTO = try await apiService.request(
                .getVideo(id: id), credentials: snapshot.credentials, bootstrapHint: snapshot.bootstrapHint
            )
            try Task.checkCancellation()
            guard session.snapshot.id == snapshot.id else { return }
            if response.success, response.isBlocked {
                // The server deliberately omits the video when we blocked its uploader.
                storedState = .empty
            } else if response.success, let video = response.video {
                if let part = video.videoPart.first, part.m3u8URL == nil {
                    storedState = .error(APIError.invalidURL.localizedDescription)
                    return
                }
                storedState = .success(video)
            } else {
                storedState = .error(String(localized: .errorRequestFailed))
            }
        } catch is CancellationError {
            guard session.snapshot.id == snapshot.id else { return }
            storedState.cancelLoading()
        } catch {
            guard session.snapshot.id == snapshot.id else { return }
            storedState = .error(error.localizedDescription)
        }
    }
}
