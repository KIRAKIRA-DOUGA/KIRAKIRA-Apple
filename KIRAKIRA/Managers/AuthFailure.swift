import Foundation

enum AuthFailure: LocalizedError {
    case server(String?)

    var errorDescription: String? {
        switch self {
        case .server(let message): message ?? String(localized: .errorRequestFailed)
        }
    }
}
