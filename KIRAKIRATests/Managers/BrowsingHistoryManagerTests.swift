import Testing

@testable import KIRAKIRA

@Suite
@MainActor
struct BrowsingHistoryManagerTests {
    @Test
    func testLateResponseDoesNotPublishPreviousAccountsHistory() async {
        let api = ControlledHistoryAPI()
        let session = AuthSession(credentials: account("A"))
        let manager = BrowsingHistoryManager(apiService: api, session: session)
        let firstLoad = Task { await manager.fetch() }
        _ = await api.waitForRequest(at: 0)

        session.activate(account("B"))
        #expect(manager.state == .idle)
        #expect(manager.items.isEmpty)

        let secondLoad = Task { await manager.fetch() }
        let secondRequest = await api.waitForRequest(at: 1)
        #expect(secondRequest.credentials?.uuid == "B")
        await api.completeHistory(at: 1, videoID: 2, anchor: 20)
        await secondLoad.value

        await api.completeHistory(at: 0, videoID: 1, anchor: 10)
        await firstLoad.value
        #expect(manager.items.map(\.videoId) == [2])
    }

    @Test
    func testOldSessionRecordDoesNotIssueRequestAfterReturningToSameAccount() async {
        let api = ControlledHistoryAPI()
        let session = AuthSession(credentials: account("A"))
        let manager = BrowsingHistoryManager(apiService: api, session: session)
        let oldSession = session.snapshot

        session.activate(account("B"))
        session.activate(account("A"))
        #expect(session.snapshot.id != oldSession.id)
        await manager.record(videoID: 1, position: 30, session: oldSession)

        let count = await api.requestCount
        #expect(count == 0)
    }

    @Test
    func testInflightRecordDoesNotUpdateNewAccountsCache() async {
        let api = ControlledHistoryAPI()
        let session = AuthSession(credentials: account("A"))
        let manager = BrowsingHistoryManager(apiService: api, session: session)
        let origin = session.snapshot
        let recording = Task { await manager.record(videoID: 1, position: 90, session: origin) }
        let recordRequest = await api.waitForRequest(at: 0)
        #expect(recordRequest.isRecord)
        #expect(recordRequest.credentials?.uuid == "A")

        session.activate(account("B"))
        let load = Task { await manager.fetch() }
        _ = await api.waitForRequest(at: 1)
        await api.completeHistory(at: 1, videoID: 1, anchor: 15)
        await load.value

        await api.completeRecord(at: 0)
        await recording.value
        #expect(manager.items.first?.anchor == "15")
    }

    @Test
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
        #expect(manager.items.map(\.videoId) == [2])
        #expect(manager.state.errorMessage == nil)
    }

    @Test
    func testLateResponseDoesNotPublishAfterReturningToSameAccount() async {
        let api = ControlledHistoryAPI()
        let session = AuthSession(credentials: account("A"))
        let manager = BrowsingHistoryManager(apiService: api, session: session)
        let originID = session.snapshot.id
        let load = Task { await manager.fetch() }
        _ = await api.waitForRequest(at: 0)

        session.activate(account("B"))
        session.activate(account("A"))
        #expect(session.snapshot.id != originID)
        await api.completeHistory(at: 0, videoID: 1, anchor: 10)
        await load.value

        #expect(manager.state == .idle)
        #expect(manager.items.isEmpty)
    }

    @Test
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
        #expect(count == 1)
        #expect(manager.items.map(\.videoId) == [1])
    }

    private func account(_ id: String) -> Credentials {
        Credentials(email: "\(id)@example.com", token: "token-\(id)", uid: id == "A" ? 1 : 2, uuid: id)
    }
}
