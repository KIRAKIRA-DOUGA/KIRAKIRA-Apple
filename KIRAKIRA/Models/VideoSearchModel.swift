import Foundation

nonisolated struct SearchVideosByTagsRequestDTO: Encodable, Sendable {
    let tagId: [Int]
}

nonisolated struct KeywordVideoSearchResponseDTO: Decodable, Sendable {
    let success: Bool?
    let message: String?
    let videos: [ThumbVideoItem]?
}

nonisolated struct TagVideoItemDTO: Decodable, Sendable {
    let videoId: Int
    let title: String
    let image: String?
    let uploadDate: Date?
    let watchedCount: Int?
    let uploaderId: Int?
    let duration: TimeInterval?
    let description: String?
    let videoCategory: String?
    let uploaderInfo: UploaderInfo?

    struct UploaderInfo: Decodable, Sendable {
        let username: String?
        let userNickname: String?
    }

    private enum CodingKeys: String, CodingKey {
        case videoId, title, image, uploadDate, watchedCount, uploaderId, duration, description, videoCategory
        case uploaderInfo
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        videoId = try container.decode(Int.self, forKey: .videoId)
        title = try container.decode(String.self, forKey: .title)
        image = try container.decodeIfPresent(String.self, forKey: .image)
        uploadDate = try container.decodeIfPresent(Date.self, forKey: .uploadDate)
        watchedCount = try container.decodeIfPresent(Int.self, forKey: .watchedCount)
        uploaderId = try container.decodeIfPresent(Int.self, forKey: .uploaderId)
        duration = try container.decodeIfPresent(TimeInterval.self, forKey: .duration)
        description = try container.decodeIfPresent(String.self, forKey: .description)
        videoCategory = try container.decodeIfPresent(String.self, forKey: .videoCategory)
        // Rosales sends `false` (or null) when it could not join the uploader.
        uploaderInfo = try? container.decodeIfPresent(UploaderInfo.self, forKey: .uploaderInfo)
    }

    var thumbVideoItem: ThumbVideoItem {
        let nickname = uploaderInfo?.userNickname
        return ThumbVideoItem(
            videoId: videoId,
            title: title,
            image: image,
            uploadDate: uploadDate,
            watchedCount: watchedCount,
            uploader: uploaderInfo?.username,
            uploaderNickname: nickname?.isEmpty == false ? nickname : uploaderInfo?.username,
            uploaderId: uploaderId,
            duration: duration,
            description: description,
        )
    }
}

nonisolated struct TagVideoSearchResponseDTO: Decodable, Sendable {
    let success: Bool?
    let message: String?
    let videos: [TagVideoItemDTO]?
}

nonisolated struct VideoTagSearchResponseDTO: Decodable, Sendable {
    let success: Bool
    let message: String?
    let result: [VideoTag]?
}

enum SearchMode: String, CaseIterable, Identifiable, Hashable {
    case keyword
    case tag

    var id: String { rawValue }
}

enum SearchCriteria: Hashable, Sendable {
    case keyword(String)
    case tags([Int])
}

enum SearchSort: String, CaseIterable, Identifiable {
    case relevance
    case uploadDate
    case views
    case duration

    var id: String { rawValue }
}

enum SearchOrder: String, CaseIterable, Identifiable {
    case descending
    case ascending

    var id: String { rawValue }
}

nonisolated struct SearchHistoryEntry: Codable, Equatable, Identifiable, Sendable {
    let keyword: String?
    let tags: [VideoTag]

    var id: String {
        if let keyword {
            return "keyword:\(keyword)"
        }
        return "tags:\(tags.map(\.tagId).sorted().map(String.init).joined(separator: ","))"
    }
}

/// Sorts search results stably; missing values always rank last in both directions.
nonisolated func sortedSearchVideos(_ videos: [ThumbVideoItem], sort: SearchSort, order: SearchOrder) -> [ThumbVideoItem] {
    guard sort != .relevance else { return videos }
    let ascending = order == .ascending

    func key(_ video: ThumbVideoItem) -> TimeInterval? {
        switch sort {
        case .relevance: nil
        case .uploadDate: video.uploadDate?.timeIntervalSince1970
        case .views: video.watchedCount.map { TimeInterval($0) }
        case .duration: video.duration
        }
    }

    return videos
        .enumerated()
        .sorted { lhs, rhs in
            switch (key(lhs.element), key(rhs.element)) {
            case let (left?, right?):
                if left == right { return lhs.offset < rhs.offset }
                return ascending ? left < right : left > right
            case (nil, .some):
                return false
            case (.some, nil):
                return true
            case (nil, nil):
                return lhs.offset < rhs.offset
            }
        }
        .map(\.element)
}
