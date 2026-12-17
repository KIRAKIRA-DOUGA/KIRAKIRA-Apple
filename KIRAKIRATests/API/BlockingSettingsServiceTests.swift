import Foundation
import Testing
@testable import KIRAKIRA

@Suite
@MainActor
struct BlockingSettingsServiceTests {
    @Test
    func endpointsKeepFivePathsAndMethodsAndEncodeQuery() throws {
        let baseURL = "https://rosales.kirakira.moe"
        let components = ["user", "hideuser", "tag", "keyword", "regex"]
        for (category, component) in zip(BlockingRuleCategory.allCases, components) {
            let target = category.isUser || category == .tag ? "42" : "rule"
            let body = BlockingChangeRequestDTO(category: category, target: target)
            let add = try Endpoint.addBlockingRule(category: category, body: body).makeURLRequest(baseURL: baseURL)
            #expect(add.url?.path == "/block/\(component)")
            #expect(add.httpMethod == "POST")

            let remove = try Endpoint.removeBlockingRule(category: category, body: body).makeURLRequest(baseURL: baseURL)
            #expect(remove.url?.path == "/block/delete/\(component)")
            #expect(remove.httpMethod == "DELETE")

            let list = try Endpoint.getBlockingRules(category: category, page: 0, pageSize: 20)
                .makeURLRequest(baseURL: baseURL)
            let listURL = try #require(list.url)
            let listParsed = try #require(URLComponents(url: listURL, resolvingAgainstBaseURL: false))
            let listParams = Dictionary(uniqueKeysWithValues: (listParsed.queryItems ?? []).map { ($0.name, $0.value) })
            #expect(listURL.path == "/block/list")
            #expect(listParams == ["type": category.rawValue, "page": "0", "pageSize": "20"])
            #expect(list.httpMethod == "GET")
        }

        let query = "a&b=#?+ 中文/%"
        let request = try Endpoint.searchVideoTags(query: query).makeURLRequest(baseURL: baseURL)
        let url = try #require(request.url)
        let parsed = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(parsed.path == "/video/tag/search")
        #expect(parsed.queryItems == [URLQueryItem(name: "tagName", value: query)])
        #expect(url.absoluteString.contains("%2B"))
        #expect(parsed.fragment == nil)
        #expect(request.httpMethod == "GET")

        let blockRequest = try Endpoint.blockUser(BlockUserRequestDTO(blockUid: 1)).makeURLRequest(baseURL: baseURL)
        let showRequest = try Endpoint.showUser(HideUserRequestDTO(hideUid: 1)).makeURLRequest(baseURL: baseURL)
        #expect(blockRequest.url?.path == "/block/user")
        #expect(showRequest.url?.path == "/block/delete/hideuser")
    }

    @Test
    func confirmedChangesNeverReadAndPreserveExactRemovalTarget() async throws {
        let transport = MockBlockingTransport()
        transport.mutationResponse = try BlockingTestSupport.decode(["success": true])
        let service = BlockingSettingsService(transport: transport)
        for category in BlockingRuleCategory.allCases {
            for removing in [false, true] {
                let target = category.isUser || category == .tag ? "42" : " rule "
                let result = try await service.change(category: category, target: target, removing: removing, credentials: BlockingTestSupport.credentials)
                #expect(result == .confirmed)
                #expect(transport.writes.last == .init(category: category, target: target, removing: removing))
            }
        }
        #expect(transport.writes.count == 10)
        #expect(transport.loads == 0)
        #expect(transport.lookups == 0)
        #expect(transport.searches == 0)
    }

    @Test
    func timeoutMalformedResponseAndServerErrorAreUnconfirmedWithoutRead() async throws {
        for error in [URLError(.timedOut), BlockingSettingsError.invalidResponse, APIError.httpError(statusCode: 500)] as [Error] {
            let transport = MockBlockingTransport()
            transport.error = error
            let result = try await BlockingSettingsService(transport: transport).change(category: .keyword, target: "word", removing: false, credentials: BlockingTestSupport.credentials)
            #expect(result == .unconfirmed)
            #expect(transport.writes.count == 1)
            #expect(transport.loads == 0)
        }
        let transport = MockBlockingTransport()
        transport.error = APIError.decodingError(NSError(domain: "fixture", code: 1))
        let result = try await BlockingSettingsService(transport: transport).change(category: .regex, target: ".*", removing: false, credentials: BlockingTestSupport.credentials)
        #expect(result == .unconfirmed)
    }

    @Test
    func rejectedUnsafeRegexAndHTTP200AuthenticationAreDistinct() async throws {
        let cases: [([String: Any], BlockingSettingsError)] = [
            (["success": false, "message": "添加正则表达式失败，正则表达式已存在"], .rejected),
            (["success": false, "unsafeRegex": true], .unsafeRegex),
            (["success": false, "message": "添加正则表达式失败，用户 Token 不合法"], .unauthorized),
            (["success": false, "message": "获取黑名单失败，用户未登录"], .unauthorized)
        ]
        for (object, expected) in cases {
            let transport = MockBlockingTransport()
            transport.mutationResponse = try BlockingTestSupport.decode(object)
            let error = await #expect(throws: BlockingSettingsError.self) {
                _ = try await BlockingSettingsService(transport: transport).change(category: .regex, target: ".*", removing: false, credentials: BlockingTestSupport.credentials)
            }
            #expect(error == expected)
            #expect(transport.writes.count == 1)
            #expect(transport.loads == 0)
        }
    }

    @Test
    func definiteRejectionAndCancellationPropagate() async {
        for error in [APIError.httpError(statusCode: 400), URLError(.notConnectedToInternet), CancellationError(), URLError(.cancelled)] as [Error] {
            let transport = MockBlockingTransport()
            transport.error = error
            do {
                _ = try await BlockingSettingsService(transport: transport).change(category: .tag, target: "42", removing: false, credentials: BlockingTestSupport.credentials)
                Issue.record("Expected error")
            } catch is CancellationError {
                #expect(error is CancellationError || (error as? URLError)?.code == .cancelled)
            } catch {
                #expect(!(error is CancellationError))
            }
            #expect(transport.writes.count == 1)
            #expect(transport.loads == 0)
        }
    }

    @Test
    func alreadyCancelledTaskNeverSendsQueuedWrite() async {
        let transport = MockBlockingTransport()
        let service = BlockingSettingsService(transport: transport)
        let task = Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                _ = try await service.change(category: .keyword, target: "word", removing: false, credentials: BlockingTestSupport.credentials)
                return false
            } catch is CancellationError {
                return true
            } catch {
                return false
            }
        }
        let cancelled = await task.value
        #expect(cancelled)
        #expect(transport.writes.isEmpty)
        #expect(transport.loads == 0)
    }

    @Test
    func invalidTargetsNeverReachTransport() async {
        let transport = MockBlockingTransport()
        let service = BlockingSettingsService(transport: transport)
        let inputs: [(BlockingRuleCategory, String)] = [(.block, "1"), (.block, "uuid"), (.hide, "0"), (.tag, "-1"),
            (.tag, "9007199254740992"), (.keyword, ""), (.regex, String(repeating: "😀", count: 16))]
        for (category, target) in inputs {
            let error = await #expect(throws: BlockingSettingsError.self) {
                _ = try await service.change(category: category, target: target, removing: false, credentials: BlockingTestSupport.credentials)
            }
            #expect(error == .invalidInput)
        }
        for uid in [0, -1, 9_007_199_254_740_992] {
            let error = await #expect(throws: BlockingSettingsError.self) {
                _ = try await service.lookupUser(uid: uid, credentials: BlockingTestSupport.credentials)
            }
            #expect(error == .invalidInput)
        }
        #expect(transport.writes.isEmpty)
        #expect(transport.lookups == 0)
    }

    @Test
    func lookupRequiresActualProfileOrExplicitBlockedFlag() async throws {
        let transport = MockBlockingTransport()
        let service = BlockingSettingsService(transport: transport)
        for object in [["success": false], ["success": true], ["success": true, "isBlocked": false],
                       ["success": true, "result": [String: Any]()]] as [[String: Any]] {
            transport.userResponse = try BlockingTestSupport.decode(object)
            await #expect(throws: BlockingSettingsError.self) {
                _ = try await service.lookupUser(uid: 42, credentials: BlockingTestSupport.credentials)
            }
        }
        transport.userResponse = try BlockingTestSupport.decode(["success": true, "result": ["userNickname": "Fixture"]])
        let user = try await service.lookupUser(uid: 42, credentials: BlockingTestSupport.credentials)
        #expect(user.uid == 42)
        #expect(user.displayName == "Fixture")
        transport.userResponse = try BlockingTestSupport.decode(["success": true, "isBlocked": true])
        let blockedUser = try await service.lookupUser(uid: 42, credentials: BlockingTestSupport.credentials)
        #expect(blockedUser.displayName == "UID 42")
        transport.userResponse = try BlockingTestSupport.decode(["success": true, "result": ["uid": 43]])
        let error = await #expect(throws: BlockingSettingsError.self) {
            _ = try await service.lookupUser(uid: 42, credentials: BlockingTestSupport.credentials)
        }
        #expect(error == .invalidResponse)
    }

    @Test
    func listAndSearchUseOneReadAndDeduplicate() async throws {
        let transport = MockBlockingTransport()
        transport.listResponse = try BlockingTestSupport.list(count: nil)
        let service = BlockingSettingsService(transport: transport)
        let page = try await service.load(category: .block, page: 0, pageSize: 20, credentials: BlockingTestSupport.credentials)
        #expect(page.total == 0)
        #expect(transport.loads == 1)
        #expect(transport.lastPage == 0)
        #expect(transport.lastPageSize == 20)
        let tag: [String: Any] = [
            "tagId": 42,
            "tagNameList": [["lang": "zhs", "tagName": [["name": "标签", "isDefault": true]]]],
        ]
        transport.tagResponse = try BlockingTestSupport.decode(["success": true, "result": [tag, tag]])
        let tags = try await service.searchTags(query: "a&b+中文", credentials: BlockingTestSupport.credentials)
        #expect(tags.map(\.tagId) == [42])
        #expect(tags.first?.displayName(locale: Locale(identifier: "zh-Hans")) == "标签")
        #expect(transport.searches == 1)
        #expect(transport.writes.isEmpty)
    }

    @Test
    func readAuthenticationFailureIsNotPendingWrite() async throws {
        let transport = MockBlockingTransport()
        transport.listResponse = try BlockingTestSupport.decode(["success": false, "message": "获取黑名单失败，用户 Token 不合法"])
        let error = await #expect(throws: BlockingSettingsError.self) {
            _ = try await BlockingSettingsService(transport: transport).load(category: .block, page: 1, pageSize: 20, credentials: BlockingTestSupport.credentials)
        }
        if let error {
            #expect(BlockingSettingsError.isUnauthorized(error))
        }
        #expect(transport.loads == 1)
        #expect(transport.writes.isEmpty)
    }
}
