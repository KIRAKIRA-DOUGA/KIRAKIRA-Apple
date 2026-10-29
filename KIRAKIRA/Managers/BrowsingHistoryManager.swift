import Foundation
import OSLog

@MainActor
@Observable
final class BrowsingHistoryManager {
    private var storedState: LoadingState<[BrowsingHistoryItem]> = .idle
    private var storedSessionID: UUID?
    private var loadedSessionID: UUID?
    private var fetchTask: Task<Void, Never>?
    private var activeRequestID: UUID?

    private let apiService: any APIServiceProtocol
    private let session: AuthSession
    private let logger = Logger(subsystem: "moe.kirakira", category: "BrowsingHistory")

    init(apiService: any APIServiceProtocol, session: AuthSession) {
        self.apiService = apiService
        self.session = session
    }

    var state: LoadingState<[BrowsingHistoryItem]> {
        // Reading a new session must never expose the previous account's cache,
        // even before the new scene's loading task gets a chance to run.
        guard storedSessionID == session.snapshot.id else {
            return session.credentials == nil ? .empty : .idle
        }
        return storedState
    }

    var items: [BrowsingHistoryItem] {
        state.value ?? []
    }

    func loadIfNeeded() async {
        synchronizeSession()
        guard session.credentials != nil, loadedSessionID != session.snapshot.id else { return }

        if let fetchTask {
            // The history screen and player can request the same cache concurrently.
            // A coalesced reader does not own or cancel the existing request.
            await fetchTask.value
            return
        }
        await fetch()
    }

    func fetch(videoTitle: String? = nil) async {
        synchronizeSession()
        let snapshot = session.snapshot
        guard snapshot.credentials != nil else { return }

        // This shared store can be refreshed by multiple scenes and the player.
        // A new explicit refresh owns the request and cancels the previous one.
        fetchTask?.cancel()
        let requestID = UUID()
        activeRequestID = requestID
        storedState.beginLoading()

        let task = Task {
            await performFetch(videoTitle: videoTitle, session: snapshot, requestID: requestID)
        }
        fetchTask = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    func resumePosition(for videoID: Int) -> TimeInterval? {
        guard let item = items.first(where: { $0.videoId == videoID }),
            let position = item.playbackPosition,
            position >= 3
        else { return nil }

        if let duration = item.duration, position >= duration - 10 { return nil }
        return position
    }

    func record(videoID: Int, position: TimeInterval, session snapshot: SessionSnapshot) async {
        guard session.snapshot.id == snapshot.id,
            let account = snapshot.credentials,
            !Task.isCancelled,
            position.isFinite,
            position >= 0,
            position < Double(Int.max)
        else { return }

        let wholeSeconds = Int(position.rounded(.down))
        let request = UpdateBrowsingHistoryRequestDTO(
            uuid: account.uuid,
            category: .video,
            id: String(videoID),
            anchor: String(wholeSeconds)
        )

        do {
            let response: UpdateBrowsingHistoryResponseDTO = try await apiService.request(
                .updateBrowsingHistory,
                body: request,
                credentials: account,
                bootstrapHint: snapshot.bootstrapHint
            )
            try Task.checkCancellation()
            guard session.snapshot.id == snapshot.id else { return }
            guard response.success else { throw BrowsingHistoryError.server(response.message) }
            updateCachedPosition(videoID: videoID, seconds: wholeSeconds)
        } catch is CancellationError {
            return
        } catch {
            guard session.snapshot.id == snapshot.id else { return }
            logger.warning("Failed to record playback position: \(error.localizedDescription)")
        }
    }

    private func synchronizeSession() {
        let snapshot = session.snapshot
        guard storedSessionID != snapshot.id else { return }
        fetchTask?.cancel()
        fetchTask = nil
        activeRequestID = nil
        loadedSessionID = nil
        storedSessionID = snapshot.id
        storedState = snapshot.credentials == nil ? .empty : .idle
    }

    private func performFetch(videoTitle: String?, session snapshot: SessionSnapshot, requestID: UUID) async {
        defer {
            if activeRequestID == requestID {
                activeRequestID = nil
                fetchTask = nil
            }
        }

        do {
            try Task.checkCancellation()
            let response: GetBrowsingHistoryResponseDTO = try await apiService.request(
                .getBrowsingHistory(videoTitle: videoTitle),
                credentials: snapshot.credentials, bootstrapHint: snapshot.bootstrapHint
            )
            try Task.checkCancellation()
            guard session.snapshot.id == snapshot.id, activeRequestID == requestID else { return }
            guard response.success else { throw BrowsingHistoryError.server(response.message) }
            let history = response.result ?? []
            loadedSessionID = snapshot.id
            storedState = history.isEmpty ? .empty : .success(history)
        } catch is CancellationError {
            guard session.snapshot.id == snapshot.id, activeRequestID == requestID else { return }
            storedState.cancelLoading()
        } catch {
            guard session.snapshot.id == snapshot.id, activeRequestID == requestID else { return }
            logger.error("Failed to load browsing history: \(error.localizedDescription)")
            storedState = .error(error.localizedDescription)
        }
    }

    private func updateCachedPosition(videoID: Int, seconds: Int) {
        guard storedSessionID == session.snapshot.id,
            var history = storedState.value,
            let index = history.firstIndex(where: { $0.videoId == videoID })
        else { return }

        history[index].anchor = String(seconds)
        history[index].lastUpdateDateTime = .now
        history.sort { $0.lastUpdateDateTime > $1.lastUpdateDateTime }
        storedState = storedState.isLoading ? .loading(previous: history) : .success(history)
    }
}

private enum BrowsingHistoryError: LocalizedError {
    case server(String?)

    var errorDescription: String? {
        switch self {
        case .server(let message): message ?? String(localized: .historyRequestFailed)
        }
    }
}
