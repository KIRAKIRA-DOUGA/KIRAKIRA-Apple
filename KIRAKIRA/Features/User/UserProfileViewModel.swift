import Foundation

@MainActor
@Observable
final class UserProfileViewModel {
    private var storedProfileState: LoadingState<PublicUserProfile> = .idle
    private var storedVideosState: LoadingState<[ThumbVideoItem]> = .idle
    private(set) var uid: Int?
    private(set) var loadedSessionID: UUID?
    private var relationship: UserRelationship?
    private var session: AuthSession?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var activeLoadID: UUID?

    private var currentRelationship: UserRelationship? {
        guard loadedSessionID == session?.snapshot.id else { return nil }
        return relationship
    }

    var profileState: LoadingState<PublicUserProfile> {
        loadedSessionID == session?.snapshot.id ? storedProfileState : .idle
    }

    var videosState: LoadingState<[ThumbVideoItem]> {
        loadedSessionID == session?.snapshot.id ? storedVideosState : .idle
    }

    var followingCount: Int? { currentRelationship?.followingCount }
    var followerCount: Int? { currentRelationship?.followerCount }
    var isBlocked: Bool { currentRelationship?.isBlocked ?? false }
    var isBlockedByOther: Bool { currentRelationship?.isBlockedByOther ?? false }
    var isHidden: Bool { currentRelationship?.isHidden ?? false }
    var isFollowing: Bool { currentRelationship?.isFollowing ?? false }
    var isSelf: Bool { currentRelationship?.isSelf ?? false }
    var isRelationshipLoading: Bool { currentRelationship?.isLoading ?? false }
    var errorMessage: String? { currentRelationship?.errorMessage }

    var profile: PublicUserProfile? { profileState.value }
    var videos: [ThumbVideoItem] { videosState.value ?? [] }

    func load(
        uid: Int,
        apiService: any APIServiceProtocol,
        session: AuthSession,
        relationships: RelationshipStore
    ) async {
        // Settings dismissal and unblock actions can request another load while
        // an earlier refresh is suspended, including mutations in another scene.
        // Own and cancel the earlier task so only the latest load can publish.
        let loadID = UUID()
        loadTask?.cancel()
        activeLoadID = loadID
        let task = Task {
            await performLoad(
                uid: uid, apiService: apiService, session: session,
                relationships: relationships, loadID: loadID
            )
        }
        loadTask = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        if activeLoadID == loadID { loadTask = nil }
    }

    private func performLoad(
        uid: Int,
        apiService: any APIServiceProtocol,
        session: AuthSession,
        relationships: RelationshipStore,
        loadID: UUID
    ) async {
        guard !Task.isCancelled, activeLoadID == loadID else { return }
        self.session = session
        let snapshot = session.snapshot
        if self.uid != uid || loadedSessionID != snapshot.id {
            storedProfileState = .idle
            storedVideosState = .idle
        }
        self.uid = uid
        loadedSessionID = snapshot.id
        relationship = relationships.relationship(for: uid)
        let relationshipRevision = relationship?.revision ?? 0
        storedProfileState.beginLoading()
        storedVideosState.beginLoading()

        do {
            async let profileRequest: GetPublicUserResponseDTO = apiService.request(
                .getUserInfo(uid: uid), credentials: snapshot.credentials, bootstrapHint: snapshot.bootstrapHint
            )
            async let videosRequest: GetUserVideosResponseDTO = apiService.request(
                .getUserVideos(uid: uid), credentials: snapshot.credentials, bootstrapHint: snapshot.bootstrapHint
            )
            async let statsRequest: FollowStatsResponseDTO = apiService.request(
                .getFollowStats(uid: uid), credentials: snapshot.credentials, bootstrapHint: snapshot.bootstrapHint
            )
            let (profileResponse, videosResponse, statsResponse) = try await (
                profileRequest, videosRequest, statsRequest
            )
            try Task.checkCancellation()
            guard activeLoadID == loadID, session.snapshot.id == snapshot.id,
                loadedSessionID == snapshot.id, self.uid == uid
            else { return }
            guard profileResponse.success else { throw UserFeatureError.server(profileResponse.message) }

            relationships.seedProfile(
                uid: uid, response: profileResponse, stats: statsResponse,
                session: snapshot, expectedRevision: relationshipRevision
            )
            if let profile = profileResponse.result {
                storedProfileState = .success(profile)
            } else if profileResponse.isBlocked {
                storedProfileState = .empty
            } else {
                throw UserFeatureError.server(profileResponse.message)
            }

            if videosResponse.success {
                storedVideosState = videosResponse.videos.isEmpty ? .empty : .success(videosResponse.videos)
            } else {
                storedVideosState = .error(videosResponse.message ?? String(localized: .userVideosLoadFailed))
            }
        } catch is CancellationError {
            guard activeLoadID == loadID, session.snapshot.id == snapshot.id,
                loadedSessionID == snapshot.id, self.uid == uid
            else { return }
            storedProfileState.cancelLoading()
            storedVideosState.cancelLoading()
        } catch {
            guard activeLoadID == loadID, session.snapshot.id == snapshot.id,
                loadedSessionID == snapshot.id, self.uid == uid
            else { return }
            let message = error.localizedDescription
            storedProfileState = .error(message)
            storedVideosState = .error(message)
        }
    }

    func clearError() {
        currentRelationship?.clearError()
    }
}
