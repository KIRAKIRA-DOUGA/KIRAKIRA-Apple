import Foundation

struct UserProfileLoadKey: Equatable {
    let uid: Int?
    let sessionID: UUID
    var reloadID: UUID?
}
