import Foundation

nonisolated struct UserInfoDTO: Codable, Equatable {
    let username: String
    let userNickname: String
    let avatar: String?  // path of the avatar image
}

nonisolated struct AccountProfileDTO: Codable {
    let username: String?
    let userNickname: String?
    let avatar: String?
    let userBannerImage: String?
    let signature: String?
    let userBirthday: String?
    var uid: Int?
    var uuid: String?
    var email: String?
    var gender: String?
    var label: [ProfileLabel]?
}

nonisolated struct SelfUserInfoRequestDTO: Codable {
    let uuid: String
    let token: String
}

nonisolated struct SelfUserInfoResponseDTO: Codable {
    let success: Bool
    let message: String?
    let result: AccountProfileDTO?
}

nonisolated struct FollowStatsResponseDTO: Codable {
    let success: Bool
    let message: String?
    let followingCount: Int?
    let followerCount: Int?
}
