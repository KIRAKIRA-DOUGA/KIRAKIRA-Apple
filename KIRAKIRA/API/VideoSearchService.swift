import Foundation

nonisolated enum VideoSearchError: LocalizedError, Equatable {
    case rejected

    var errorDescription: String? { String(localized: .searchErrorRejected) }
}

@MainActor
protocol VideoSearchServiceProtocol {
    func searchVideos(keyword: String) async throws -> [ThumbVideoItem]
    func searchVideos(tagIDs: [Int]) async throws -> [ThumbVideoItem]
    func searchTags(query: String) async throws -> [VideoTag]
}

@MainActor
protocol TagDetailServiceProtocol {
    func tag(id: Int) async throws -> VideoTag?
    func searchVideos(tagIDs: [Int]) async throws -> [ThumbVideoItem]
}

struct VideoSearchService: VideoSearchServiceProtocol, TagDetailServiceProtocol {
    private let transport: any VideoSearchTransport

    init(transport: any VideoSearchTransport) {
        self.transport = transport
    }

    init(apiService: any APIServiceProtocol, session: AuthSession) {
        self.transport = APIVideoSearchTransport(apiService: apiService, session: session)
    }

    func searchVideos(keyword: String) async throws -> [ThumbVideoItem] {
        try Task.checkCancellation()
        let response = try await request { try await transport.searchVideos(keyword: keyword) }
        guard response.success != false else { throw VideoSearchError.rejected }
        var seen = Set<Int>()
        return (response.videos ?? []).compactMap { item in
            guard seen.insert(item.videoId).inserted else { return nil }
            // Keyword results carry the uploader's username only; keep cards from showing "Anonymous User".
            guard item.uploaderNickname?.isEmpty != false,
                let uploader = item.uploader, !uploader.isEmpty
            else { return item }
            return item.withUploaderNickname(uploader)
        }
    }

    func searchVideos(tagIDs: [Int]) async throws -> [ThumbVideoItem] {
        try Task.checkCancellation()
        let response = try await request { try await transport.searchVideos(tagIDs: tagIDs) }
        guard response.success != false else { throw VideoSearchError.rejected }
        // Uploader names come only from the joined `uploaderInfo`; Rosales does not always include it yet.
        var seen = Set<Int>()
        return (response.videos ?? []).compactMap { item in
            seen.insert(item.videoId).inserted ? item.thumbVideoItem : nil
        }
    }

    func searchTags(query: String) async throws -> [VideoTag] {
        try Task.checkCancellation()
        let response = try await request { try await transport.searchTags(query: query) }
        guard response.success else { throw VideoSearchError.rejected }
        var seen = Set<Int>()
        return (response.result ?? []).filter { $0.tagId > 0 && seen.insert($0.tagId).inserted }
    }

    func tag(id: Int) async throws -> VideoTag? {
        try Task.checkCancellation()
        guard id > 0 else { return nil }
        let response = try await request { try await transport.tag(id: id) }
        guard response.success, let tags = response.result, tags.allSatisfy({ $0.tagId == id }) else {
            throw VideoSearchError.rejected
        }
        return tags.first
    }

    private func request<T>(_ operation: () async throws -> T) async throws -> T {
        do {
            let result = try await operation()
            try Task.checkCancellation()
            return result
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        }
    }
}

@MainActor
protocol VideoSearchTransport {
    func tag(id: Int) async throws -> VideoTagSearchResponseDTO
    func searchVideos(keyword: String) async throws -> KeywordVideoSearchResponseDTO
    func searchVideos(tagIDs: [Int]) async throws -> TagVideoSearchResponseDTO
    func searchTags(query: String) async throws -> VideoTagSearchResponseDTO
}

struct APIVideoSearchTransport: VideoSearchTransport {
    private let apiService: any APIServiceProtocol
    private let session: AuthSession

    init(apiService: any APIServiceProtocol, session: AuthSession) {
        self.apiService = apiService
        self.session = session
    }

    func tag(id: Int) async throws -> VideoTagSearchResponseDTO {
        try Task.checkCancellation()
        return try await apiService.request(.getVideoTag(id: id), credentials: nil)
    }

    func searchVideos(keyword: String) async throws -> KeywordVideoSearchResponseDTO {
        try Task.checkCancellation()
        let snapshot = session.snapshot
        return try await apiService.request(
            .searchVideos(keyword: keyword),
            credentials: snapshot.credentials,
            bootstrapHint: snapshot.bootstrapHint
        )
    }

    func searchVideos(tagIDs: [Int]) async throws -> TagVideoSearchResponseDTO {
        try Task.checkCancellation()
        let snapshot = session.snapshot
        return try await apiService.request(
            .searchVideosByTags(SearchVideosByTagsRequestDTO(tagId: tagIDs)),
            credentials: snapshot.credentials,
            bootstrapHint: snapshot.bootstrapHint
        )
    }

    func searchTags(query: String) async throws -> VideoTagSearchResponseDTO {
        try Task.checkCancellation()
        let snapshot = session.snapshot
        return try await apiService.request(
            .searchVideoTags(query: query),
            credentials: snapshot.credentials,
            bootstrapHint: snapshot.bootstrapHint
        )
    }
}

private extension ThumbVideoItem {
    func withUploaderNickname(_ nickname: String) -> ThumbVideoItem {
        ThumbVideoItem(
            videoId: videoId,
            title: title,
            image: image,
            uploadDate: uploadDate,
            watchedCount: watchedCount,
            uploader: uploader,
            uploaderNickname: nickname,
            uploaderId: uploaderId,
            duration: duration,
            description: description,
        )
    }
}
