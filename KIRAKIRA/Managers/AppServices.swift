import Foundation

/// App-wide services share one session; navigation state is owned separately by each scene.
@MainActor
@Observable
final class AppServices {
    let apiService: any APIServiceProtocol
    let auth: AuthManager
    let history: BrowsingHistoryManager
    let relationships: RelationshipStore

    init(
        apiService: any APIServiceProtocol,
        credentialStore: any CredentialStoreProtocol,
        defaults: UserDefaults = .standard
    ) {
        self.apiService = apiService
        let auth = AuthManager(apiService: apiService, credentialStore: credentialStore, defaults: defaults)
        self.auth = auth
        history = BrowsingHistoryManager(apiService: apiService, session: auth.session)
        relationships = RelationshipStore(apiService: apiService, session: auth.session)
    }
}
