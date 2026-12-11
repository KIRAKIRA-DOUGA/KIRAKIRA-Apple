import Foundation
@testable import KIRAKIRA

enum SearchTestSupport {
    static func decode<T: Decodable>(_ object: [String: Any], as type: T.Type = T.self) throws -> T {
        try JSONDecoder().decode(type, from: JSONSerialization.data(withJSONObject: object))
    }

    static func video(_ videoId: Int, title: String? = nil, uploader: String? = nil,
                      uploaderNickname: String? = nil, watchedCount: Int? = nil, duration: TimeInterval? = nil,
                      uploadDate: Date? = nil) -> ThumbVideoItem {
        ThumbVideoItem(
            videoId: videoId,
            title: title ?? "Video \(videoId)",
            image: nil,
            uploadDate: uploadDate,
            watchedCount: watchedCount,
            uploader: uploader,
            uploaderNickname: uploaderNickname,
            uploaderId: nil,
            duration: duration,
            description: nil
        )
    }

    static func tag(_ tagId: Int, name: String? = nil) -> VideoTag {
        VideoTag(tagId: tagId, tagNameList: [
            .init(lang: "zhs", tagName: [.init(name: name ?? "tag\(tagId)", isDefault: true)]),
        ])
    }
}
