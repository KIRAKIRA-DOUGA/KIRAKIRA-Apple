import Foundation

nonisolated protocol APIServiceProtocol: Sendable {
    func request<T: Decodable & Sendable>(_ endpoint: Endpoint, credentials: Credentials?, bootstrapHint: String?)
        async throws -> T
    func request<T: Decodable & Sendable, U: Encodable & Sendable>(
        _ endpoint: Endpoint,
        body: U?,
        credentials: Credentials?,
        bootstrapHint: String?
    ) async throws -> T
}

extension APIServiceProtocol {
    func request<T: Decodable & Sendable>(_ endpoint: Endpoint, credentials: Credentials?) async throws -> T {
        try await request(endpoint, credentials: credentials, bootstrapHint: nil)
    }

    func request<T: Decodable & Sendable, U: Encodable & Sendable>(
        _ endpoint: Endpoint, body: U?, credentials: Credentials?
    ) async throws -> T {
        try await request(endpoint, body: body, credentials: credentials, bootstrapHint: nil)
    }
}
