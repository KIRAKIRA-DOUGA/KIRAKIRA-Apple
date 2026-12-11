import Foundation
import Security

nonisolated enum CredentialStoreError: LocalizedError {
    case keychain(OSStatus)
    case invalidData

    var errorDescription: String? {
        switch self {
        case .keychain(let status):
            SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error (\(status))"
        case .invalidData:
            CocoaError(.coderReadCorrupt).localizedDescription
        }
    }
}
