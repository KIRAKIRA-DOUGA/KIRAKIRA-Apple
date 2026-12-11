import Foundation
import Testing
@testable import KIRAKIRA

@Suite
@MainActor
struct InvitationTests {
    @Test
    func decodesOnlyRequiredBackendFieldsAndMilliseconds() async throws {
        let response = try InvitationTestSupport.list()
        let invitations = try response.validated(expectedUID: 1)
        #expect(invitations == [InvitationTestSupport.invitation()])
        #expect(invitations.first?.id == "fixture-code-a")
        #expect(invitations.first?.createdAt.timeIntervalSince1970 == 1_700_000_000)
    }

    @Test
    func assigneePresenceDeterminesUsedEvenIfZero() async throws {
        for assignee: Int? in [nil, 0, 2] {
            let response = try InvitationTestSupport.list([InvitationTestSupport.payload(assignee: assignee)])
            #expect(try response.validated(expectedUID: 1).first?.used == (assignee != nil))
        }
        var payload = InvitationTestSupport.payload()
        payload["assignee"] = NSNull()
        payload["isPending"] = true
        payload["usedDateTime"] = 1_700_000_000_000
        let response = try InvitationTestSupport.list([payload])
        #expect(try response.validated(expectedUID: 1).first?.used == false)
    }

    @Test
    func successfulMissingOrNullListIsInvalidButExplicitEmptyListIsValid() async throws {
        for object: [String: Any] in [
            ["success": true],
            ["success": true, "invitationCodeResult": NSNull()],
        ] {
            let response: InvitationListResponseDTO = try InvitationTestSupport.decode(object)
            let error = #expect(throws: InvitationError.self) {
                try response.validated(expectedUID: 1)
            }
            guard case .invalidResponse = error else {
                Issue.record("Expected invalid response")
                return
            }
        }
        let response = try InvitationTestSupport.list([])
        #expect(try response.validated(expectedUID: 1) == [])
    }

    @Test
    func rejectsMismatchedOrInvalidCreatorAndBlankCodes() async throws {
        for payload in [
            InvitationTestSupport.payload(uid: 2),
            InvitationTestSupport.payload(uid: 0),
            InvitationTestSupport.payload(code: ""),
            InvitationTestSupport.payload(code: " \n\t "),
        ] {
            let response = try InvitationTestSupport.list([payload])
            #expect(throws: (any Error).self) {
                try response.validated(expectedUID: 1)
            }
        }
    }

    @Test
    func rejectsInvalidAndNonFiniteTimes() async throws {
        for milliseconds in [-1.0, .infinity, -.infinity, .nan, Double.greatestFiniteMagnitude] {
            let dto = InvitationDTO(creatorUid: 1, invitationCode: "fixture-code-a", generationDateTime: milliseconds, assignee: nil)
            #expect(throws: (any Error).self) {
                try dto.validated(expectedUID: 1)
            }
        }
        let dto = InvitationDTO(creatorUid: 1, invitationCode: "fixture-code-a", generationDateTime: 0, assignee: nil)
        #expect(try dto.validated(expectedUID: 1).createdAt.timeIntervalSince1970 == 0)
    }

    @Test
    func missingRequiredFieldsAndWrongTypesFailDecoding() async throws {
        for key in ["creatorUid", "invitationCode", "generationDateTime"] {
            var payload = InvitationTestSupport.payload()
            payload.removeValue(forKey: key)
            #expect(throws: (any Error).self) {
                try InvitationTestSupport.list([payload])
            }
        }
        var payload = InvitationTestSupport.payload()
        payload["assignee"] = "not-an-integer"
        #expect(throws: (any Error).self) {
            try InvitationTestSupport.list([payload])
        }
    }

    @Test
    func sortsUnusedFirstNewestFirstThenCodeAndDeduplicatesDeterministically() async {
        let a = InvitationTestSupport.invitation(code: "fixture-a", seconds: 100)
        let b = InvitationTestSupport.invitation(code: "fixture-b", seconds: 100)
        let newest = InvitationTestSupport.invitation(code: "fixture-newest", seconds: 200)
        let used = InvitationTestSupport.invitation(code: "fixture-used", seconds: 300, used: true)
        let olderDuplicate = InvitationTestSupport.invitation(code: "fixture-a", seconds: 50)
        let usedDuplicate = InvitationTestSupport.invitation(code: "fixture-a", seconds: 400, used: true)
        let input = [used, b, olderDuplicate, newest, a, usedDuplicate, a]
        #expect(Invitation.sorted(input) == [newest, a, b, used])
        #expect(Invitation.sorted(Array(input.reversed())) == [newest, a, b, used])
    }

    @Test
    func listValidationAlsoSortsAndDeduplicates() async throws {
        let response = try InvitationTestSupport.list([
            InvitationTestSupport.payload(code: "fixture-b"),
            InvitationTestSupport.payload(code: "fixture-a"),
            InvitationTestSupport.payload(code: "fixture-a"),
        ])
        #expect(try response.validated(expectedUID: 1).map(\.code) == ["fixture-a", "fixture-b"])
    }
}
