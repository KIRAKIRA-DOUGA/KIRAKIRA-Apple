import Foundation
@testable import KIRAKIRA

@MainActor
final class MockVideoSearchTransport: VideoSearchTransport {
    var lookupResponse: VideoTagSearchResponseDTO?

    func tag(id: Int) async throws -> VideoTagSearchResponseDTO {
        if let error { throw error }
        guard let lookupResponse else { throw VideoSearchError.rejected }
        return lookupResponse
    }

    var keywordResponse: KeywordVideoSearchResponseDTO?
    var tagResponse: TagVideoSearchResponseDTO?
    var suggestionResponse: VideoTagSearchResponseDTO?
    var error: Error?
    private(set) var keywordCalls = 0
    private(set) var tagCalls: [[Int]] = []
    private(set) var suggestionCalls = 0

    func searchVideos(keyword: String) async throws -> KeywordVideoSearchResponseDTO {
        keywordCalls += 1
        if let error { throw error }
        guard let keywordResponse else { throw VideoSearchError.rejected }
        return keywordResponse
    }

    func searchVideos(tagIDs: [Int]) async throws -> TagVideoSearchResponseDTO {
        tagCalls.append(tagIDs)
        if let error { throw error }
        guard let tagResponse else { throw VideoSearchError.rejected }
        return tagResponse
    }

    func searchTags(query: String) async throws -> VideoTagSearchResponseDTO {
        suggestionCalls += 1
        if let error { throw error }
        guard let suggestionResponse else { throw VideoSearchError.rejected }
        return suggestionResponse
    }
}
