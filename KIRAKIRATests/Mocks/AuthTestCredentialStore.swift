import Foundation

@testable import KIRAKIRA

@MainActor
final class AuthTestCredentialStore: CredentialStoreProtocol {
    var accounts: [UserAccount]
    var legacyAccount: UserAccount?
    var shouldFailSaving = false
    var shouldFailLoading = false
    var shouldFailDeletingLegacy = false
    private(set) var saveAttempts = 0
    private(set) var didDeleteLegacyAccount = false

    init(accounts: [UserAccount] = [], legacyAccount: UserAccount? = nil) {
        self.accounts = accounts
        self.legacyAccount = legacyAccount
    }

    func loadAccounts() throws -> [UserAccount] {
        if shouldFailLoading { throw CredentialStoreError.keychain(-1) }
        return accounts
    }
    func loadLegacyAccount() throws -> UserAccount? { legacyAccount }

    func saveAccounts(_ accounts: [UserAccount]) throws {
        saveAttempts += 1
        if shouldFailSaving { throw CredentialStoreError.keychain(-1) }
        self.accounts = accounts
    }

    func deleteLegacyAccount() throws {
        if shouldFailDeletingLegacy { throw CredentialStoreError.keychain(-1) }
        didDeleteLegacyAccount = true
        legacyAccount = nil
    }
}
