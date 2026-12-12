import Foundation

nonisolated enum APIError: Error, LocalizedError, Equatable {
    case invalidURL
    case requestFailed(Error)
    case decodingError(Error)
    case httpError(statusCode: Int)
    case unknown

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return String(localized: "ERROR_INVALID_URL")
        case .requestFailed:
            return String(localized: "ERROR_NETWORK_REQUEST_FAILED")
        case .decodingError:
            return String(localized: "ERROR_RESPONSE_DECODING_FAILED")
        case .httpError(let code):
            return String.localizedStringWithFormat(
                String(localized: "ERROR_HTTP_STATUS"),
                code
            )
        case .unknown:
            return String(localized: "ERROR_UNKNOWN")
        }
    }

    /// A missing response, timeout or server error is not evidence that a write failed.
    /// Each service still decides which of its own business errors are rejections.
    static func isDefiniteWriteRejection(_ error: Error, businessRejection: (Error) -> Bool) -> Bool {
        switch error {
        case APIError.requestFailed(let underlying):
            return isDefiniteWriteRejection(underlying, businessRejection: businessRejection)
        case APIError.invalidURL, is EncodingError:
            return true
        case APIError.httpError(let status):
            return (400..<500).contains(status) && status != 408
        case let urlError as URLError:
            return [.badURL, .unsupportedURL, .notConnectedToInternet, .cannotFindHost, .dnsLookupFailed]
                .contains(urlError.code)
        default:
            return businessRejection(error)
        }
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case (.invalidURL, .invalidURL),
            (.requestFailed, .requestFailed),
            (.decodingError, .decodingError),
            (.httpError, .httpError):
            return true
        default:
            return false
        }
    }
}
