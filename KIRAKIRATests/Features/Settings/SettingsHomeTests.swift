import Foundation
import Testing

@testable import KIRAKIRA

@Suite
@MainActor
struct SettingsHomeTests {
    private let api = AuthTestAPIService()
    private let store: AuthTestCredentialStore
    private let auth: AuthManager
    private let logout = SettingsLogout()
    private let defaults: UserDefaults
    private let suite = UUID().uuidString

    init() {
        defaults = UserDefaults(suiteName: suite)!
        store = AuthTestCredentialStore(accounts: [
            UserAccount(credentials: PrivacyTestSupport.credentials()),
            UserAccount(credentials: PrivacyTestSupport.credentials(uid: 2, uuid: "second")),
            UserAccount(credentials: PrivacyTestSupport.credentials(uid: 3, uuid: "third")),
        ])
        auth = AuthManager(apiService: api, credentialStore: store, defaults: defaults)
    }

    @Test
    func cancellingTheDialogInvalidatesTheConfirmation() async throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        let request = try showConfirmation()
        logout.showConfirmation = false
        logout.confirm(request)
        #expect(!logout.showConfirmation)
        #expect(logout.pending == nil)
        #expect(store.saveAttempts == 0)
        #expect(await api.requestCount == 0)
    }

    @Test
    func switchingAwayAndBackInvalidatesAnOldDialogAndQueuedWork() async throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        let old = try showConfirmation()
        let first = try #require(auth.currentAccount)
        auth.switchAccount(to: "second")
        logout.sessionChanged(signedIn: true)
        logout.confirm(old)
        #expect(logout.pending == nil)

        let queued = try showConfirmation()
        logout.confirm(queued)
        auth.switchAccount(to: first.id)
        auth.switchAccount(to: "second")
        // Even before SwiftUI delivers onChange, the queued request must see the new session.
        await logout.perform(queued, using: auth)
        #expect(auth.currentAccount?.id == "second")
        #expect(logout.pending == nil)
        #expect(store.saveAttempts == 0)
        #expect(await api.requestCount == 0)
    }

    @Test
    func cancelledOrReplacedWorkCannotLogOutAfterReentry() async throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = try showConfirmation()
        logout.confirm(first)
        let task = Task { await logout.perform(first, using: auth) }
        task.cancel()
        await task.value
        #expect(logout.pending == nil)

        let old = try showConfirmation()
        logout.confirm(old)
        logout.reset()
        let current = try showConfirmation()
        logout.confirm(current)
        await logout.perform(old, using: auth)
        #expect(logout.pending == current)
        #expect(logout.errorMessage == nil)
        #expect(store.saveAttempts == 0)
        #expect(await api.requestCount == 0)
    }

    @Test
    func persistenceFailurePreservesTheAccountAndCanBeAcknowledged() async throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        store.shouldFailSaving = true
        let original = auth.session.snapshot
        let request = try showConfirmation()
        logout.confirm(request)
        await logout.perform(request, using: auth)
        #expect(auth.session.snapshot == original)
        #expect(logout.errorMessage != nil)
        #expect(logout.pending == nil)
        #expect(store.saveAttempts == 1)
        #expect(await api.requestCount == 0)

        logout.errorMessage = nil
        _ = try showConfirmation()
        #expect(logout.showConfirmation)
        #expect(store.saveAttempts == 1)
    }

    @Test(arguments: [false, true])
    func confirmsOnceAndKeepsLocalLogoutWhenRevocationFinishes(offline: Bool) async throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        let request = try showConfirmation()
        logout.confirm(request)
        logout.confirm(request)
        logout.requestConfirmation(sessionID: auth.session.snapshot.id)
        #expect(!logout.showConfirmation)
        let task = Task { await logout.perform(request, using: auth) }
        await api.waitForRequests(1)
        logout.sessionChanged(signedIn: auth.isAuthenticated)
        #expect(!auth.isAuthenticated)
        #expect(logout.pending == request)
        #expect(store.accounts.map(\.id) == ["second", "third"])
        if offline {
            await api.fail(at: 0, with: URLError(.notConnectedToInternet))
        } else {
            await api.respond(to: 0, json: "{}")
        }
        await task.value
        #expect(logout.pending == nil)
        #expect(logout.errorMessage == nil)
        #expect(!auth.isAuthenticated)
        #expect(store.saveAttempts == 1)
        #expect(await api.requestCount == 1)
    }

    @Test
    func lateRevocationCannotClearAnotherSessionsConfirmation() async throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        let request = try showConfirmation()
        logout.confirm(request)
        let task = Task { await logout.perform(request, using: auth) }
        await api.waitForRequests(1)
        auth.switchAccount(to: "second")
        logout.sessionChanged(signedIn: true)
        let current = try showConfirmation()
        await api.fail(at: 0, with: URLError(.timedOut))
        await task.value
        #expect(logout.confirmation == current)
        #expect(logout.errorMessage == nil)
        #expect(auth.currentAccount?.id == "second")
        #expect(store.saveAttempts == 1)
        #expect(await api.requestCount == 1)
    }

    private func showConfirmation() throws -> SettingsLogout.Request {
        logout.requestConfirmation(sessionID: auth.session.snapshot.id)
        return try #require(logout.confirmation)
    }
}
