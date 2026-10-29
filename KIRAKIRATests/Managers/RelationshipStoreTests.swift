import XCTest

@testable import KIRAKIRA

@MainActor
final class RelationshipStoreTests: XCTestCase {
    func testFollowRejectsOverlappingRelationshipMutations() async {
        await assertOverlappingActionsAreIgnored { await $0.toggleFollow(uid: 99) }
    }

    func testBlockRejectsOverlappingRelationshipMutations() async {
        await assertOverlappingActionsAreIgnored { await $0.toggleBlock(uid: 99) }
    }

    func testHideRejectsOverlappingRelationshipMutations() async {
        await assertOverlappingActionsAreIgnored { await $0.toggleHidden(uid: 99) }
    }

    func testSuccessfulFollowPublishesTheCapturedDesiredState() async {
        let api = ControlledRelationshipAPI()
        let session = AuthSession(credentials: account("A"))
        let store = RelationshipStore(apiService: api, session: session)
        let relationship = store.relationship(for: 99)
        let action = Task { await store.toggleFollow(uid: 99) }
        _ = await api.waitForRequest(at: 0)
        await api.complete(at: 0)
        await action.value

        XCTAssertTrue(relationship.isFollowing)
        XCTAssertFalse(relationship.isLoading)
        XCTAssertTrue(store.relationship(for: 99) === relationship)
    }

    func testLateCompletionCannotUpdateNewSessionsRelationship() async {
        let api = ControlledRelationshipAPI()
        let session = AuthSession(credentials: account("A"))
        let store = RelationshipStore(apiService: api, session: session)
        let oldRelationship = store.relationship(for: 99)
        let action = Task { await store.toggleFollow(uid: 99) }
        let credentials = await api.waitForRequest(at: 0)
        XCTAssertEqual(credentials?.uuid, "A")

        session.activate(account("B"))
        let newRelationship = store.relationship(for: 99)
        XCTAssertFalse(oldRelationship === newRelationship)
        await api.complete(at: 0)
        await action.value

        XCTAssertFalse(newRelationship.isFollowing)
        XCTAssertFalse(newRelationship.isLoading)
        XCTAssertNil(newRelationship.errorMessage)
    }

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

        XCTAssertFalse(newRelationship.isFollowing)
        XCTAssertNil(newRelationship.errorMessage)
    }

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
        XCTAssertTrue(relationship.isFollowing)
    }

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
        XCTAssertTrue(relationship.isFollowing)
    }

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
        XCTAssertFalse(store.relationship(for: 99).isFollowing)
    }

    private func assertOverlappingActionsAreIgnored(
        start: @escaping @MainActor (RelationshipStore) async -> Void
    ) async {
        let api = ControlledRelationshipAPI()
        let session = AuthSession(credentials: account("A"))
        let store = RelationshipStore(apiService: api, session: session)
        let action = Task { await start(store) }
        _ = await api.waitForRequest(at: 0)
        XCTAssertTrue(store.relationship(for: 99).isLoading)

        await store.toggleFollow(uid: 99)
        await store.toggleBlock(uid: 99)
        await store.toggleHidden(uid: 99)
        let count = await api.requestCount
        XCTAssertEqual(count, 1)

        await api.complete(at: 0)
        await action.value
        XCTAssertFalse(store.relationship(for: 99).isLoading)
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
