import Foundation
import Testing
@testable import KIRAKIRA

@Suite
@MainActor
struct PrivacySettingsTests {
    @Test
    func wireIDsAndVisibilityValues() async {
        #expect(PrivacyItem.allCases.map(\.rawValue) == ["privary.birthday", "privary.age", "privary.follow", "privary.fans", "privary.favorites"])
        #expect(PrivacyVisibility.allCases.map(\.rawValue) == ["public", "following", "private"])
    }

    @Test
    func missingArraysDefaultToPublic() async throws {
        let response = try PrivacyTestSupport.decode(["success": true, "userSettings": ["uid": 1]])
        let settings = try response.validated(expectedUID: 1)
        #expect(settings.values == PrivacyTestSupport.values())
    }

    @Test
    func requiresMatchingPositiveUIDAndSettings() async throws {
        for object: [String: Any] in [
            ["success": true],
            ["success": true, "userSettings": [:]],
            ["success": true, "userSettings": ["uid": 0]],
            ["success": true, "userSettings": ["uid": 2]],
            ["success": false, "userSettings": ["uid": 1]]
        ] {
            let response = try PrivacyTestSupport.decode(object)
            #expect(throws: (any Error).self) {
                try response.validated(expectedUID: 1)
            }
        }
    }

    @Test
    func rejectsInvalidVisibility() async {
        #expect(throws: (any Error).self) {
            try PrivacyTestSupport.decode([
                "success": true,
                "userSettings": ["uid": 1, "userPrivaryVisibilitiesSetting": [["privaryId": "privary.age", "visibilitiesType": "followers"]]]
            ])
        }
    }

    @Test
    func rejectsDuplicateAndBlankIDs() async throws {
        for entries in [
            [["privaryId": "privary.age", "visibilitiesType": "public"], ["privaryId": "privary.age", "visibilitiesType": "private"]],
            [["privaryId": " ", "visibilitiesType": "public"]]
        ] {
            let response = try PrivacyTestSupport.decode(["success": true, "userSettings": ["uid": 1, "userPrivaryVisibilitiesSetting": entries]])
            #expect(throws: (any Error).self) {
                try response.validated(expectedUID: 1)
            }
        }
        let response = try PrivacyTestSupport.decode([
            "success": true,
            "userSettings": ["uid": 1, "userLinkedAccountsVisibilitiesSetting": [
                ["platformId": "platform.github", "visibilitiesType": "public"],
                ["platformId": "platform.github", "visibilitiesType": "private"]
            ]]
        ])
        #expect(throws: (any Error).self) {
            try response.validated(expectedUID: 1)
        }
    }

    @Test
    func updatePreservesUnknownAndLinkedEntriesAndOnlyEncodesPrivacy() async throws {
        let unknown = PrivacySettings.Entry(id: "privary.future", visibility: .following)
        let linked = PrivacySettings.LinkedAccount(platformID: "platform.github", visibility: .private)
        let original = PrivacySettings(uid: 1, entries: [unknown], linkedAccounts: [linked])
        let body = try PrivacySettingsUpdateDTO(original: original, values: PrivacyTestSupport.values(.private))
        #expect(body.entries.first == unknown)
        #expect(body.entries.count == 6)
        #expect(body.linkedAccounts == [linked])
        let json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(body)) as? [String: Any])
        #expect(Set(json.keys) == ["userPrivaryVisibilitiesSetting", "userLinkedAccountsVisibilitiesSetting"])
        let entries = try #require(json["userPrivaryVisibilitiesSetting"] as? [[String: String]])
        #expect(entries.last == ["privaryId": "privary.favorites", "visibilitiesType": "private"])
        #expect(throws: (any Error).self) {
            try PrivacySettingsUpdateDTO(original: original, values: [:])
        }
    }
}
