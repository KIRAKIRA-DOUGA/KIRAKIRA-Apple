import Foundation

struct FollowListLoadKey: Equatable {
    let uid: Int
    let kind: FollowListKind
    let sessionID: UUID
}
