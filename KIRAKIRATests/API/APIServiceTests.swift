import Alamofire
import Foundation
import Testing

@testable import KIRAKIRA

@Suite
@MainActor
struct APIServiceTests {
    nonisolated private struct Response: Decodable, Sendable {
        let date: Date
        let cookie: String
    }

    nonisolated private struct FollowBody: Encodable, Sendable {
        let followingUid: Int
    }

    @Test
    func testBodyRequestUsesCapturedAuthentication() async throws {
        let credentials = Credentials(email: "user@example.com", token: "token", uid: 1, uuid: "account")
        let endpoint = Endpoint<Response>.post("/feed/following", body: FollowBody(followingUid: 2))
        let response = try await makeService().request(
            endpoint, credentials: credentials, bootstrapHint: "hint"
        )

        #expect(
            response.cookie == "email=user@example.com; token=token; uid=1; uuid=account; user-data-bootstrap-hint=hint"
        )
    }

    @Test
    func testConcurrentRequestsKeepTheirOwnAuthenticationAndDecodeMilliseconds() async throws {
        let api = makeService()
        let first = Credentials(email: "first@example.com", token: "first-token", uid: 1, uuid: "first")
        let second = Credentials(email: "second@example.com", token: "second-token", uid: 2, uuid: "second")
        let selfInfo = Endpoint<Response>.post("/user/self")
        let homeVideos = Endpoint<Response>.get("/video/home")

        async let firstResponse = api.request(selfInfo, credentials: first, bootstrapHint: "first-hint")
        async let secondResponse = api.request(selfInfo, credentials: second, bootstrapHint: nil)
        async let guestResponse = api.request(homeVideos, credentials: nil, bootstrapHint: "stale-hint")
        let responses = try await (firstResponse, secondResponse, guestResponse)

        #expect(
            responses.0.cookie
                == "email=first@example.com; token=first-token; uid=1; uuid=first; user-data-bootstrap-hint=first-hint")
        #expect(responses.1.cookie == "email=second@example.com; token=second-token; uid=2; uuid=second")
        #expect(responses.2.cookie == "")
        #expect(responses.0.date == Date(timeIntervalSince1970: 1_700_000_000))
    }

    @Test
    func testUnauthorizedResponsePreservesHTTPStatus() async {
        let error = await #expect(throws: APIError.self) {
            try await makeService(host: "unauthorized.example").request(
                Endpoint<Response>.post("/user/self"), credentials: nil)
        }
        guard case APIError.httpError(let statusCode)? = error else {
            Issue.record("Expected an HTTP error")
            return
        }
        #expect(statusCode == 401)
    }

    @Test
    func testMalformedJSONProducesDecodingError() async {
        let error = await #expect(throws: APIError.self) {
            try await makeService(host: "invalid-json.example").request(
                Endpoint<Response>.get("/video/home"), credentials: nil)
        }
        guard case APIError.decodingError? = error else {
            Issue.record("Expected a decoding error")
            return
        }
    }

    @Test
    func testUnexpectedHTMLContentTypeFailsValidation() async {
        let error = await #expect(throws: APIError.self) {
            try await makeService(host: "html.example").request(
                Endpoint<Response>.get("/video/home"), credentials: nil)
        }
        guard case APIError.requestFailed? = error else {
            Issue.record("Expected a request validation error")
            return
        }
    }

    @Test
    func testInvalidBaseURLProducesInvalidURLError() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [APIStubURLProtocol.self]
        let service = APIService(
            baseURL: "/relative",
            session: Session(configuration: configuration),
            retryPolicy: nil
        )
        let error = await #expect(throws: APIError.self) {
            try await service.request(Endpoint<Response>.get("/video/home"), credentials: nil)
        }
        #expect(error == .invalidURL)
    }

    @Test
    func testURLSessionCancellationIsNormalized() async {
        await #expect(throws: CancellationError.self) {
            try await makeService(host: "cancelled.example").request(
                Endpoint<Response>.get("/video/home"), credentials: nil)
        }
    }

    @Test
    func testTransportFailurePreservesUnderlyingError() async {
        let error = await #expect(throws: APIError.self) {
            try await makeService(host: "offline.example").request(
                Endpoint<Response>.get("/video/home"), credentials: nil)
        }
        guard case APIError.requestFailed(let underlyingError)? = error else {
            Issue.record("Expected a transport error")
            return
        }
        #expect((underlyingError as? URLError)?.code == .cannotConnectToHost)
    }

    @Test
    func testLogoutAcceptsNoContentResponse() async throws {
        try await makeService(host: "empty.example").request(.logout, credentials: nil)
    }

    @Test
    func testRetryPolicyRetriesGETButNotPOST() async throws {
        let fastRetry = RetryPolicy(
            retryLimit: 2,
            exponentialBackoffBase: 2,
            exponentialBackoffScale: 0.01,
            retryableHTTPMethods: [.get]
        )
        let service = makeService(host: "retry-once.example", retryPolicy: fastRetry)

        let getResponse = try await service.request(
            Endpoint<Response>.get("/video", query: ["videoId": "999"]), credentials: nil)
        #expect(getResponse.date == Date(timeIntervalSince1970: 1_700_000_000))

        let postError = await #expect(throws: APIError.self) {
            try await service.request(Endpoint<Response>.post("/user/self"), credentials: nil)
        }
        guard case APIError.requestFailed(let underlyingError)? = postError else {
            Issue.record("Expected POST request not to retry")
            return
        }
        #expect((underlyingError as? URLError)?.code == .networkConnectionLost)
    }

    private func makeService(
        host: String = "success.example",
        retryPolicy: RetryPolicy? = nil
    ) -> APIService {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [APIStubURLProtocol.self]
        return APIService(
            baseURL: "https://\(host)",
            session: Session(configuration: configuration),
            retryPolicy: retryPolicy
        )
    }
}
