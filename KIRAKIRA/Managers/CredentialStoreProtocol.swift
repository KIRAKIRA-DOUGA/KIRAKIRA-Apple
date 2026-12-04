import Foundation

@MainActor
protocol CredentialStoreProtocol {
    func loadAccounts() throws -> [UserAccount]
    func loadLegacyAccount() throws -> UserAccount?
    func saveAccounts(_ accounts: [UserAccount]) throws
    func deleteLegacyAccount() throws
}
