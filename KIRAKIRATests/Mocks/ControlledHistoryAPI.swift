import Foundation

@testable import KIRAKIRA

/// Deliberately allows responses after cancellation to exercise stale-response isolation.
actor ControlledHistoryAPI: APIServiceProtocol {
    struct Request: Sendable {
        let credentials: Credentials?
        let isRecord: Bool
    }

    private var requests: [Request] = []
    private var continuations: [Int: CheckedContinuation<Data, Error>] = [:]
    private var observers: [Int: [CheckedContinuation<Request, Never>]] = [:]

    var requestCount: Int { requests.count }

    func request<Response: Decodable & Sendable>(
        _ endpoint: Endpoint<Response>,
        credentials: Credentials?,
        bootstrapHint: String?
    ) async throws -> Response {
        try await response(endpoint: endpoint, credentials: credentials, bootstrapHint: bootstrapHint)
    }

    func waitForRequest(at index: Int) async -> Request {
        if requests.indices.contains(index) { return requests[index] }
        return await withCheckedContinuation { continuation in
            observers[index, default: []].append(continuation)
        }
    }

    func completeHistory(at index: Int, videoID: Int, anchor: Int) {
        let json = """
            {"success":true,"result":[{"category":"video","videoId":\(videoID),"title":"History",\
            "anchor":"\(anchor)","lastUpdateDateTime":1000}]}
            """
        continuations.removeValue(forKey: index)?.resume(returning: Data(json.utf8))
    }

    func completeRecord(at index: Int) {
        continuations.removeValue(forKey: index)?.resume(returning: Data(#"{"success":true}"#.utf8))
    }

    func fail(at index: Int) {
        continuations.removeValue(forKey: index)?.resume(throwing: URLError(.cannotConnectToHost))
    }

    private func response<Response: Decodable & Sendable>(
        endpoint: Endpoint<Response>, credentials: Credentials?, bootstrapHint: String?
    ) async throws -> Response {
        let isRecord: Bool
        switch endpoint.path {
        case "/history/filter": isRecord = false
        case "/history/merge": isRecord = true
        default: throw URLError(.unsupportedURL)
        }
        let request = Request(credentials: credentials, isRecord: isRecord)
        let index = requests.count
        requests.append(request)
        let data = try await withCheckedThrowingContinuation { continuation in
            continuations[index] = continuation
            for observer in observers.removeValue(forKey: index) ?? [] {
                observer.resume(returning: request)
            }
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return try decoder.decode(Response.self, from: data)
    }
}
