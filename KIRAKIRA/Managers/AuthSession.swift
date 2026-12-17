import Foundation

/// Shared account identity. Each activation gets a fresh identity, including signing back in to the same account.
@MainActor
@Observable
final class AuthSession {
    private(set) var snapshot: SessionSnapshot

    var credentials: Credentials? { snapshot.credentials }
    var sessionID: UUID { snapshot.id }

    init(credentials: Credentials? = nil, bootstrapHint: String? = nil) {
        snapshot = SessionSnapshot(id: UUID(), credentials: credentials, bootstrapHint: bootstrapHint)
    }

    func activate(_ credentials: Credentials?, bootstrapHint: String? = nil) {
        snapshot = SessionSnapshot(id: UUID(), credentials: credentials, bootstrapHint: bootstrapHint)
    }

    func updateCredentials(_ credentials: Credentials, bootstrapHint: String? = nil) {
        guard snapshot.credentials?.uuid == credentials.uuid,
            snapshot.credentials?.token == credentials.token
        else { return }
        snapshot = SessionSnapshot(id: snapshot.id, credentials: credentials, bootstrapHint: bootstrapHint)
    }
}
