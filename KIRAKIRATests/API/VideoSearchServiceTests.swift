import Foundation
import Testing
@testable import KIRAKIRA

@Suite
@MainActor
struct VideoSearchServiceTests {
    @Test func lookupUsesExistingPublicTagEndpointAndRejectsMismatchedIDs() async throws {
        let request = try Endpoint.getVideoTag(id: 7).makeURLRequest(baseURL: "https://example.invalid")
        #expect(request.url?.path == "/video/tag/get" && request.httpMethod == "POST")
        let data = try #require(request.httpBody)
        let body = try JSONDecoder().decode([String: [Int]].self, from: data)
        #expect(body == ["tagId": [7]])
        let transport = MockVideoSearchTransport()
        let service = VideoSearchService(transport: transport)
        transport.lookupResponse = .init(success: true, message: nil, result: [])
        #expect(try await service.tag(id: 7) == nil)
        let match = SearchTestSupport.tag(7)
        transport.lookupResponse = .init(success: true, message: nil, result: [match])
        #expect(try await service.tag(id: 7) == match)
        transport.lookupResponse = .init(success: true, message: nil, result: [match, SearchTestSupport.tag(8)])
        await #expect(throws: VideoSearchError.self) { try await service.tag(id: 7) }
        transport.lookupResponse = .init(success: true, message: nil, result: nil)
        await #expect(throws: VideoSearchError.self) { try await service.tag(id: 7) }
    }

    @Test
    func searchEndpointsEncodeQueryAndUseExpectedPaths() throws {
        let baseURL = "https://rosales.kirakira.moe"
        let query = "a&b=#?+ 中文/%"

        let request = try Endpoint.searchVideos(keyword: query).makeURLRequest(baseURL: baseURL)
        let url = try #require(request.url)
        let parsed = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(parsed.path == "/video/search")
        #expect(parsed.queryItems == [URLQueryItem(name: "keyword", value: query)])
        #expect(url.absoluteString.contains("%2B"))
        #expect(parsed.fragment == nil)
        #expect(request.httpMethod == "GET")

        let tagRequest = try Endpoint.searchVideoTags(query: query).makeURLRequest(baseURL: baseURL)
        let tagURL = try #require(tagRequest.url)
        let tagParsed = try #require(URLComponents(url: tagURL, resolvingAgainstBaseURL: false))
        #expect(tagParsed.path == "/video/tag/search")
        #expect(tagParsed.queryItems == [URLQueryItem(name: "tagName", value: query)])
        #expect(tagRequest.httpMethod == "GET")

        let byTagsRequest = try Endpoint.searchVideosByTags(SearchVideosByTagsRequestDTO(tagId: [1]))
            .makeURLRequest(baseURL: baseURL)
        #expect(byTagsRequest.url?.path == "/video/search/tag")
        #expect(byTagsRequest.httpMethod == "POST")
    }

    @Test
    func keywordSuccessAppliesUploaderFallbackAndDeduplicates() async throws {
        let transport = MockVideoSearchTransport()
        transport.keywordResponse = try SearchTestSupport.decode([
            "success": true,
            "videos": [
                ["videoId": 1, "title": "one", "uploader": "alice"],
                ["videoId": 2, "title": "two", "uploader": "bob", "uploaderNickname": "Bob"],
                ["videoId": 1, "title": "one-dup", "uploader": "mallory"],
            ],
        ])
        let videos = try await VideoSearchService(transport: transport).searchVideos(keyword: "k")
        #expect(videos.map(\.videoId) == [1, 2])
        #expect(videos[0].uploaderNickname == "alice")
        #expect(videos[0].title == "one")
        #expect(videos[1].uploaderNickname == "Bob")
        #expect(transport.keywordCalls == 1)
    }

    @Test
    func keywordRejectionThrowsRejected() async throws {
        let transport = MockVideoSearchTransport()
        transport.keywordResponse = try SearchTestSupport.decode(["success": false, "message": "no"])
        let error = await #expect(throws: VideoSearchError.self) {
            _ = try await VideoSearchService(transport: transport).searchVideos(keyword: "k")
        }
        #expect(error == .rejected)
    }

    @Test
    func tagSearchMapsUploaderInfoAndRejectsFailure() async throws {
        let transport = MockVideoSearchTransport()
        transport.tagResponse = try SearchTestSupport.decode([
            "success": true,
            "videos": [
                ["videoId": 1, "title": "one", "uploaderInfo": ["username": "alice", "userNickname": "Alice A"]],
                ["videoId": 2, "title": "two", "uploaderInfo": ["username": "bob", "userNickname": ""]],
                ["videoId": 1, "title": "one-dup"],
            ],
        ])
        let service = VideoSearchService(transport: transport)
        let videos = try await service.searchVideos(tagIDs: [3, 1])
        #expect(videos.map(\.videoId) == [1, 2])
        #expect(videos[0].uploaderNickname == "Alice A")
        #expect(videos[0].uploader == "alice")
        #expect(videos[1].uploaderNickname == "bob")
        #expect(transport.tagCalls == [[3, 1]])

        transport.tagResponse = try SearchTestSupport.decode(["success": false])
        let error = await #expect(throws: VideoSearchError.self) {
            _ = try await service.searchVideos(tagIDs: [1])
        }
        #expect(error == .rejected)
    }

    @Test
    func tagSearchToleratesFalseUploaderInfoWithoutExtraLookups() async throws {
        let transport = MockVideoSearchTransport()
        // Matches the production shape: Rosales sends `uploaderInfo: false` when the join fails.
        transport.tagResponse = try SearchTestSupport.decode([
            "success": true,
            "videosCount": 4,
            "videos": [
                ["videoId": 1, "title": "one", "uploaderId": 428, "uploadDate": 1_766_383_159_753, "uploaderInfo": false],
                ["videoId": 2, "title": "two", "uploaderId": 428, "uploaderInfo": NSNull()],
                ["videoId": 3, "title": "three", "uploaderId": 9],
                ["videoId": 4, "title": "four", "uploaderId": 5, "uploaderInfo": ["username": "eve", "userNickname": "Eve"]],
            ],
        ])

        let videos = try await VideoSearchService(transport: transport).searchVideos(tagIDs: [7])

        // Missing names stay missing until Rosales returns them; the transport has no per-uploader lookup.
        #expect(videos.map(\.videoId) == [1, 2, 3, 4])
        #expect(videos.map(\.uploaderNickname) == [nil, nil, nil, "Eve"])
        #expect(videos.map(\.uploaderId) == [428, 428, 9, 5])
    }

    @Test
    func emptyTagSearchDecodes() async throws {
        let transport = MockVideoSearchTransport()
        transport.tagResponse = try SearchTestSupport.decode([
            "success": true, "message": "通过 TAG ID 搜索未找到视频", "videosCount": 0, "videos": [],
        ])
        let videos = try await VideoSearchService(transport: transport).searchVideos(tagIDs: [7, 999_999])
        #expect(videos.isEmpty)
    }

    @Test
    func tagSuggestionsFilterInvalidAndDuplicateTags() async throws {
        let transport = MockVideoSearchTransport()
        transport.suggestionResponse = try SearchTestSupport.decode([
            "success": true,
            "result": [
                ["tagId": 1, "tagNameList": []],
                ["tagId": 0, "tagNameList": []],
                ["tagId": -3, "tagNameList": []],
                ["tagId": 1, "tagNameList": []],
                ["tagId": 2, "tagNameList": []],
            ],
        ])
        let tags = try await VideoSearchService(transport: transport).searchTags(query: "t")
        #expect(tags.map(\.tagId) == [1, 2])
        #expect(transport.suggestionCalls == 1)

        transport.suggestionResponse = try SearchTestSupport.decode(["success": false])
        let error = await #expect(throws: VideoSearchError.self) {
            _ = try await VideoSearchService(transport: transport).searchTags(query: "t")
        }
        #expect(error == .rejected)
    }
}
