import Foundation

nonisolated protocol APIServiceProtocol: Sendable {
    @discardableResult
    func request<Response: Decodable & Sendable>(
        _ endpoint: Endpoint<Response>,
        credentials: Credentials?,
        bootstrapHint: String?
    ) async throws -> Response
}

extension APIServiceProtocol {
    @discardableResult
    func request<Response: Decodable & Sendable>(
        _ endpoint: Endpoint<Response>,
        credentials: Credentials?
    ) async throws -> Response {
        try await request(endpoint, credentials: credentials, bootstrapHint: nil)
    }
}
