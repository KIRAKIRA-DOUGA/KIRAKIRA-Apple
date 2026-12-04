import Alamofire
import Foundation

/// Wraps an endpoint as a `URLRequestConvertible` so Alamofire owns request creation.
nonisolated struct APIRequest: URLRequestConvertible, Sendable {
    private let buildRequest: @Sendable () throws -> URLRequest

    init<Response: Decodable & Sendable>(
        baseURL: String,
        endpoint: Endpoint<Response>,
        bodyEncoder: JSONParameterEncoder
    ) {
        self.buildRequest = {
            try endpoint.makeURLRequest(baseURL: baseURL, bodyEncoder: bodyEncoder)
        }
    }

    func asURLRequest() throws -> URLRequest {
        try buildRequest()
    }
}
