import Foundation

@MainActor
@Observable
final class RelationshipStore {
    private let apiService: any APIServiceProtocol
    private let session: AuthSession
    @ObservationIgnored private var sessionID: UUID
    @ObservationIgnored private var relationships: [Int: UserRelationship] = [:]

    init(apiService: any APIServiceProtocol, session: AuthSession) {
        self.apiService = apiService
        self.session = session
        sessionID = session.snapshot.id
    }

    func isCurrent(_ snapshot: SessionSnapshot) -> Bool {
        session.snapshot.id == snapshot.id
    }

    func relationship(for uid: Int) -> UserRelationship {
        // A new login is a new session even when it selects the same account.
        // Reading through the store synchronously retires all previous-session state.
        if sessionID != session.snapshot.id {
            relationships = [:]
            sessionID = session.snapshot.id
        }
        if let relationship = relationships[uid] { return relationship }
        let relationship = UserRelationship(isSelf: session.credentials?.uid == uid)
        relationships[uid] = relationship
        return relationship
    }

    func seedProfile(
        uid: Int,
        response: GetPublicUserResponseDTO,
        stats: FollowStatsResponseDTO,
        session snapshot: SessionSnapshot,
        expectedRevision: Int
    ) {
        guard isCurrent(snapshot) else { return }
        let relationship = relationship(for: uid)
        // Profile reloads can overlap a mutation in another scene. A response
        // started before that mutation must not restore the old relationship.
        guard relationship.revision == expectedRevision, !relationship.isLoading else { return }
        relationship.seedProfile(response, stats: stats)
    }

    func seedUploader(uid: Int, isFollowing: Bool, isSelf: Bool, session snapshot: SessionSnapshot) {
        guard isCurrent(snapshot) else { return }
        relationship(for: uid).seedUploader(isFollowing: isFollowing, isSelf: isSelf)
    }

    func toggleFollow(uid: Int) async {
        let relationship = relationship(for: uid)
        guard !relationship.isSelf, !relationship.isBlocked, !relationship.isBlockedByOther else { return }
        let following = !relationship.isFollowing
        await perform(relationship: relationship) { credentials, bootstrapHint in
            if following {
                try await self.apiService.request(
                    .followUser(FollowUserRequestDTO(followingUid: uid)),
                    credentials: credentials,
                    bootstrapHint: bootstrapHint
                )
            } else {
                try await self.apiService.request(
                    .unfollowUser(UnfollowUserRequestDTO(unfollowingUid: uid)),
                    credentials: credentials,
                    bootstrapHint: bootstrapHint
                )
            }
        } apply: {
            $0.setFollowing(following)
        }
    }

    func toggleBlock(uid: Int) async {
        let relationship = relationship(for: uid)
        guard !relationship.isSelf else { return }
        let blocked = !relationship.isBlocked
        await perform(relationship: relationship) { credentials, bootstrapHint in
            let body = BlockUserRequestDTO(blockUid: uid)
            return try await self.apiService.request(
                blocked ? .blockUser(body) : .unblockUser(body),
                credentials: credentials, bootstrapHint: bootstrapHint
            )
        } apply: {
            $0.setBlocked(blocked)
        }
    }

    func toggleHidden(uid: Int) async {
        let relationship = relationship(for: uid)
        guard !relationship.isSelf else { return }
        let hidden = !relationship.isHidden
        await perform(relationship: relationship) { credentials, bootstrapHint in
            let body = HideUserRequestDTO(hideUid: uid)
            return try await self.apiService.request(
                hidden ? .hideUser(body) : .showUser(body),
                credentials: credentials, bootstrapHint: bootstrapHint
            )
        } apply: {
            $0.setHidden(hidden)
        }
    }

    private func perform(
        relationship: UserRelationship,
        request: (Credentials, String?) async throws -> UserActionResponseDTO,
        apply: (UserRelationship) -> Void
    ) async {
        let snapshot = session.snapshot
        guard let credentials = snapshot.credentials, !relationship.isLoading else { return }
        relationship.beginMutation()
        defer { relationship.finishMutation() }
        do {
            let response = try await request(credentials, snapshot.bootstrapHint)
            try Task.checkCancellation()
            guard isCurrent(snapshot) else { return }
            guard response.success else {
                relationship.setError(response.message ?? String(localized: .errorRequestFailed))
                return
            }
            apply(relationship)
        } catch is CancellationError {
            return
        } catch {
            guard isCurrent(snapshot) else { return }
            relationship.setError(error.localizedDescription)
        }
    }
}
