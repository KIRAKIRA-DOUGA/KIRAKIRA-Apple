import Foundation
import Security

@MainActor
final class KeychainCredentialStore: CredentialStoreProtocol {
    private let service: String
    private let accountsKey = "userAccounts-v2"
    private let legacyAccountKey = "userToken"

    init(service: String = "moe.kirakira") {
        self.service = service
    }

    func loadAccounts() throws -> [UserAccount] {
        guard let data = try read(account: accountsKey) else { return [] }
        return try JSONDecoder().decode([UserAccount].self, from: data)
    }

    func loadLegacyAccount() throws -> UserAccount? {
        guard let data = try read(account: legacyAccountKey) else { return nil }
        return try JSONDecoder().decode(UserAccount.self, from: data)
    }

    func saveAccounts(_ accounts: [UserAccount]) throws {
        let data = try JSONEncoder().encode(accounts)
        let query = query(account: accountsKey)
        let attributes = [kSecValueData: data] as CFDictionary
        let status = SecItemUpdate(query as CFDictionary, attributes)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            let addStatus = SecItemAdd(item as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw CredentialStoreError.keychain(addStatus) }
        } else if status != errSecSuccess {
            throw CredentialStoreError.keychain(status)
        }
    }

    func deleteLegacyAccount() throws {
        let status = SecItemDelete(query(account: legacyAccountKey) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw CredentialStoreError.keychain(status)
        }
    }

    private func query(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    private func read(account: String) throws -> Data? {
        var query = query(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status != errSecItemNotFound else { return nil }
        guard status == errSecSuccess else { throw CredentialStoreError.keychain(status) }
        guard let data = result as? Data else { throw CredentialStoreError.invalidData }
        return data
    }
}
