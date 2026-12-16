import Foundation
import Testing
@testable import KIRAKIRA

@Suite
@MainActor
struct CommentModelTests {
    @Test
    func missingNullAndEmptyCommentsDecodeAsEmpty() throws {
        for json in [
            #"{"success":true}"#,
            #"{"success":true,"videoCommentList":[]}"#,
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

    @Test
    func commentItemDecodesUidAndRequiresUid() throws {
        let validJSON = #"""
            {
                "success": true,
                "videoCommentCount": 1,
                "videoCommentList": [
                    {
                        "_id": "comment-1",
                        "uid": 42,
                        "text": "Hello",
                        "commentIndex": 1,
                        "emitTime": 1700000000,
                        "userInfo": {
                            "username": "alice",
                            "userNickname": "Alice",
                            "avatar": "avatar-1"
                        },
                        "upvoteCount": 3,
                        "isUpvote": false,
                        "downvoteCount": 1,
                        "isDownvote": false
                    }
                ]
            }
            """#
        let response = try decode(validJSON)
        let comment = try #require(response.videoCommentList.first)
        #expect(comment.uid == 42)
        #expect(comment.userInfo.username == "alice")
        #expect(comment.userInfo.userNickname == "Alice")
        #expect(comment.userInfo.avatar == "avatar-1")

        let missingUidJSON = #"""
            {
                "success": true,
                "videoCommentCount": 1,
                "videoCommentList": [
                    {
                        "_id": "comment-1",
                        "text": "Hello",
                        "commentIndex": 1,
                        "emitTime": 1700000000,
                        "userInfo": {
                            "username": "alice",
                            "userNickname": "Alice"
                        },
                        "upvoteCount": 3,
                        "isUpvote": false,
                        "downvoteCount": 1,
                        "isDownvote": false
                    }
                ]
            }
            """#
        #expect(throws: (any Error).self) {
            try decode(missingUidJSON)
        }
    }

    private func decode(_ json: String) throws -> VideoRequestCommentDTO {
        try JSONDecoder().decode(VideoRequestCommentDTO.self, from: Data(json.utf8))
    }
}
