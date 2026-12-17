import Foundation
@testable import KIRAKIRA

@MainActor
final class MockVideoSearchService: VideoSearchServiceProtocol, TagDetailServiceProtocol {
    var lookupHandler: ((Int) async throws -> VideoTag?)?
    private(set) var lookupIDs: [Int] = []

    func tag(id: Int) async throws -> VideoTag? {
        lookupIDs.append(id)
        return try await lookupHandler?(id)
    }

    var keywordHandler: ((String) async throws -> [ThumbVideoItem])?
    var tagHandler: (([Int]) async throws -> [ThumbVideoItem])?
    var suggestionHandler: ((String) async throws -> [VideoTag])?
    private(set) var keywordCalls = 0
    private(set) var tagCalls = 0
    private(set) var suggestionCalls = 0

    func searchVideos(keyword: String) async throws -> [ThumbVideoItem] {
        keywordCalls += 1
        return try await keywordHandler?(keyword) ?? []
    }

    func searchVideos(tagIDs: [Int]) async throws -> [ThumbVideoItem] {
        tagCalls += 1
        return try await tagHandler?(tagIDs) ?? []
    }

    func searchTags(query: String) async throws -> [VideoTag] {
        suggestionCalls += 1
        return try await suggestionHandler?(query) ?? []
    }
}
