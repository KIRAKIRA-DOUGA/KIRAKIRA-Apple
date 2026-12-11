import Foundation
import Testing
@testable import KIRAKIRA

@Suite
@MainActor
struct CommentModelTests {
    @Test
    func emptyCommentsWithoutAggregateCountDecode() throws {
        let response = try decode(#"{"success":true,"videoCommentList":[]}"#)
        #expect(response.videoCommentCount == 0)
        #expect(response.videoCommentList.isEmpty)
    }

    @Test
    func missingNullAndEmptyCommentsDecodeAsEmpty() throws {
        for json in [
            #"{"success":true}"#,
            #"{"success":true,"videoCommentCount":null,"videoCommentList":null}"#,
            #"{"success":true,"videoCommentCount":0,"videoCommentList":[]}"#,
        ] {
            let response = try decode(json)
            #expect(response.videoCommentCount == 0)
            #expect(response.videoCommentList.isEmpty)
        }
    }

    @Test
    func explicitCountIsPreserved() throws {
        let response = try decode(#"{"success":true,"videoCommentCount":42,"videoCommentList":[]}"#)
        #expect(response.videoCommentCount == 42)
    }

    @Test
    func rejectedAndMalformedResponsesDoNotBecomeEmptyContent() {
        for json in [
            #"{"success":false,"videoCommentCount":0,"videoCommentList":[]}"#,
            #"{}"#,
            #"{"success":true,"videoCommentList":"invalid"}"#,
            #"{"success":true,"videoCommentList":[{}]}"#,
            #"{"success":true,"videoCommentCount":"invalid","videoCommentList":[]}"#,
        ] {
            #expect(throws: (any Error).self) {
                try decode(json)
            }
        }
    }

    private func decode(_ json: String) throws -> VideoRequestCommentDTO {
        try JSONDecoder().decode(VideoRequestCommentDTO.self, from: Data(json.utf8))
    }
}
