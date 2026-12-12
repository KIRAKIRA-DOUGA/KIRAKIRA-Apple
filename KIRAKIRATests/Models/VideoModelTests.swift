import Foundation
import Testing
@testable import KIRAKIRA

@Suite
@MainActor
struct VideoModelTests {
    @Test
    func detailResponseIncludesRealTagWireFields() throws {
        let response = try decode(tags: [[
            "tagId": 42,
            "tagNameList": [[
                "lang": "zhs",
                "tagName": [["name": "示例标签", "isDefault": true]],
            ]],
        ]])
        let video = try #require(response.video)
        #expect(video.videoId == 7)
        #expect(video.title == "Example video")
        #expect(video.videoPart.first?.link == "https://example.invalid/example.mpd")
        #expect(video.description == "Example description")
        #expect(video.videoCategory == "other")
        #expect(video.copyright == "original")
        #expect(!response.isBlocked)
        #expect(!response.isBlockedByOther)
        #expect(!response.isHidden)
        #expect(video.videoTagList?.first?.tagId == 42)
        #expect(video.tags.first?.displayName(locale: Locale(identifier: "zh-Hans")) == "示例标签")
    }

    @Test
    func missingNullAndEmptyTagsRemainCompatible() throws {
        #expect(try decode().video?.videoTagList == nil)
        #expect(try decode(tags: NSNull()).video?.videoTagList == nil)
        for response in [try decode(), try decode(tags: NSNull()), try decode(tags: [])] {
            #expect(try #require(response.video).tags.isEmpty)
        }
    }

    @Test
    func tagsPreserveFirstOccurrenceAndOrderAndExcludeNonpositiveIDs() throws {
        let response = try decode(tags: [
            ["tagId": 9, "tagNameList": [["lang": "en", "tagName": [["name": "First"]]]]],
            ["tagId": 0],
            ["tagId": 2],
            ["tagId": 9, "tagNameList": [["lang": "en", "tagName": [["name": "Duplicate"]]]]],
            ["tagId": -1],
            ["tagId": 5],
        ])
        let video = try #require(response.video)
        #expect(video.videoTagList?.count == 6)
        #expect(video.tags.map(\.id) == [9, 2, 5])
        #expect(video.tags.first?.displayName(locale: Locale(identifier: "en")) == "First")
    }

    @Test
    func malformedTagsFailDetailDecoding() {
        for tags: Any in ["not an array", [42], [["tagId": "42"]], [["tagId": 42, "tagNameList": "invalid"]]] {
            #expect(throws: (any Error).self) {
                try decode(tags: tags)
            }
        }
    }

    @Test
    func existingVideoIdentityEqualityIsUnchanged() throws {
        #expect(try decode().video == decode(tags: [["tagId": 42]]).video)
    }

    private func decode(tags: Any? = nil) throws -> GetVideoByKvidResponseDTO {
        var video: [String: Any] = [
            "videoId": 7,
            "videoPart": [["id": 1, "videoPartTitle": "Example part", "link": "https://example.invalid/example.mpd"]],
            "title": "Example video",
            "image": "example-image",
            "watchedCount": 12,
            "description": "Example description",
            "videoCategory": "other",
            "copyright": "original",
        ]
        video["videoTagList"] = tags
        let data = try JSONSerialization.data(withJSONObject: [
            "success": true,
            "video": video,
            "isBlocked": false,
            "isBlockedByOther": false,
            "isHidden": false,
        ])
        return try JSONDecoder().decode(GetVideoByKvidResponseDTO.self, from: data)
    }
}
