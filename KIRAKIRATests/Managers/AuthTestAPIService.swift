import Foundation

@testable import KIRAKIRA

/// Requests remain suspended until the test explicitly supplies a response.
actor AuthTestAPIService: APIServiceProtocol {
    private var requestCount = 0
    private var requests: [Int: CheckedContinuation<Data, Error>] = [:]
    private var waiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    func request<T: Decodable & Sendable>(_ endpoint: Endpoint, credentials: Credentials?, bootstrapHint: String?)
        async throws -> T
    {
        let data = try await nextResponse()
        return try JSONDecoder().decode(T.self, from: data)
    }

    func request<T: Decodable & Sendable, U: Encodable & Sendable>(
        _ endpoint: Endpoint,
        body: U?,
        credentials: Credentials?,
        bootstrapHint: String?
    ) async throws -> T {
        try await request(endpoint, credentials: credentials, bootstrapHint: bootstrapHint)
    }

    func waitForRequests(_ count: Int) async {
        guard requestCount < count else { return }
        await withCheckedContinuation { continuation in
            waiters.append((count: count, continuation: continuation))
        }
    }

    func respond(to index: Int, json: String) {
        requests.removeValue(forKey: index)?.resume(returning: Data(json.utf8))
    }

    private func nextResponse() async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            requests[requestCount] = continuation
            requestCount += 1
            let ready = waiters.filter { $0.count <= requestCount }
            waiters.removeAll { $0.count <= requestCount }
            for waiter in ready { waiter.continuation.resume() }
        }
    }
}
