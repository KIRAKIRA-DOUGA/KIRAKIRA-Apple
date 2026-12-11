import Foundation

@MainActor
@Observable
final class TagViewModel {
    let tag: VideoTag
    private(set) var videos: LoadingState<[ThumbVideoItem]> = .idle

    private let service: any VideoSearchServiceProtocol

    init(tag: VideoTag, service: any VideoSearchServiceProtocol) {
        self.tag = tag
        self.service = service
    }

    convenience init(tag: VideoTag, apiService: any APIServiceProtocol, session: AuthSession) {
        self.init(tag: tag, service: VideoSearchService(apiService: apiService, session: session))
    }

    func load() async {
        guard tag.tagId > 0 else {
            videos = .empty
            return
        }
        videos.beginLoading()

        do {
            let result = try await service.searchVideos(tagIDs: [tag.tagId])
            try Task.checkCancellation()
            videos = result.isEmpty ? .empty : .success(result)
        } catch is CancellationError {
            videos.cancelLoading()
        } catch {
            videos = .error(error.localizedDescription)
        }
    }
}
