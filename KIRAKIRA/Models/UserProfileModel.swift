import Foundation

nonisolated struct PublicUserProfile: Codable, Equatable, Sendable {
    let username: String?
    let userNickname: String?
    let avatar: String?
    let userBannerImage: String?
    let signature: String?
    let gender: String?
    let userCreateDateTime: Date?
    let roles: [String]?
    let isFollowing: Bool
    let isSelf: Bool

    var displayName: String {
        if let userNickname, !userNickname.isEmpty { return userNickname }
        if let username, !username.isEmpty { return username }
        return "—"
    }
}

nonisolated struct GetPublicUserResponseDTO: Codable, Sendable {
    let success: Bool
    let message: String?
    let result: PublicUserProfile?
    let isBlockedByOther: Bool
    let isBlocked: Bool
    let isHidden: Bool
}

nonisolated struct GetUserVideosResponseDTO: Codable {
    let success: Bool
    let message: String?
    let videosCount: Int
    let videos: [ThumbVideoItem]
    let isBlockedByOther: Bool
    let isBlocked: Bool
    let isHidden: Bool
}

nonisolated struct FollowUserRequestDTO: Codable {
    let followingUid: Int
}

nonisolated struct UnfollowUserRequestDTO: Codable {
    let unfollowingUid: Int
}

nonisolated struct BlockUserRequestDTO: Codable {
    let blockUid: Int
}

nonisolated struct HideUserRequestDTO: Codable {
    let hideUid: Int
}

nonisolated struct UserActionResponseDTO: Codable {
    let success: Bool
    let message: String?
}

struct FollowListUser: Codable, Identifiable, Equatable {
    let uid: Int
    let username: String?
    let userNickname: String?
    let avatar: String?
    let followingCreateTime: Date?
    let isFollowing: Bool?

    var id: Int { uid }

    var displayName: String {
        if let userNickname, !userNickname.isEmpty { return userNickname }
        if let username, !username.isEmpty { return username }
        return "UID \(uid)"
    }
}

nonisolated struct GetFollowListResponseDTO: Codable {
    let success: Bool
    let message: String?
    let totalCount: Int?
    let result: [FollowListUser]?
}
