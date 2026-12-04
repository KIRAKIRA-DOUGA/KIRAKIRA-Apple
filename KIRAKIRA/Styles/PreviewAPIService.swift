import Foundation

/// Previews never access the live backend or the user's persisted credentials.
nonisolated struct PreviewAPIService: APIServiceProtocol {
    func request<Response: Decodable & Sendable>(
        _ endpoint: Endpoint<Response>,
        credentials: Credentials?,
        bootstrapHint: String?
    ) async throws -> Response {
        throw APIError.unknown
    }
}
