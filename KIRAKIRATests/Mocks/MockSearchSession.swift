import Foundation
@testable import KIRAKIRA

@MainActor
final class MockSearchSession: SearchSessionProviding {
    var sessionID = UUID()
    var searchHistoryOwner: String

    init(owner: String = "search-fixture") {
        self.searchHistoryOwner = owner
    }

    func transition(to owner: String) {
        searchHistoryOwner = owner
        sessionID = UUID()
    }
}
