import Foundation
import Testing

@testable import KIRAKIRA

@Suite
struct UserAccountTests {
    @Test
    func testExistingFlatAccountRetainsCredentialsAndProfile() throws {
        let json =
            #"{"email":"user@example.com","token":"token","uid":1,"uuid":"account","username":"user","avatar":"avatar","userDataBootstrapHint":"hint","followerCount":4}"#
        let account = try JSONDecoder().decode(UserAccount.self, from: Data(json.utf8))

        #expect(account.credentials.email == "user@example.com")
        #expect(account.credentials.token == "token")
        #expect(account.username == "user")
        #expect(account.avatar == "avatar")
        #expect(account.userDataBootstrapHint == "hint")
        #expect(account.followerCount == 4)
    }

    @Test
    func testSavedAccountKeepsFlatFormatAndRoundTripsMetadata() throws {
        let account = UserAccount(
            credentials: Credentials(email: "user@example.com", token: "token", uid: 1, uuid: "account"),
            userDataBootstrapHint: "hint", username: "user", avatar: "avatar", followerCount: 4
        )
        let data = try JSONEncoder().encode(account)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])

        #expect(object["email"] as? String == "user@example.com")
        #expect(object["username"] as? String == "user")
        #expect(object["credentials"] == nil)
        #expect(try JSONDecoder().decode(UserAccount.self, from: data) == account)
    }

    @Test
    func testCredentialsContainOnlyAuthenticationFields() throws {
        let credentials = Credentials(email: "user@example.com", token: "token", uid: 1, uuid: "account")
        let data = try JSONEncoder().encode(credentials)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])

        #expect(Set(object.keys) == ["email", "token", "uid", "uuid"])
        #expect(try JSONDecoder().decode(Credentials.self, from: data) == credentials)
    }
}
