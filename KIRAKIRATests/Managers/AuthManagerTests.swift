import Foundation
import Testing

@testable import KIRAKIRA

@Suite
@MainActor
struct AuthManagerTests {
    @Test
    func testFailedLoginPersistencePreservesExistingAccountAndSession() async {
        let original = account(token: "old-token")
        let store = AuthTestCredentialStore(accounts: [original])
        store.shouldFailSaving = true
        let api = AuthTestAPIService()
        let defaults = isolatedDefaults()
        let manager = AuthManager(apiService: api, credentialStore: store, defaults: defaults)
        let originalSession = manager.session.snapshot

        let login = Task { await manager.login(email: original.credentials.email, password: "password") }
        await api.waitForRequests(1)
        await api.respond(to: 0, json: loginResponse)
        let didLogin = await login.value

        #expect(!(didLogin))
        #expect(manager.accounts == [original])
        #expect(store.accounts == [original])
        #expect(manager.session.snapshot == originalSession)
        #expect(manager.errorMessage != nil)
    }

    @Test
    func testCancellationDuringProfileRefreshDoesNotUndoCommittedLogin() async {
        let store = AuthTestCredentialStore()
        let api = AuthTestAPIService()
        let manager = AuthManager(apiService: api, credentialStore: store, defaults: isolatedDefaults())

        let login = Task { await manager.login(email: "user@example.com", password: "password") }
        await api.waitForRequests(1)
        await api.respond(to: 0, json: loginResponse)
        await api.waitForRequests(2)
        login.cancel()
        await api.respond(to: 1, json: newProfileResponse)
        let didLogin = await login.value

        #expect(didLogin)
        #expect(manager.isAuthenticated)
        #expect(manager.credentials?.token == "new-token")
        #expect(store.accounts.first?.credentials.token == "new-token")
        #expect(manager.errorMessage == nil)
    }

    @Test
    func testFailedInitialReadCannotOverwritePersistedAccounts() async {
        let original = account(token: "old-token")
        let store = AuthTestCredentialStore(accounts: [original])
        store.shouldFailLoading = true
        let api = AuthTestAPIService()
        let manager = AuthManager(apiService: api, credentialStore: store, defaults: isolatedDefaults())
        let originalSession = manager.session.snapshot

        let login = Task { await manager.login(email: original.credentials.email, password: "password") }
        await api.waitForRequests(1)
        await api.respond(to: 0, json: loginResponse)
        let didLogin = await login.value

        #expect(!(didLogin))
        #expect(store.accounts == [original])
        #expect(store.saveAttempts == 0)
        #expect(manager.session.snapshot == originalSession)
        #expect(manager.errorMessage != nil)
    }

    @Test
    func testFailedMigrationCanRecoverBeforeLaterMutation() {
        let original = account(token: "old-token")
        let store = AuthTestCredentialStore(legacyAccount: original)
        store.shouldFailSaving = true
        let manager = AuthManager(
            apiService: AuthTestAPIService(), credentialStore: store, defaults: isolatedDefaults())

        store.shouldFailSaving = false
        manager.removeAccounts(at: [])

        #expect(manager.accounts == [original])
        #expect(store.accounts == [original])
        #expect(store.didDeleteLegacyAccount)
    }

    @Test
    func testFailedLegacyMigrationPreservesLegacyItem() {
        let original = account(token: "old-token")
        let store = AuthTestCredentialStore(legacyAccount: original)
        store.shouldFailSaving = true
        let manager = AuthManager(
            apiService: AuthTestAPIService(), credentialStore: store, defaults: isolatedDefaults())

        #expect(!(store.didDeleteLegacyAccount))
        #expect(store.legacyAccount == original)
        #expect(store.accounts.isEmpty)
        #expect(manager.accounts.isEmpty)
        #expect(manager.credentials == nil)
        #expect(manager.errorMessage != nil)
    }

    @Test
    func testPendingLegacyCleanupBlocksRemovalUntilCleanupSucceeds() {
        let original = account(token: "old-token")
        let store = AuthTestCredentialStore(legacyAccount: original)
        store.shouldFailDeletingLegacy = true
        let manager = AuthManager(
            apiService: AuthTestAPIService(), credentialStore: store, defaults: isolatedDefaults())
        let originalSession = manager.session.snapshot

        manager.removeAccounts(at: IndexSet(integer: 0))

        #expect(manager.accounts == [original])
        #expect(store.accounts == [original])
        #expect(store.legacyAccount == original)
        #expect(manager.session.snapshot == originalSession)
        #expect(manager.errorMessage != nil)

        store.shouldFailDeletingLegacy = false
        manager.removeAccounts(at: IndexSet(integer: 0))

        #expect(manager.accounts.isEmpty)
        #expect(store.accounts.isEmpty)
        #expect(store.legacyAccount == nil)
        #expect(manager.credentials == nil)
    }

    @Test
    func testRestartRetainsCleanupRequirementBeforeRemovingMigratedAccount() {
        let original = account(token: "old-token")
        let store = AuthTestCredentialStore(accounts: [original], legacyAccount: original)
        store.shouldFailDeletingLegacy = true
        let manager = AuthManager(
            apiService: AuthTestAPIService(), credentialStore: store, defaults: isolatedDefaults())

        manager.removeAccounts(at: IndexSet(integer: 0))

        #expect(manager.accounts == [original])
        #expect(store.accounts == [original])
        #expect(store.legacyAccount == original)
        #expect(store.saveAttempts == 0)
        #expect(manager.errorMessage != nil)
    }

    @Test
    func testRefreshCannotRestoreRemovedAccount() async {
        let original = account(token: "old-token")
        let store = AuthTestCredentialStore(accounts: [original])
        let api = AuthTestAPIService()
        let manager = AuthManager(apiService: api, credentialStore: store, defaults: isolatedDefaults())

        let refresh = Task { await manager.refreshAccountProfiles() }
        await api.waitForRequests(1)
        manager.removeAccounts(at: IndexSet(integer: 0))
        await api.respond(to: 0, json: oldProfileResponse)
        await refresh.value

        #expect(manager.accounts.isEmpty)
        #expect(store.accounts.isEmpty)
        #expect(manager.credentials == nil)
    }

    @Test
    func testRefreshCannotReplaceNewLoginTokenOrProfile() async {
        let original = account(token: "old-token")
        let store = AuthTestCredentialStore(accounts: [original])
        let api = AuthTestAPIService()
        let manager = AuthManager(apiService: api, credentialStore: store, defaults: isolatedDefaults())

        let oldRefresh = Task { await manager.refreshAccountProfiles() }
        await api.waitForRequests(1)
        let login = Task { await manager.login(email: original.credentials.email, password: "password") }
        await api.waitForRequests(2)
        await api.respond(to: 1, json: loginResponse)
        await api.waitForRequests(3)
        await api.respond(to: 2, json: newProfileResponse)
        await api.waitForRequests(4)
        await api.respond(to: 3, json: statsResponse)
        let didLogin = await login.value
        let newSessionID = manager.session.snapshot.id

        await api.respond(to: 0, json: oldProfileResponse)
        await oldRefresh.value

        #expect(didLogin)
        #expect(manager.credentials?.token == "new-token")
        #expect(manager.currentAccount?.username == "new-profile")
        #expect(manager.session.snapshot.id == newSessionID)
        #expect(store.accounts.first?.credentials.token == "new-token")
        #expect(store.accounts.first?.username == "new-profile")
    }

    @Test
    func testRefreshCannotPublishAfterSwitchingAwayAndBackToSameToken() async {
        let original = account(token: "old-token")
        let other = UserAccount(
            credentials: Credentials(email: "other@example.com", token: "other-token", uid: 2, uuid: "account-2"))
        let store = AuthTestCredentialStore(accounts: [original, other])
        let api = AuthTestAPIService()
        let manager = AuthManager(apiService: api, credentialStore: store, defaults: isolatedDefaults())

        let refresh = Task { await manager.refreshAccountProfiles() }
        await api.waitForRequests(1)
        manager.switchAccount(to: other.id)
        manager.switchAccount(to: original.id)
        await api.respond(to: 0, json: oldProfileResponse)
        await refresh.value

        #expect(manager.currentAccount == original)
        #expect(store.accounts == [original, other])
        #expect(store.saveAttempts == 0)
    }

    @Test
    func testBootstrapHintUpdatePreservesSessionIdentityAndRejectsDifferentToken() {
        let original = account(token: "old-token")
        let session = AuthSession(credentials: original.credentials, bootstrapHint: "initial-hint")
        let originalID = session.snapshot.id

        session.updateCredentials(original.credentials, bootstrapHint: "updated-hint")
        #expect(session.snapshot.id == originalID)
        #expect(session.snapshot.bootstrapHint == "updated-hint")
        session.updateCredentials(account(token: "different-token").credentials, bootstrapHint: "wrong-hint")
        #expect(session.credentials?.token == "old-token")
        #expect(session.snapshot.bootstrapHint == "updated-hint")
    }

    private func account(token: String) -> UserAccount {
        UserAccount(credentials: Credentials(email: "user@example.com", token: token, uid: 1, uuid: "account-1"))
    }

    private func isolatedDefaults() -> UserDefaults {
        UserDefaults(suiteName: "AuthManagerTests.\(UUID().uuidString)")!
    }

    private var loginResponse: String {
        #"{"success":true,"token":"new-token","uid":1,"UUID":"account-1","email":"user@example.com"}"#
    }

    private var oldProfileResponse: String {
        #"{"success":true,"result":{"username":"old-profile"}}"#
    }

    private var newProfileResponse: String {
        #"{"success":true,"result":{"username":"new-profile"}}"#
    }

    private var statsResponse: String {
        #"{"success":true,"followingCount":3,"followerCount":4}"#
    }
}
