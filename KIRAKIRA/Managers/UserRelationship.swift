import Foundation

@MainActor
@Observable
final class UserRelationship {
    private(set) var isFollowing = false
    private(set) var isBlocked = false
    private(set) var isBlockedByOther = false
    private(set) var isHidden = false
    private(set) var isSelf: Bool
    private(set) var isLoading = false
    private(set) var followingCount: Int?
    private(set) var followerCount: Int?
    private(set) var errorMessage: String?
    private(set) var revision = 0
    private(set) var hasLoadedProfile = false
    private var hasBeenSeeded = false

    init(isSelf: Bool) {
        self.isSelf = isSelf
    }

    func beginMutation() {
        isLoading = true
        errorMessage = nil
        revision += 1
    }

    func finishMutation() {
        revision += 1
        isLoading = false
    }

    func seedProfile(_ response: GetPublicUserResponseDTO, stats: FollowStatsResponseDTO) {
        hasBeenSeeded = true
        hasLoadedProfile = true
        isBlocked = response.isBlocked
        isBlockedByOther = response.isBlockedByOther
        isHidden = response.isHidden
        if let profile = response.result {
            isFollowing = profile.isFollowing
            isSelf = profile.isSelf
        } else if isBlocked {
            isFollowing = false
        }
        if stats.success {
            followingCount = stats.followingCount ?? 0
            followerCount = stats.followerCount ?? 0
        }
    }

    func seedUploader(isFollowing: Bool, isSelf: Bool) {
        // A hide-only mutation changes the revision but tells us nothing about following.
        guard !hasBeenSeeded, !isLoading else { return }
        hasBeenSeeded = true
        self.isFollowing = isFollowing
        self.isSelf = isSelf
    }

    func setFollowing(_ value: Bool) {
        hasBeenSeeded = true
        if value != isFollowing, let followerCount {
            self.followerCount = max(0, followerCount + (value ? 1 : -1))
        }
        isFollowing = value
    }

    func setBlocked(_ value: Bool) {
        isBlocked = value
        if value { setFollowing(false) }
    }

    func setHidden(_ value: Bool) {
        isHidden = value
    }

    func setError(_ message: String) {
        errorMessage = message
    }

    func clearError() {
        errorMessage = nil
    }
}
