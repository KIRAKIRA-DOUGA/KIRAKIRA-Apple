import Foundation

nonisolated struct Credentials: Codable, Hashable, Sendable {
    let email: String
    let token: String
    let uid: Int
    let uuid: String

}
