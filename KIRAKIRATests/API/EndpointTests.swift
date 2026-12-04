import Foundation
import Testing

@testable import KIRAKIRA

@Suite
@MainActor
struct EndpointTests {
    @Test
    func testSearchKeepsReservedCharactersInsideOneQueryValue() throws {
        let title = "cats&dogs + 日本語?#=%"
        let request = try Endpoint.getBrowsingHistory(videoTitle: title).makeURLRequest(baseURL: "https://api.example")
        let url = try #require(request.url)
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))

        #expect(url.path == "/history/filter")
        #expect(components.queryItems == [URLQueryItem(name: "videoTitle", value: title)])
        #expect(url.absoluteString.contains("%2B"))
    }

    @Test
    func testEmailPreservesPlusAddressing() throws {
        let request = try Endpoint.checkEmailExists(email: "user+alias@example.com")
            .makeURLRequest(baseURL: "https://api.example")
        let url = try #require(request.url)

        #expect(url.absoluteString.contains("user%2Balias%40example.com"))
        #expect(request.httpMethod == "GET")
    }

    @Test
    func testEmptyHistorySearchOmitsQuery() throws {
        for title in [nil, ""] as [String?] {
            let request = try Endpoint.getBrowsingHistory(videoTitle: title)
                .makeURLRequest(baseURL: "https://api.example")
            #expect(request.url?.query == nil)
        }
    }

    @Test
    func testPaginationAndConfiguredBasePathArePreserved() throws {
        let request = try Endpoint.getFollowingList(uid: 42, page: 2, pageSize: 20)
            .makeURLRequest(baseURL: "https://api.example/v1")
        let url = try #require(request.url)
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let parameters = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value) })

        #expect(url.path == "/v1/feed/following/list")
        #expect(parameters == ["targetUid": "42", "page": "2", "pageSize": "20"])
    }

    @Test
    func testMutationMethodsMatchExistingBackendContract() throws {
        let selfInfoBody = SelfUserInfoRequestDTO(uuid: "u", token: "t")
        let unblockBody = BlockUserRequestDTO(blockUid: 1)
        let selfInfoRequest = try Endpoint.getSelfInfo(selfInfoBody).makeURLRequest(baseURL: "https://api.example")
        let logoutRequest = try Endpoint.logout.makeURLRequest(baseURL: "https://api.example")
        let unblockRequest = try Endpoint.unblockUser(unblockBody).makeURLRequest(baseURL: "https://api.example")
        #expect(selfInfoRequest.httpMethod == "POST")
        #expect(logoutRequest.httpMethod == "GET")
        #expect(unblockRequest.httpMethod == "DELETE")
    }

    @Test
    func testRelativeBaseURLIsRejected() {
        #expect(throws: APIError.invalidURL) {
            try Endpoint.getHomeVideos.makeURLRequest(baseURL: "/relative")
        }
    }
}
