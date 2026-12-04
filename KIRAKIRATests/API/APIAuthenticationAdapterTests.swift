import Alamofire
import Foundation
import Testing

@testable import KIRAKIRA

@Suite
@MainActor
struct APIAuthenticationAdapterTests {
    @Test
    func testAuthenticationReplacesStaleCookiesWithCapturedCredentials() async throws {
        let credentials = Credentials(email: "user@example.com", token: "token", uid: 42, uuid: "account")
        let adapter = APIAuthenticationAdapter(credentials: credentials, bootstrapHint: "hint")
        var request = URLRequest(url: try #require(URL(string: "https://api.example/user/self")))
        request.setValue("token=stale", forHTTPHeaderField: "Cookie")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let adapted = try await adapt(request, using: adapter)

        #expect(
            adapted.value(forHTTPHeaderField: "Cookie")
                == "email=user@example.com; token=token; uid=42; uuid=account; user-data-bootstrap-hint=hint")
        #expect(!(adapted.httpShouldHandleCookies))
        #expect(adapted.value(forHTTPHeaderField: "Content-Type") == "application/json")
    }

    @Test
    func testGuestRemovesExistingCookiesAndIgnoresBootstrapHint() async throws {
        let adapter = APIAuthenticationAdapter(credentials: nil, bootstrapHint: "stale-hint")
        var request = URLRequest(url: try #require(URL(string: "https://api.example/video/home")))
        request.setValue("token=stale", forHTTPHeaderField: "Cookie")
        let adapted = try await adapt(request, using: adapter)

        #expect(adapted.value(forHTTPHeaderField: "Cookie") == nil)
        #expect(!(adapted.httpShouldHandleCookies))
    }

    private func adapt(_ request: URLRequest, using adapter: APIAuthenticationAdapter) async throws
        -> URLRequest
    {
        let session = Session(configuration: .ephemeral)
        return try await withCheckedThrowingContinuation { continuation in
            adapter.adapt(request, for: session) { continuation.resume(with: $0) }
        }
    }
}
