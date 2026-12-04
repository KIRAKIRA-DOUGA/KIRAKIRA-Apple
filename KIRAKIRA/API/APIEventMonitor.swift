import Alamofire
import Foundation
import OSLog

/// Logs Alamofire request lifecycle events and task metrics without exposing credentials.
nonisolated final class APIEventMonitor: EventMonitor {
    let queue = DispatchQueue(label: "moe.kirakira.api.eventMonitor")
    private let logger = Logger(subsystem: "moe.kirakira", category: "API")

    func requestDidResume(_ request: Request) {
        let method = request.request?.httpMethod ?? ""
        let path = request.request?.url?.path ?? ""
        logger.debug("\(method, privacy: .public) \(path, privacy: .public)")
    }

    func request(_ request: Request, didFailToCreateURLRequestWithError error: AFError) {
        logger.error("Failed to create URLRequest: \(error.localizedDescription, privacy: .public)")
    }

    func request(_ request: Request, didGatherMetrics metrics: URLSessionTaskMetrics) {
        let method = request.request?.httpMethod ?? ""
        let path = request.request?.url?.path ?? ""
        let durationMs = Int(metrics.taskInterval.duration * 1000)
        if let statusCode = request.response?.statusCode {
            logger.debug(
                "\(method, privacy: .public) \(path, privacy: .public) -> \(statusCode) (\(durationMs)ms)"
            )
        }
    }

    func request<Value>(_ request: DataRequest, didParseResponse response: DataResponse<Value, AFError>) {
        guard case .failure(let error) = response.result else { return }
        if error.isExplicitlyCancelledError || (error.underlyingError as? URLError)?.code == .cancelled {
            return
        }

        let path = request.request?.url?.path ?? ""
        switch error {
        case .responseValidationFailed(reason: .unacceptableStatusCode(let statusCode)):
            logger.error("HTTP Error: \(statusCode) for \(path, privacy: .public)")
        case .responseValidationFailed(reason: .unacceptableContentType(_, let responseContentType)):
            logger.error(
                "Unexpected Content-Type \(responseContentType, privacy: .public) for \(path, privacy: .public)"
            )
        case .responseSerializationFailed:
            logger.error("Response decoding failed for \(path, privacy: .public)")
        default:
            logger.error("Request failed for \(path, privacy: .public)")
        }
    }
}
