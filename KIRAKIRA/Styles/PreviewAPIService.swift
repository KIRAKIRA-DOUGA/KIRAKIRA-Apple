import Foundation

/// Previews never access the live backend or the user's persisted credentials.
nonisolated struct PreviewAPIService: APIServiceProtocol {
    func request<T: Decodable & Sendable>(_ endpoint: Endpoint, credentials: Credentials?, bootstrapHint: String?)
        async throws -> T
    {
        throw APIError.unknown
    }

    func request<T: Decodable & Sendable, U: Encodable & Sendable>(
        _ endpoint: Endpoint,
        body: U?,
        credentials: Credentials?,
        bootstrapHint: String?
    ) async throws -> T {
        throw APIError.unknown
    }
}
