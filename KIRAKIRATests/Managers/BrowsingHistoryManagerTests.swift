import XCTest

@testable import KIRAKIRA

@MainActor
final class BrowsingHistoryManagerTests: XCTestCase {
    func testLateResponseDoesNotPublishPreviousAccountsHistory() async {
        let api = ControlledHistoryAPI()
        let session = AuthSession(credentials: account("A"))
        let manager = BrowsingHistoryManager(apiService: api, session: session)
        let firstLoad = Task { await manager.fetch() }
        _ = await api.waitForRequest(at: 0)

        session.activate(account("B"))
        XCTAssertEqual(manager.state, .idle)
        XCTAssertTrue(manager.items.isEmpty)

        let secondLoad = Task { await manager.fetch() }
        let secondRequest = await api.waitForRequest(at: 1)
        XCTAssertEqual(secondRequest.credentials?.uuid, "B")
        await api.completeHistory(at: 1, videoID: 2, anchor: 20)
        await secondLoad.value

        await api.completeHistory(at: 0, videoID: 1, anchor: 10)
        await firstLoad.value
        XCTAssertEqual(manager.items.map(\.videoId), [2])
    }

    func testOldSessionRecordDoesNotIssueRequestAfterReturningToSameAccount() async {
        let api = ControlledHistoryAPI()
        let session = AuthSession(credentials: account("A"))
        let manager = BrowsingHistoryManager(apiService: api, session: session)
        let oldSession = session.snapshot

        session.activate(account("B"))
        session.activate(account("A"))
        XCTAssertNotEqual(session.snapshot.id, oldSession.id)
        await manager.record(videoID: 1, position: 30, session: oldSession)

        let count = await api.requestCount
        XCTAssertEqual(count, 0)
    }

    func testInflightRecordDoesNotUpdateNewAccountsCache() async {
        let api = ControlledHistoryAPI()
        let session = AuthSession(credentials: account("A"))
        let manager = BrowsingHistoryManager(apiService: api, session: session)
        let origin = session.snapshot
        let recording = Task { await manager.record(videoID: 1, position: 90, session: origin) }
        let recordRequest = await api.waitForRequest(at: 0)
        XCTAssertTrue(recordRequest.isRecord)
        XCTAssertEqual(recordRequest.credentials?.uuid, "A")

        session.activate(account("B"))
        let load = Task { await manager.fetch() }
        _ = await api.waitForRequest(at: 1)
        await api.completeHistory(at: 1, videoID: 1, anchor: 15)
        await load.value

        await api.completeRecord(at: 0)
        await recording.value
        XCTAssertEqual(manager.items.first?.anchor, "15")
    }

    func testLateFailureDoesNotClearNewSessionsHistory() async {
        let api = ControlledHistoryAPI()
        let session = AuthSession(credentials: account("A"))
        let manager = BrowsingHistoryManager(apiService: api, session: session)
        let firstLoad = Task { await manager.fetch() }
        _ = await api.waitForRequest(at: 0)

        session.activate(account("B"))
        let secondLoad = Task { await manager.fetch() }
        _ = await api.waitForRequest(at: 1)
        await api.completeHistory(at: 1, videoID: 2, anchor: 20)
        await secondLoad.value

        await api.fail(at: 0)
        await firstLoad.value
        XCTAssertEqual(manager.items.map(\.videoId), [2])
        XCTAssertNil(manager.state.errorMessage)
    }

    func testLateResponseDoesNotPublishAfterReturningToSameAccount() async {
        let api = ControlledHistoryAPI()
        let session = AuthSession(credentials: account("A"))
        let manager = BrowsingHistoryManager(apiService: api, session: session)
        let originID = session.snapshot.id
        let load = Task { await manager.fetch() }
        _ = await api.waitForRequest(at: 0)

        session.activate(account("B"))
        session.activate(account("A"))
        XCTAssertNotEqual(session.snapshot.id, originID)
        await api.completeHistory(at: 0, videoID: 1, anchor: 10)
        await load.value

        XCTAssertEqual(manager.state, .idle)
        XCTAssertTrue(manager.items.isEmpty)
    }

    func testCancellingCoalescedReaderDoesNotCancelOwnedRequest() async {
        let api = ControlledHistoryAPI()
        let session = AuthSession(credentials: account("A"))
        let manager = BrowsingHistoryManager(apiService: api, session: session)
        let owner = Task { await manager.fetch() }
        _ = await api.waitForRequest(at: 0)

        let (started, continuation) = AsyncStream<Void>.makeStream()
        let reader = Task { @MainActor in
            continuation.yield(())
            await manager.loadIfNeeded()
        }
        var iterator = started.makeAsyncIterator()
        _ = await iterator.next()
        reader.cancel()
        await api.completeHistory(at: 0, videoID: 1, anchor: 10)
        await owner.value
        await reader.value
        continuation.finish()

        let count = await api.requestCount
        XCTAssertEqual(count, 1)
        XCTAssertEqual(manager.items.map(\.videoId), [1])
    }

    private func account(_ id: String) -> Credentials {
        Credentials(email: "\(id)@example.com", token: "token-\(id)", uid: id == "A" ? 1 : 2, uuid: id)
    }
}
