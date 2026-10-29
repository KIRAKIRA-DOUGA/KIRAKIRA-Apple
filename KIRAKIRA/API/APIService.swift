import Foundation
import OSLog

actor APIService: APIServiceProtocol {
    private let session: URLSession
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder

    private let logger = Logger(subsystem: "moe.kirakira", category: "API")

    init(session: URLSession = URLSession(configuration: .ephemeral)) {
        self.session = session
        self.decoder = JSONDecoder()
        self.decoder.dateDecodingStrategy = .millisecondsSince1970

        self.encoder = JSONEncoder()
        self.encoder.dateEncodingStrategy = .millisecondsSince1970
    }

    func request<T: Decodable & Sendable>(_ endpoint: Endpoint, credentials: Credentials?, bootstrapHint: String?)
        async throws -> T
    {
        return try await request(endpoint, body: nil as String?, credentials: credentials, bootstrapHint: bootstrapHint)
    }

    func request<T: Decodable & Sendable, U: Encodable & Sendable>(
        _ endpoint: Endpoint,
        body: U?,
        credentials: Credentials?,
        bootstrapHint: String?
    ) async throws -> T {
        try Task.checkCancellation()
        guard let url = await endpoint.url else {
            logger.error("Invalid URL for endpoint")
            throw APIError.invalidURL
        }

        let endpointMethod = await endpoint.method
        logger.debug("\(endpointMethod.rawValue.uppercased()) \(url.absoluteString)")

        var request = URLRequest(url: url)
        request.httpMethod = await endpoint.method.rawValue.uppercased()

        // Authentication belongs to the captured calling session, never a global account lookup.
        if let credentials {
            var cookie =
                "email=\(credentials.email); token=\(credentials.token); uid=\(credentials.uid); uuid=\(credentials.uuid)"
            if let bootstrapHint { cookie += "; user-data-bootstrap-hint=\(bootstrapHint)" }
            request.setValue(cookie, forHTTPHeaderField: "Cookie")
        }
        // Prevent URLSession cookie storage from silently authenticating guest requests.
        request.httpShouldHandleCookies = false

        // Set body for POST requests
        if let body {
            request.httpBody = try encoder.encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let responseData: Data
        let response: URLResponse
        do {
            (responseData, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        }
        try Task.checkCancellation()
        logger.info("Received response from \(url.absoluteString)")

        // TODO: Handle 401 unauthorized globally

        guard let httpResponse = response as? HTTPURLResponse,
            (200...299).contains(httpResponse.statusCode)
        else {
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? -1
            logger.error("HTTP Error: \(statusCode) for URL \(url.absoluteString)")
            throw APIError.httpError(statusCode: statusCode)
        }

        do {
            let decodedResponse = try decoder.decode(T.self, from: responseData)
            logger.debug("Decoded response successfully for \(url.absoluteString)")
            return decodedResponse
        } catch {
            logger.error("Decoding error for URL \(url.absoluteString): \(error)")
            throw APIError.decodingError(error)
        }
    }
}
