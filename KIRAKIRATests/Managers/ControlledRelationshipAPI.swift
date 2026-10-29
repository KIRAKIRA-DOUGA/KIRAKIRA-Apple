import Foundation

@testable import KIRAKIRA

/// A controlled response boundary without timing assumptions or a live network.
actor ControlledRelationshipAPI: APIServiceProtocol {
    private var credentials: [Credentials?] = []
    private var continuations: [Int: CheckedContinuation<Data, Error>] = [:]
    private var observers: [Int: [CheckedContinuation<Credentials?, Never>]] = [:]

    var requestCount: Int { credentials.count }

    func request<T: Decodable & Sendable>(_ endpoint: Endpoint, credentials: Credentials?, bootstrapHint: String?)
        async throws -> T
    {
        try await response(credentials: credentials)
    }

    func request<T: Decodable & Sendable, U: Encodable & Sendable>(
        _ endpoint: Endpoint,
        body: U?,
        credentials: Credentials?,
        bootstrapHint: String?
    ) async throws -> T {
        try await response(credentials: credentials)
    }

    func waitForRequest(at index: Int) async -> Credentials? {
        if credentials.indices.contains(index) { return credentials[index] }
        return await withCheckedContinuation { observers[index, default: []].append($0) }
    }

    func complete(at index: Int) {
        continuations.removeValue(forKey: index)?.resume(returning: Data(#"{"success":true}"#.utf8))
    }

    func fail(at index: Int) {
        continuations.removeValue(forKey: index)?.resume(throwing: URLError(.cannotConnectToHost))
    }

    private func response<T: Decodable & Sendable>(credentials requestCredentials: Credentials?) async throws -> T {
        let index = credentials.count
        credentials.append(requestCredentials)
        let data = try await withCheckedThrowingContinuation { continuation in
            continuations[index] = continuation
            for observer in observers.removeValue(forKey: index) ?? [] {
                observer.resume(returning: requestCredentials)
            }
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
