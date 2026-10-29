import XCTest

@testable import KIRAKIRA

final class UserAccountTests: XCTestCase {
    func testExistingFlatAccountRetainsCredentialsAndProfile() throws {
        let json =
            #"{"email":"user@example.com","token":"token","uid":1,"uuid":"account","username":"user","avatar":"avatar","userDataBootstrapHint":"hint","followerCount":4}"#
        let account = try JSONDecoder().decode(UserAccount.self, from: Data(json.utf8))

        XCTAssertEqual(account.credentials.email, "user@example.com")
        XCTAssertEqual(account.credentials.token, "token")
        XCTAssertEqual(account.username, "user")
        XCTAssertEqual(account.avatar, "avatar")
        XCTAssertEqual(account.userDataBootstrapHint, "hint")
        XCTAssertEqual(account.followerCount, 4)
    }

    func testSavedAccountKeepsFlatFormatAndRoundTripsMetadata() throws {
        let account = UserAccount(
            credentials: Credentials(email: "user@example.com", token: "token", uid: 1, uuid: "account"),
            userDataBootstrapHint: "hint", username: "user", avatar: "avatar", followerCount: 4
        )
        let data = try JSONEncoder().encode(account)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

        XCTAssertEqual(object["email"] as? String, "user@example.com")
        XCTAssertEqual(object["username"] as? String, "user")
        XCTAssertNil(object["credentials"])
        XCTAssertEqual(try JSONDecoder().decode(UserAccount.self, from: data), account)
    }

    func testCredentialsContainOnlyAuthenticationFields() throws {
        let credentials = Credentials(email: "user@example.com", token: "token", uid: 1, uuid: "account")
        let data = try JSONEncoder().encode(credentials)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

        XCTAssertEqual(Set(object.keys), ["email", "token", "uid", "uuid"])
        XCTAssertEqual(try JSONDecoder().decode(Credentials.self, from: data), credentials)
    }
}
