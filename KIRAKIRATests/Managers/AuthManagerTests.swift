import XCTest

@testable import KIRAKIRA

@MainActor
final class AuthManagerTests: XCTestCase {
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

        XCTAssertFalse(didLogin)
        XCTAssertEqual(manager.accounts, [original])
        XCTAssertEqual(store.accounts, [original])
        XCTAssertEqual(manager.session.snapshot, originalSession)
        XCTAssertNotNil(manager.errorMessage)
    }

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

        XCTAssertTrue(didLogin)
        XCTAssertTrue(manager.isAuthenticated)
        XCTAssertEqual(manager.credentials?.token, "new-token")
        XCTAssertEqual(store.accounts.first?.credentials.token, "new-token")
        XCTAssertNil(manager.errorMessage)
    }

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

        XCTAssertFalse(didLogin)
        XCTAssertEqual(store.accounts, [original])
        XCTAssertEqual(store.saveAttempts, 0)
        XCTAssertEqual(manager.session.snapshot, originalSession)
        XCTAssertNotNil(manager.errorMessage)
    }

    func testFailedMigrationCanRecoverBeforeLaterMutation() {
        let original = account(token: "old-token")
        let store = AuthTestCredentialStore(legacyAccount: original)
        store.shouldFailSaving = true
        let manager = AuthManager(
            apiService: AuthTestAPIService(), credentialStore: store, defaults: isolatedDefaults())

        store.shouldFailSaving = false
        manager.removeAccounts(at: [])

        XCTAssertEqual(manager.accounts, [original])
        XCTAssertEqual(store.accounts, [original])
        XCTAssertTrue(store.didDeleteLegacyAccount)
    }

    func testFailedLegacyMigrationPreservesLegacyItem() {
        let original = account(token: "old-token")
        let store = AuthTestCredentialStore(legacyAccount: original)
        store.shouldFailSaving = true
        let manager = AuthManager(
            apiService: AuthTestAPIService(), credentialStore: store, defaults: isolatedDefaults())

        XCTAssertFalse(store.didDeleteLegacyAccount)
        XCTAssertEqual(store.legacyAccount, original)
        XCTAssertTrue(store.accounts.isEmpty)
        XCTAssertTrue(manager.accounts.isEmpty)
        XCTAssertNil(manager.credentials)
        XCTAssertNotNil(manager.errorMessage)
    }

    func testPendingLegacyCleanupBlocksRemovalUntilCleanupSucceeds() {
        let original = account(token: "old-token")
        let store = AuthTestCredentialStore(legacyAccount: original)
        store.shouldFailDeletingLegacy = true
        let manager = AuthManager(
            apiService: AuthTestAPIService(), credentialStore: store, defaults: isolatedDefaults())
        let originalSession = manager.session.snapshot

        manager.removeAccounts(at: IndexSet(integer: 0))

        XCTAssertEqual(manager.accounts, [original])
        XCTAssertEqual(store.accounts, [original])
        XCTAssertEqual(store.legacyAccount, original)
        XCTAssertEqual(manager.session.snapshot, originalSession)
        XCTAssertNotNil(manager.errorMessage)

        store.shouldFailDeletingLegacy = false
        manager.removeAccounts(at: IndexSet(integer: 0))

        XCTAssertTrue(manager.accounts.isEmpty)
        XCTAssertTrue(store.accounts.isEmpty)
        XCTAssertNil(store.legacyAccount)
        XCTAssertNil(manager.credentials)
    }

    func testRestartRetainsCleanupRequirementBeforeRemovingMigratedAccount() {
        let original = account(token: "old-token")
        let store = AuthTestCredentialStore(accounts: [original], legacyAccount: original)
        store.shouldFailDeletingLegacy = true
        let manager = AuthManager(
            apiService: AuthTestAPIService(), credentialStore: store, defaults: isolatedDefaults())

        manager.removeAccounts(at: IndexSet(integer: 0))

        XCTAssertEqual(manager.accounts, [original])
        XCTAssertEqual(store.accounts, [original])
        XCTAssertEqual(store.legacyAccount, original)
        XCTAssertEqual(store.saveAttempts, 0)
        XCTAssertNotNil(manager.errorMessage)
    }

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

        XCTAssertTrue(manager.accounts.isEmpty)
        XCTAssertTrue(store.accounts.isEmpty)
        XCTAssertNil(manager.credentials)
    }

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

        XCTAssertTrue(didLogin)
        XCTAssertEqual(manager.credentials?.token, "new-token")
        XCTAssertEqual(manager.currentAccount?.username, "new-profile")
        XCTAssertEqual(manager.session.snapshot.id, newSessionID)
        XCTAssertEqual(store.accounts.first?.credentials.token, "new-token")
        XCTAssertEqual(store.accounts.first?.username, "new-profile")
    }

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

        XCTAssertEqual(manager.currentAccount, original)
        XCTAssertEqual(store.accounts, [original, other])
        XCTAssertEqual(store.saveAttempts, 0)
    }

    func testBootstrapHintUpdatePreservesSessionIdentityAndRejectsDifferentToken() {
        let original = account(token: "old-token")
        let session = AuthSession(credentials: original.credentials, bootstrapHint: "initial-hint")
        let originalID = session.snapshot.id

        session.updateCredentials(original.credentials, bootstrapHint: "updated-hint")
        XCTAssertEqual(session.snapshot.id, originalID)
        XCTAssertEqual(session.snapshot.bootstrapHint, "updated-hint")
        session.updateCredentials(account(token: "different-token").credentials, bootstrapHint: "wrong-hint")
        XCTAssertEqual(session.credentials?.token, "old-token")
        XCTAssertEqual(session.snapshot.bootstrapHint, "updated-hint")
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
