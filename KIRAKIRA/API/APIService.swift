import Alamofire
import Foundation

nonisolated final class APIService: APIServiceProtocol, Sendable {
    private let baseURL: String
    private let session: Session
    private let retryPolicy: RetryPolicy?

    init(
        baseURL: String = "https://rosales.kirakira.moe",
        session: Session? = nil,
        retryPolicy: RetryPolicy? = RetryPolicy(retryLimit: 2, retryableHTTPMethods: [.get])
    ) {
        self.baseURL = baseURL
        self.retryPolicy = retryPolicy
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.af.ephemeral
            configuration.httpShouldSetCookies = false
            configuration.httpCookieStorage = nil
            configuration.headers.add(.accept("application/json"))
            self.session = Session(
                configuration: configuration,
                redirectHandler: Redirector.doNotFollow,
                eventMonitors: [APIEventMonitor()]
            )
        }
    }

    @discardableResult
    func request<Response: Decodable & Sendable>(
        _ endpoint: Endpoint<Response>,
        credentials: Credentials?,
        bootstrapHint: String?
    ) async throws -> Response {
        try Task.checkCancellation()
        let request = APIRequest(baseURL: baseURL, endpoint: endpoint, bodyEncoder: Self.makeBodyEncoder())
        let authAdapter = APIAuthenticationAdapter(credentials: credentials, bootstrapHint: bootstrapHint)
        let interceptor = Interceptor(
            adapters: [authAdapter],
            retriers: retryPolicy.map { [$0] } ?? []
        )

        let response = await session.request(request, interceptor: interceptor)
            .validate(statusCode: 200..<300)
            .validate(contentType: ["application/json"])
            .serializingDecodable(Response.self, automaticallyCancelling: true, decoder: Self.makeDecoder())
            .response

        try Task.checkCancellation()
        switch response.result {
        case .success(let value):
            return value
        case .failure(let error):
            throw mapError(error)
        }
    }

    private func mapError(_ error: AFError) -> Error {
        if case .requestRetryFailed(_, let originalError) = error, let afError = originalError as? AFError {
            return mapError(afError)
        }
        if error.isExplicitlyCancelledError || (error.underlyingError as? URLError)?.code == .cancelled {
            return CancellationError()
        }
        switch error {
        case .createURLRequestFailed(let underlyingError):
            if let apiError = underlyingError as? APIError {
                return apiError
            }
            return APIError.requestFailed(underlyingError)
        case .responseValidationFailed(reason: .unacceptableStatusCode(let statusCode)):
            return APIError.httpError(statusCode: statusCode)
        case .responseSerializationFailed:
            return APIError.decodingError(error.underlyingError ?? error)
        default:
            return APIError.requestFailed(error.underlyingError ?? error)
        }
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return decoder
    }

    private static func makeBodyEncoder() -> JSONParameterEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        return JSONParameterEncoder(encoder: encoder)
    }
}
