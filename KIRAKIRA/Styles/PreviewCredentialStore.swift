import Foundation

@MainActor
final class PreviewCredentialStore: CredentialStoreProtocol {
    private var accounts: [UserAccount] = []

    func loadAccounts() throws -> [UserAccount] { accounts }
    func loadLegacyAccount() throws -> UserAccount? { nil }
    func saveAccounts(_ accounts: [UserAccount]) throws { self.accounts = accounts }
    func deleteLegacyAccount() throws {}
}
