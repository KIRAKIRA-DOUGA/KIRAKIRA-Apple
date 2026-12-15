import Foundation
import os

nonisolated struct GetVideoByKvidResponseDTO: Codable, Equatable {
    let success: Bool
    let video: VideoItem?
    let isBlocked: Bool
    let isBlockedByOther: Bool
    let isHidden: Bool
}

nonisolated struct VideoItem: Codable, Identifiable, Equatable {
    let videoId: Int
    let videoPart: [VideoPartDTO]
    let title: String
    let image: String?  // path of the thumbnail image
    let uploadDate: Date?
    let watchedCount: Int?
    let uploader: String?
    let uploaderInfo: UploaderInfoDTO?
    let duration: TimeInterval?
    let `description`: String
    let videoCategory: String
    let copyright: String
    let videoTagList: [VideoTag]?

    var id: Int { videoId }

    var tags: [VideoTag] {
        var seen = Set<Int>()
        return (videoTagList ?? []).filter { $0.tagId > 0 && seen.insert($0.tagId).inserted }
    }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        return lhs.videoId == rhs.videoId
    }

    struct UploaderInfoDTO: Codable {
        let uid: Int
        let username: String
        let userNickname: String?
        let avatar: String?
        let userBannerImage: String?
        let signature: String?
        let isFollowing: Bool
        let isSelf: Bool
    }

}

nonisolated struct VideoPartDTO: Codable, Identifiable {
    let id: Int
    let videoPartTitle: String
    let link: String

    var mpdURL: URL? { URL(string: link) }

    var m3u8URL: URL? {
        guard let url = URL(string: link.replacingOccurrences(of: ".mpd", with: ".m3u8")),
            url.scheme != nil, url.isFileURL || url.host()?.isEmpty == false
        else { return nil }
        return url
    }
}

nonisolated struct ThumbVideoResponseDTO: Codable {
    let success: Bool?
    let message: String?
    let videosCount: Int
    let videos: [ThumbVideoItem]
}

nonisolated struct ThumbVideoItem: Codable, Identifiable, Equatable, Sendable {
    let videoId: Int
    let title: String
    let image: String?  // path of the thumbnail image
    let uploadDate: Date?
    let watchedCount: Int?
    let uploader: String?
    let uploaderNickname: String?
    let uploaderId: Int?
    let duration: TimeInterval?
    let `description`: String?

    static func == (lhs: Self, rhs: Self) -> Bool {
        return lhs.videoId == rhs.videoId
    }

    var id: Int { videoId }
}
