import Foundation

@MainActor
@Observable
final class TagViewModel {
    let tagID: Int
    private(set) var tag: LoadingState<VideoTag> = .idle
    private(set) var videos: LoadingState<[ThumbVideoItem]> = .idle
    private(set) var tagRefreshError: String?
    private(set) var videoRefreshError: String?

    private let service: any TagDetailServiceProtocol
    private let session: AuthSession?
    private let sessionID: UUID?

    init(tag: VideoTag, service: any TagDetailServiceProtocol, session: AuthSession? = nil) {
        tagID = tag.tagId
        self.service = service
        self.session = session
        sessionID = session?.sessionID
    }

    convenience init(tag: VideoTag, apiService: any APIServiceProtocol, session: AuthSession) {
        self.init(tag: tag, service: VideoSearchService(apiService: apiService, session: session), session: session)
    }

    private var current: Bool { session?.sessionID == sessionID }

    func load() async {
        async let names: Void = loadTag()
        async let related: Void = loadVideos()
        _ = await (names, related)
    }

    func loadTag() async {
        guard current, !Task.isCancelled, !tag.isLoading else { return }
        guard tagID > 0 else { tag = .empty; return }
        tagRefreshError = nil
        tag.beginLoading()
        do {
            let result = try await service.tag(id: tagID)
            try Task.checkCancellation()
            guard current else { return }
            tag = result.map(LoadingState.success) ?? .empty
        } catch is CancellationError {
            tag.cancelLoading()
        } catch {
            guard current else { return }
            if let previous = tag.value {
                tag = .success(previous)
                tagRefreshError = error.localizedDescription
            } else {
                tag = .error(error.localizedDescription)
            }
        }
    }

    func loadVideos() async {
        guard current, !Task.isCancelled, !videos.isLoading else { return }
        guard tagID > 0 else { videos = .empty; return }
        videoRefreshError = nil
        videos.beginLoading()
        do {
            let result = try await service.searchVideos(tagIDs: [tagID])
            try Task.checkCancellation()
            guard current else { return }
            videos = result.isEmpty ? .empty : .success(result)
        } catch is CancellationError {
            videos.cancelLoading()
        } catch {
            guard current else { return }
            if let previous = videos.value {
                videos = .success(previous)
                videoRefreshError = error.localizedDescription
            } else {
                videos = .error(error.localizedDescription)
            }
        }
    }
}
