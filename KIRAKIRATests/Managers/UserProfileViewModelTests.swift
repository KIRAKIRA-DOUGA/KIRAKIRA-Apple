import Foundation
import Testing

@testable import KIRAKIRA

@Suite
@MainActor
struct UserProfileViewModelTests {
    @Test
    func testOlderBlockedProfileCannotOverwriteNewerUnblockReload() async throws {
        let api = ControlledProfileAPI()
        let session = AuthSession(credentials: account)
        let relationships = RelationshipStore(apiService: api, session: session)
        let model = UserProfileViewModel()
        let blockedResponse = try JSONDecoder().decode(
            GetPublicUserResponseDTO.self,
            from: Data(#"{"success":true,"isBlocked":true,"isBlockedByOther":false,"isHidden":false}"#.utf8)
        )
        relationships.seedProfile(
            uid: 99, response: blockedResponse,
            stats: FollowStatsResponseDTO(success: true, message: nil, followingCount: 0, followerCount: 0),
            session: session.snapshot, expectedRevision: 0
        )

        let oldLoad = Task {
            await model.load(uid: 99, apiService: api, session: session, relationships: relationships)
        }
        await api.waitForBatch(0)
        await relationships.toggleBlock(uid: 99)
        #expect(!(relationships.relationship(for: 99).isBlocked))

        let newLoad = Task {
            await model.load(uid: 99, apiService: api, session: session, relationships: relationships)
        }
        await api.waitForBatch(1)
        await api.completeBatch(1, isBlocked: false)
        await newLoad.value
        #expect(model.profile != nil)

        await api.completeBatch(0, isBlocked: true)
        await oldLoad.value
        #expect(model.profile != nil)
        #expect(!(model.isBlocked))
        #expect(model.profileState.errorMessage == nil)
    }

    @Test
    func testCancellingOldCallerDoesNotCancelNewLoad() async {
        let api = ControlledProfileAPI()
        let session = AuthSession(credentials: account)
        let relationships = RelationshipStore(apiService: api, session: session)
        let model = UserProfileViewModel()
        let oldLoad = Task {
            await model.load(uid: 99, apiService: api, session: session, relationships: relationships)
        }
        await api.waitForBatch(0)
        let newLoad = Task {
            await model.load(uid: 99, apiService: api, session: session, relationships: relationships)
        }
        await api.waitForBatch(1)
        oldLoad.cancel()
        await api.completeBatch(1, isBlocked: false)
        await newLoad.value
        await api.completeBatch(0, isBlocked: true)
        await oldLoad.value

        #expect(model.profile != nil)
        #expect(!(model.isBlocked))
        #expect(!(model.profileState.isLoading))
    }

    private var account: Credentials {
        Credentials(email: "account@example.com", token: "token", uid: 1, uuid: "account")
    }
}
