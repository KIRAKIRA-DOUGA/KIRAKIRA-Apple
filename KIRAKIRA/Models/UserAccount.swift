import Foundation

nonisolated struct UserAccount: Identifiable, Hashable, Sendable {
    let credentials: Credentials
    var userDataBootstrapHint: String?
    var username: String?
    var userNickname: String?
    var avatar: String?
    var userBannerImage: String?
    var signature: String?
    var userBirthday: String?
    var followingCount: Int?
    var followerCount: Int?

    var id: String { credentials.uuid }

    func updatingProfile(_ profile: AccountProfileDTO) -> UserAccount {
        var account = self
        account.username = profile.username ?? username
        account.userNickname = profile.userNickname ?? userNickname
        account.avatar = profile.avatar ?? avatar
        account.userBannerImage = profile.userBannerImage ?? userBannerImage
        account.signature = profile.signature ?? signature
        account.userBirthday = profile.userBirthday ?? userBirthday
        return account
    }

    func updatingFollowStats(_ stats: FollowStatsResponseDTO) -> UserAccount {
        var account = self
        account.followingCount = stats.followingCount ?? followingCount
        account.followerCount = stats.followerCount ?? followerCount
        return account
    }

    func replacingCredentials(email: String, token: String) -> UserAccount {
        UserAccount(
            credentials: Credentials(email: email, token: token, uid: credentials.uid, uuid: id),
            userDataBootstrapHint: userDataBootstrapHint, username: username, userNickname: userNickname,
            avatar: avatar, userBannerImage: userBannerImage, signature: signature, userBirthday: userBirthday,
            followingCount: followingCount, followerCount: followerCount
        )
    }

    var displayName: String {
        if let userNickname, !userNickname.isEmpty { return userNickname }
        if let username, !username.isEmpty { return username }
        return credentials.email
    }
}

extension UserAccount: Codable {
    private enum CodingKeys: String, CodingKey {
        case userDataBootstrapHint, username, userNickname, avatar
        case userBannerImage, signature, userBirthday, followingCount, followerCount
    }

    // Preserve the existing flat Keychain format, including legacy accounts.
    init(from decoder: Decoder) throws {
        credentials = try Credentials(from: decoder)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        userDataBootstrapHint = try container.decodeIfPresent(String.self, forKey: .userDataBootstrapHint)
        username = try container.decodeIfPresent(String.self, forKey: .username)
        userNickname = try container.decodeIfPresent(String.self, forKey: .userNickname)
        avatar = try container.decodeIfPresent(String.self, forKey: .avatar)
        userBannerImage = try container.decodeIfPresent(String.self, forKey: .userBannerImage)
        signature = try container.decodeIfPresent(String.self, forKey: .signature)
        userBirthday = try container.decodeIfPresent(String.self, forKey: .userBirthday)
        followingCount = try container.decodeIfPresent(Int.self, forKey: .followingCount)
        followerCount = try container.decodeIfPresent(Int.self, forKey: .followerCount)
    }

    func encode(to encoder: Encoder) throws {
        try credentials.encode(to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(userDataBootstrapHint, forKey: .userDataBootstrapHint)
        try container.encodeIfPresent(username, forKey: .username)
        try container.encodeIfPresent(userNickname, forKey: .userNickname)
        try container.encodeIfPresent(avatar, forKey: .avatar)
        try container.encodeIfPresent(userBannerImage, forKey: .userBannerImage)
        try container.encodeIfPresent(signature, forKey: .signature)
        try container.encodeIfPresent(userBirthday, forKey: .userBirthday)
        try container.encodeIfPresent(followingCount, forKey: .followingCount)
        try container.encodeIfPresent(followerCount, forKey: .followerCount)
    }

}
