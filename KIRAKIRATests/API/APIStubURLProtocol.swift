import Foundation
import os

/// Uses fixed hosts for scenarios so concurrent tests do not share mutable response handlers.
nonisolated final class APIStubURLProtocol: URLProtocol, @unchecked Sendable {
    private static let attemptCounts = OSAllocatedUnfairLock<[String: Int]>(initialState: [:])

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        switch url.host {
        case "cancelled.example":
            client?.urlProtocol(self, didFailWithError: URLError(.cancelled))
            return
        case "offline.example":
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        case "retry-once.example":
            let key = "\(request.httpMethod ?? "GET"):\(url.absoluteString)"
            let attempt = Self.attemptCounts.withLock { counts -> Int in
                let next = (counts[key] ?? 0) + 1
                counts[key] = next
                return next
            }
            if attempt == 1 {
                client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
                return
            }
        default:
            break
        }

        let statusCode: Int
        let contentType: String
        let data: Data
        switch url.host {
        case "unauthorized.example":
            statusCode = 401
            contentType = "application/json"
            data = Data(#"{"message":"Expired session"}"#.utf8)
        case "invalid-json.example":
            statusCode = 200
            contentType = "application/json"
            data = Data("not JSON".utf8)
        case "html.example":
            statusCode = 200
            contentType = "text/html"
            data = Data("<html><body>Gateway Error</body></html>".utf8)
        case "empty.example":
            statusCode = 204
            contentType = "application/json"
            data = Data()
        default:
            statusCode = 200
            contentType = "application/json"
            do {
                data = try JSONSerialization.data(withJSONObject: [
                    "date": 1_700_000_000_000,
                    "cookie": request.value(forHTTPHeaderField: "Cookie") ?? "",
                ])
            } catch {
                client?.urlProtocol(self, didFailWithError: error)
                return
            }
        }
        guard
            let response = HTTPURLResponse(
                url: url, statusCode: statusCode, httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": contentType]
            )
        else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
