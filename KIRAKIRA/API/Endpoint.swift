import Alamofire
import Foundation

nonisolated struct Endpoint<Response: Decodable & Sendable>: Sendable {
    let method: HTTPMethod
    let path: String
    private let encodeParameters: @Sendable (URLRequest, JSONParameterEncoder) throws -> URLRequest

    private static var queryEncoder: URLEncodedFormParameterEncoder {
        URLEncodedFormParameterEncoder(destination: .queryString)
    }

    private init(
        method: HTTPMethod,
        path: String,
        encodeParameters: @escaping @Sendable (URLRequest, JSONParameterEncoder) throws -> URLRequest = { request, _ in
            request
        }
    ) {
        self.method = method
        self.path = path
        self.encodeParameters = encodeParameters
    }

    static func get(_ path: String) -> Self {
        Self(method: .get, path: path)
    }

    static func get<Query: Encodable & Sendable>(_ path: String, query: Query) -> Self {
        Self(method: .get, path: path) { request, _ in
            try Self.queryEncoder.encode(query, into: request)
        }
    }

    static func post(_ path: String) -> Self {
        Self(method: .post, path: path)
    }

    static func post<Body: Encodable & Sendable>(_ path: String, body: Body) -> Self {
        Self(method: .post, path: path) { request, bodyEncoder in
            try bodyEncoder.encode(body, into: request)
        }
    }

    static func delete<Body: Encodable & Sendable>(_ path: String, body: Body) -> Self {
        Self(method: .delete, path: path) { request, bodyEncoder in
            try bodyEncoder.encode(body, into: request)
        }
    }

    func makeURLRequest(baseURL: String, bodyEncoder: JSONParameterEncoder = .default) throws -> URLRequest {
        guard let url = URL(string: baseURL),
            url.scheme == "https" || url.scheme == "http",
            url.host != nil
        else {
            throw APIError.invalidURL
        }
        var request = URLRequest(url: url.appending(path: path))
        request.method = method
        return try encodeParameters(request, bodyEncoder)
    }
}

// MARK: - Video

extension Endpoint where Response == GetVideoByKvidResponseDTO {
    static func getVideo(id: Int) -> Self {
        .get("/video", query: ["videoId": String(id)])
    }
}

extension Endpoint where Response == ThumbVideoResponseDTO {
    static var getHomeVideos: Self {
        .get("/video/home")
    }
}

extension Endpoint where Response == VideoRequestCommentDTO {
    static func getVideoComments(id: Int) -> Self {
        .get("/video/comment", query: ["videoId": String(id)])
    }
}

extension Endpoint where Response == DanmakuResponseDTO {
    static func getVideoDanmaku(id: Int) -> Self {
        .get("/video/danmaku", query: ["videoId": String(id)])
    }
}

extension Endpoint where Response == GetUserVideosResponseDTO {
    static func getUserVideos(uid: Int) -> Self {
        .get("/video/user", query: ["uid": String(uid)])
    }
}

// MARK: - Auth & Account

extension Endpoint where Response == UserLoginResponseDTO {
    static func login(_ body: UserLoginRequestDTO) -> Self {
        .post("/user/login", body: body)
    }
}

extension Endpoint where Response == UserRegistrationResponseDTO {
    static func register(_ body: UserRegistrationRequestDTO) -> Self {
        .post("/user/registering", body: body)
    }
}

extension Endpoint where Response == Empty {
    static var logout: Self {
        .get("/user/logout")
    }
}

extension Endpoint where Response == SelfUserInfoResponseDTO {
    static func getSelfInfo(_ body: SelfUserInfoRequestDTO) -> Self {
        .post("/user/self", body: body)
    }
}

extension Endpoint where Response == GetPublicUserResponseDTO {
    static func getUserInfo(uid: Int) -> Self {
        .get("/user/info", query: ["uid": String(uid)])
    }
}

extension Endpoint where Response == CheckTwoFactorResponseDTO {
    static func checkTwoFactor(email: String) -> Self {
        .get("/user/checkUserHave2FAByEmail", query: ["email": email])
    }
}

extension Endpoint where Response == EmailExistsResponseDTO {
    static func checkEmailExists(email: String) -> Self {
        .get("/user/existsCheck", query: ["email": email])
    }
}

extension Endpoint where Response == UsernameResponseDTO {
    static func checkUsername(username: String) -> Self {
        .get("/user/checkUsername", query: ["username": username])
    }
}

extension Endpoint where Response == InvitationCodeResponseDTO {
    static func checkInvitationCode(_ body: InvitationCodeRequestDTO) -> Self {
        .post("/user/checkInvitationCode", body: body)
    }
}

extension Endpoint where Response == SendEmailVerificationCodeResponseDTO {
    static func sendEmailVerificationCode(_ body: SendEmailVerificationCodeRequestDTO) -> Self {
        .post("/user/sendGeneralEmailVerificationCode", body: body)
    }
}

// MARK: - Feed & Follow

extension Endpoint where Response == FollowStatsResponseDTO {
    static func getFollowStats(uid: Int) -> Self {
        .get("/feed/stats", query: ["targetUid": String(uid)])
    }
}

extension Endpoint where Response == GetFollowListResponseDTO {
    static func getFollowingList(uid: Int, page: Int, pageSize: Int) -> Self {
        .get(
            "/feed/following/list",
            query: ["targetUid": String(uid), "page": String(page), "pageSize": String(pageSize)]
        )
    }

    static func getFollowerList(uid: Int, page: Int, pageSize: Int) -> Self {
        .get(
            "/feed/follower/list",
            query: ["targetUid": String(uid), "page": String(page), "pageSize": String(pageSize)]
        )
    }
}

// MARK: - Relationships

extension Endpoint where Response == UserActionResponseDTO {
    static func followUser(_ body: FollowUserRequestDTO) -> Self {
        .post("/feed/following", body: body)
    }

    static func unfollowUser(_ body: UnfollowUserRequestDTO) -> Self {
        .post("/feed/unfollowing", body: body)
    }

    static func blockUser(_ body: BlockUserRequestDTO) -> Self {
        .post("/block/user", body: body)
    }

    static func unblockUser(_ body: BlockUserRequestDTO) -> Self {
        .delete("/block/delete/user", body: body)
    }

    static func hideUser(_ body: HideUserRequestDTO) -> Self {
        .post("/block/hideuser", body: body)
    }

    static func showUser(_ body: HideUserRequestDTO) -> Self {
        .delete("/block/delete/hideuser", body: body)
    }
}

// MARK: - History

extension Endpoint where Response == GetBrowsingHistoryResponseDTO {
    static func getBrowsingHistory(videoTitle: String?) -> Self {
        guard let videoTitle, !videoTitle.isEmpty else {
            return .get("/history/filter")
        }
        return .get("/history/filter", query: ["videoTitle": videoTitle])
    }
}

extension Endpoint where Response == UpdateBrowsingHistoryResponseDTO {
    static func updateBrowsingHistory(_ body: UpdateBrowsingHistoryRequestDTO) -> Self {
        .post("/history/merge", body: body)
    }
}

// MARK: - Search & Tags

extension Endpoint where Response == KeywordVideoSearchResponseDTO {
    static func searchVideos(keyword: String) -> Self {
        .get("/video/search", query: ["keyword": keyword])
    }
}

extension Endpoint where Response == TagVideoSearchResponseDTO {
    static func searchVideosByTags(_ body: SearchVideosByTagsRequestDTO) -> Self {
        .post("/video/search/tag", body: body)
    }
}

extension Endpoint where Response == VideoTagSearchResponseDTO {
    static func searchVideoTags(query: String) -> Self {
        .get("/video/tag/search", query: ["tagName": query])
    }
}

// MARK: - Privacy & Invitations

extension Endpoint where Response == PrivacySettingsResponseDTO {
    static var getPrivacySettings: Self {
        .post("/user/settings", body: [String: String]())
    }

    static func updatePrivacySettings(_ body: PrivacySettingsUpdateDTO) -> Self {
        .post("/user/settings/update", body: body)
    }
}

extension Endpoint where Response == InvitationListResponseDTO {
    static var getMyInvitationCode: Self {
        .get("/user/myInvitationCode")
    }
}

extension Endpoint where Response == InvitationCreationResponseDTO {
    static var createInvitationCode: Self {
        .post("/user/createInvitationCode", body: [String: String]())
    }
}

// MARK: - Blocking Rules

extension Endpoint where Response == BlockingListResponseDTO {
    static func getBlockingRules(category: BlockingRuleCategory, page: Int, pageSize: Int) -> Self {
        .get(
            "/block/list",
            query: ["type": category.rawValue, "page": String(page), "pageSize": String(pageSize)]
        )
    }
}

extension Endpoint where Response == BlockingMutationResponseDTO {
    static func addBlockingRule(category: BlockingRuleCategory, body: BlockingChangeRequestDTO) -> Self {
        .post("/block/\(category.blockingPathComponent)", body: body)
    }

    static func removeBlockingRule(category: BlockingRuleCategory, body: BlockingChangeRequestDTO) -> Self {
        .delete("/block/delete/\(category.blockingPathComponent)", body: body)
    }
}

extension Endpoint where Response == BlockingUserResponseDTO {
    static func getBlockingUserInfo(uid: Int) -> Self {
        .get("/user/info", query: ["uid": String(uid)])
    }
}

extension Endpoint where Response == BlockingTagSearchResponseDTO {
    static func searchBlockingTags(query: String) -> Self {
        .get("/video/tag/search", query: ["tagName": query])
    }
}

private extension BlockingRuleCategory {
    var blockingPathComponent: String {
        switch self {
        case .block: "user"
        case .hide: "hideuser"
        case .tag, .keyword, .regex: rawValue
        }
    }
}
