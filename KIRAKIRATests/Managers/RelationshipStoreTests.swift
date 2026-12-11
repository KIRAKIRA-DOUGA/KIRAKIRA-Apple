import Foundation
import Testing

@testable import KIRAKIRA

@Suite
@MainActor
struct RelationshipStoreTests {
    @Test
    func testFollowRejectsOverlappingRelationshipMutations() async {
        await assertOverlappingActionsAreIgnored { await $0.toggleFollow(uid: 99) }
    }

    @Test
    func testBlockRejectsOverlappingRelationshipMutations() async {
        await assertOverlappingActionsAreIgnored { await $0.toggleBlock(uid: 99) }
    }

    @Test
    func testHideRejectsOverlappingRelationshipMutations() async {
        await assertOverlappingActionsAreIgnored { await $0.toggleHidden(uid: 99) }
    }

    @Test
    func testSuccessfulFollowPublishesTheCapturedDesiredState() async {
        let api = ControlledRelationshipAPI()
        let session = AuthSession(credentials: account("A"))
        let store = RelationshipStore(apiService: api, session: session)
        let relationship = store.relationship(for: 99)
        let action = Task { await store.toggleFollow(uid: 99) }
        _ = await api.waitForRequest(at: 0)
        await api.complete(at: 0)
        await action.value

        #expect(relationship.isFollowing)
        #expect(!(relationship.isLoading))
        #expect(store.relationship(for: 99) === relationship)
    }

    @Test
    func testLateCompletionCannotUpdateNewSessionsRelationship() async {
        let api = ControlledRelationshipAPI()
        let session = AuthSession(credentials: account("A"))
        let store = RelationshipStore(apiService: api, session: session)
        let oldRelationship = store.relationship(for: 99)
        let action = Task { await store.toggleFollow(uid: 99) }
        let credentials = await api.waitForRequest(at: 0)
        #expect(credentials?.uuid == "A")

        session.activate(account("B"))
        let newRelationship = store.relationship(for: 99)
        #expect(!(oldRelationship === newRelationship))
        await api.complete(at: 0)
        await action.value

        #expect(!(newRelationship.isFollowing))
        #expect(!(newRelationship.isLoading))
        #expect(newRelationship.errorMessage == nil)
    }

    @Test
    func testLateFailureCannotPublishAnErrorAfterReturningToSameAccount() async {
        let api = ControlledRelationshipAPI()
        let session = AuthSession(credentials: account("A"))
        let store = RelationshipStore(apiService: api, session: session)
        let action = Task { await store.toggleFollow(uid: 99) }
        _ = await api.waitForRequest(at: 0)
        session.activate(account("B"))
        session.activate(account("A"))
        let newRelationship = store.relationship(for: 99)
        await api.fail(at: 0)
        await action.value

        #expect(!(newRelationship.isFollowing))
        #expect(newRelationship.errorMessage == nil)
    }

    @Test
    func testProfileSeedStartedBeforeMutationCannotUndoFollowing() async throws {
        let api = ControlledRelationshipAPI()
        let session = AuthSession(credentials: account("A"))
        let store = RelationshipStore(apiService: api, session: session)
        let relationship = store.relationship(for: 99)
        let revision = relationship.revision
        let action = Task { await store.toggleFollow(uid: 99) }
        _ = await api.waitForRequest(at: 0)
        await api.complete(at: 0)
        await action.value

        store.seedProfile(
            uid: 99, response: try profile(isFollowing: false), stats: stats,
            session: session.snapshot, expectedRevision: revision
        )
        #expect(relationship.isFollowing)
    }

    @Test
    func testProfileSeedStartedDuringMutationCannotUndoFollowing() async throws {
        let api = ControlledRelationshipAPI()
        let session = AuthSession(credentials: account("A"))
        let store = RelationshipStore(apiService: api, session: session)
        let action = Task { await store.toggleFollow(uid: 99) }
        _ = await api.waitForRequest(at: 0)
        let relationship = store.relationship(for: 99)
        let revisionDuringMutation = relationship.revision
        await api.complete(at: 0)
        await action.value

        store.seedProfile(
            uid: 99, response: try profile(isFollowing: false), stats: stats,
            session: session.snapshot, expectedRevision: revisionDuringMutation
        )
        #expect(relationship.isFollowing)
    }

    @Test
    func testPreviousSessionProfileSeedIsIgnored() throws {
        let api = ControlledRelationshipAPI()
        let session = AuthSession(credentials: account("A"))
        let store = RelationshipStore(apiService: api, session: session)
        let origin = session.snapshot
        let revision = store.relationship(for: 99).revision
        session.activate(account("B"))
        store.seedProfile(
            uid: 99, response: try profile(isFollowing: true), stats: stats,
            session: origin, expectedRevision: revision
        )
        #expect(!(store.relationship(for: 99).isFollowing))
    }

    private func assertOverlappingActionsAreIgnored(
        start: @escaping @MainActor (RelationshipStore) async -> Void
    ) async {
        let api = ControlledRelationshipAPI()
        let session = AuthSession(credentials: account("A"))
        let store = RelationshipStore(apiService: api, session: session)
        let action = Task { await start(store) }
        _ = await api.waitForRequest(at: 0)
        #expect(store.relationship(for: 99).isLoading)

        await store.toggleFollow(uid: 99)
        await store.toggleBlock(uid: 99)
        await store.toggleHidden(uid: 99)
        let count = await api.requestCount
        #expect(count == 1)

        await api.complete(at: 0)
        await action.value
        #expect(!(store.relationship(for: 99).isLoading))
    }

    private var stats: FollowStatsResponseDTO {
        FollowStatsResponseDTO(success: true, message: nil, followingCount: 3, followerCount: 10)
    }

    private func profile(isFollowing: Bool) throws -> GetPublicUserResponseDTO {
        let json = """
            {"success":true,"isBlocked":false,"isBlockedByOther":false,"isHidden":false,
            "result":{"isFollowing":\(isFollowing),"isSelf":false}}
            """
        return try JSONDecoder().decode(GetPublicUserResponseDTO.self, from: Data(json.utf8))
    }

    private func account(_ id: String) -> Credentials {
        Credentials(email: "\(id)@example.com", token: "token-\(id)", uid: id == "A" ? 1 : 2, uuid: id)
    }
}
