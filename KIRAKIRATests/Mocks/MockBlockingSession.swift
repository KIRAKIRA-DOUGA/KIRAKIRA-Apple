import Foundation
@testable import KIRAKIRA

@MainActor
final class MockBlockingSession: BlockingSessionProviding {
    var sessionID = UUID()
    var credentials: Credentials? = BlockingTestSupport.credentials

    func transition(to credentials: Credentials?) {
        self.credentials = credentials
        sessionID = UUID()
    }
}
