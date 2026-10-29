import Foundation

nonisolated struct VideoRequestCommentDTO: Codable {
    let videoCommentCount: Int
    let videoCommentList: [VideoCommentDTO]
}

nonisolated struct VideoCommentDTO: Codable, Identifiable, Equatable {
    let _id: String
    let text: String  // the comment text
    let commentIndex: Int
    let emitTime: Date
    let userInfo: UserInfoDTO
    let upvoteCount: Int
    let isUpvote: Bool
    let downvoteCount: Int
    let isDownvote: Bool

    var id: String { _id }

    static func == (lhs: Self, rhs: Self) -> Bool {
        return lhs._id == rhs._id
    }

    var score: Int {
        upvoteCount - downvoteCount
    }
}
