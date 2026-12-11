import Foundation

nonisolated struct SessionSnapshot: Equatable, Sendable {
    let id: UUID
    let credentials: Credentials?
    let bootstrapHint: String?

    init(id: UUID, credentials: Credentials?, bootstrapHint: String? = nil) {
        self.id = id
        self.credentials = credentials
        self.bootstrapHint = bootstrapHint
    }
}
