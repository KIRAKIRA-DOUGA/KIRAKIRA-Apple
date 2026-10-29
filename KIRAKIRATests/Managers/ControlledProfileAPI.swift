import Foundation

@testable import KIRAKIRA

/// Lets each profile load complete independently, even if its task was cancelled.
actor ControlledProfileAPI: APIServiceProtocol {
    private var counts: [String: Int] = [:]
    private var continuations: [String: CheckedContinuation<Data, Error>] = [:]
    private var observers: [String: [CheckedContinuation<Void, Never>]] = [:]

    func request<T: Decodable & Sendable>(_ endpoint: Endpoint, credentials: Credentials?, bootstrapHint: String?)
        async throws -> T
    {
        try await response(endpoint)
    }

    func request<T: Decodable & Sendable, U: Encodable & Sendable>(
        _ endpoint: Endpoint,
        body: U?,
        credentials: Credentials?,
        bootstrapHint: String?
    ) async throws -> T {
        try await response(endpoint)
    }

    func waitForBatch(_ index: Int) async {
        for resource in ["profile", "videos", "stats"] {
            let key = "\(resource)-\(index)"
            if continuations[key] != nil { continue }
            await withCheckedContinuation { observers[key, default: []].append($0) }
        }
    }

    func completeBatch(_ index: Int, isBlocked: Bool) {
        let profile = isBlocked ? "null" : #"{"username":"target","isFollowing":false,"isSelf":false}"#
        let profileJSON = """
            {"success":true,"isBlocked":\(isBlocked),"isBlockedByOther":false,"isHidden":false,"result":\(profile)}
            """
        let videosJSON = """
            {"success":true,"videosCount":0,"videos":[],"isBlocked":\(isBlocked),
            "isBlockedByOther":false,"isHidden":false}
            """
        continuations.removeValue(forKey: "profile-\(index)")?.resume(returning: Data(profileJSON.utf8))
        continuations.removeValue(forKey: "videos-\(index)")?.resume(returning: Data(videosJSON.utf8))
        continuations.removeValue(forKey: "stats-\(index)")?.resume(
            returning: Data(#"{"success":true,"followingCount":0,"followerCount":0}"#.utf8)
        )
    }

    private func response<T: Decodable & Sendable>(_ endpoint: Endpoint) async throws -> T {
        let resource: String
        switch endpoint {
        case .getUserInfo: resource = "profile"
        case .getUserVideos: resource = "videos"
        case .getFollowStats: resource = "stats"
        case .unblockUser:
            return try JSONDecoder().decode(T.self, from: Data(#"{"success":true}"#.utf8))
        default: throw URLError(.unsupportedURL)
        }
        let index = counts[resource, default: 0]
        counts[resource] = index + 1
        let key = "\(resource)-\(index)"
        let data = try await withCheckedThrowingContinuation { continuation in
            continuations[key] = continuation
            for observer in observers.removeValue(forKey: key) ?? [] {
                observer.resume()
            }
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
