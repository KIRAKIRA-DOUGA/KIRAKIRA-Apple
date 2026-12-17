import Alamofire
import Foundation

/// Captures authentication for one request so account changes cannot affect requests already in flight.
nonisolated struct APIAuthenticationAdapter: RequestAdapter {
    let credentials: Credentials?
    let bootstrapHint: String?

    func adapt(
        _ urlRequest: URLRequest,
        for session: Session,
        completion: @escaping @Sendable (Result<URLRequest, any Error>) -> Void
    ) {
        var request = urlRequest
        // Cookies are supplied exclusively by this request's captured credentials, including guest requests.
        request.httpShouldHandleCookies = false
        request.headers.remove(name: "Cookie")
        // Foundation ignores `allHTTPHeaderFields = [:]` when removing the last header.
        request.setValue(nil, forHTTPHeaderField: "Cookie")

        if let credentials {
            var cookie =
                "email=\(credentials.email); token=\(credentials.token); uid=\(credentials.uid); uuid=\(credentials.uuid)"
            if let bootstrapHint { cookie += "; user-data-bootstrap-hint=\(bootstrapHint)" }
            request.headers.update(name: "Cookie", value: cookie)
        }

        completion(.success(request))
    }
}
