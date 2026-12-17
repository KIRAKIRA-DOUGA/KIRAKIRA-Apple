import Foundation
@testable import KIRAKIRA

@MainActor
final class MockPrivacySession: PrivacySessionProviding {
    var sessionID = UUID()
    var credentials: Credentials? = PrivacyTestSupport.credentials()

    func transition(to credentials: Credentials?) {
        self.credentials = credentials
        sessionID = UUID()
    }
}
