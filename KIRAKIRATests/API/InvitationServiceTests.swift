import Foundation
import Testing
@testable import KIRAKIRA

@Suite
@MainActor
struct InvitationServiceTests {
    @Test
    func endpointPathsMethodsAndEmptyCreationBody() async throws {
        let baseURL = "https://rosales.kirakira.moe"
        let listRequest = try Endpoint.getMyInvitationCode.makeURLRequest(baseURL: baseURL)
        let createRequest = try Endpoint.createInvitationCode.makeURLRequest(baseURL: baseURL)

        #expect(listRequest.url?.path == "/user/myInvitationCode")
        #expect(listRequest.httpMethod == "GET")
        #expect(createRequest.url?.path == "/user/createInvitationCode")
        #expect(createRequest.httpMethod == "POST")
        #expect(createRequest.httpBody.flatMap { String(data: $0, encoding: .utf8) } == "{}")
    }

    @Test
    func loadAndCreateUseExplicitCredentialSnapshot() async throws {
        let transport = MockInvitationTransport()
        let credentials = InvitationTestSupport.credentials(uuid: "fixture-explicit-snapshot")
        let service = InvitationService(transport: transport)
        let loaded = try await service.load(credentials: credentials)
        let created = try await service.create(credentials: credentials)
        #expect(loaded == [InvitationTestSupport.invitation()])
        #expect(created == .created(InvitationTestSupport.invitation()))
        #expect(transport.reads == [credentials])
        #expect(transport.creations == [credentials])
    }

    @Test
    func loadThrowsForMissingListWrongAccountAndBlankCode() async throws {
        for object: [String: Any] in [
            ["success": true],
            ["success": true, "invitationCodeResult": [InvitationTestSupport.payload(uid: 2)]],
            ["success": true, "invitationCodeResult": [InvitationTestSupport.payload(code: " \n")]],
        ] {
            let transport = MockInvitationTransport()
            transport.readHandler = { _ in try InvitationTestSupport.decode(object) }
            let error = await #expect(throws: InvitationError.self) {
                _ = try await InvitationService(transport: transport).load(credentials: InvitationTestSupport.credentials())
            }
            guard case .invalidResponse = error else {
                Issue.record("Expected invalid response")
                return
            }
        }
    }

    @Test
    func successfulCoolingDownDoesNotCreateOrReadAgain() async throws {
        let transport = MockInvitationTransport()
        transport.createHandler = { _ in
            try InvitationTestSupport.decode(["success": true, "isCoolingDown": true])
        }
        let result = try await create(transport)
        #expect(result == .coolingDown)
        #expect(transport.creations.count == 1)
        #expect(transport.reads.isEmpty)
    }

    @Test
    func failedSuccessTakesPrecedenceOverCoolingAndMalformedPayload() async throws {
        let transport = MockInvitationTransport()
        transport.createHandler = { _ in
            try InvitationTestSupport.decode([
                "success": false, "isCoolingDown": true,
                "invitationCodeResult": "malformed-unused-payload",
            ])
        }
        let error = await #expect(throws: InvitationError.self) {
            _ = try await create(transport)
        }
        guard case .rejected = error else {
            Issue.record("Expected rejected")
            return
        }
        #expect(transport.creations.count == 1)
        #expect(transport.reads.isEmpty)
    }

    @Test
    func acceptedMissingOrInvalidPayloadIsUnconfirmedAndNeverReplayed() async throws {
        for payload: Any in [NSNull(), InvitationTestSupport.payload(uid: 2), InvitationTestSupport.payload(code: " "), InvitationTestSupport.payload(milliseconds: -1), ["invalid": true]] {
            let transport = MockInvitationTransport()
            transport.createHandler = { _ in
                try InvitationTestSupport.decode([
                    "success": true, "isCoolingDown": false, "invitationCodeResult": payload,
                ])
            }
            let result = try await create(transport)
            #expect(result == .unconfirmed)
            #expect(transport.creations.count == 1)
            #expect(transport.reads.isEmpty)
        }
        let transport = MockInvitationTransport()
        transport.createHandler = { _ in try InvitationTestSupport.decode(["success": true, "isCoolingDown": false]) }
        let result = try await create(transport)
        #expect(result == .unconfirmed)
        #expect(transport.creations.count == 1)
    }

    @Test
    func timeoutDisconnectedServerAndDecodingErrorsAreUnconfirmedWithoutReplay() async throws {
        let errors: [Error] = [
            URLError(.timedOut), URLError(.networkConnectionLost), URLError(.cannotConnectToHost),
            APIError.httpError(statusCode: 408), APIError.httpError(statusCode: 500),
            APIError.httpError(statusCode: 503), APIError.decodingError(InvitationError.invalidResponse),
            DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "fixture-invalid-response")),
            APIError.requestFailed(URLError(.timedOut)),
        ]
        for error in errors {
            let transport = MockInvitationTransport()
            transport.createHandler = { _ in throw error }
            let result = try await create(transport)
            #expect(result == .unconfirmed)
            #expect(transport.creations.count == 1)
            #expect(transport.reads.isEmpty)
        }
    }

    @Test
    func definiteTransportFailuresThrowWithoutReplay() async throws {
        let errors: [Error] = [
            APIError.invalidURL, InvitationError.rejected,
            APIError.httpError(statusCode: 400), APIError.httpError(statusCode: 404), APIError.httpError(statusCode: 429),
            URLError(.badURL), URLError(.unsupportedURL), URLError(.notConnectedToInternet),
            URLError(.cannotFindHost), URLError(.dnsLookupFailed),
            EncodingError.invalidValue("fixture", .init(codingPath: [], debugDescription: "fixture-encoding-failure")),
            APIError.requestFailed(URLError(.notConnectedToInternet)),
        ]
        for expected in errors {
            let transport = MockInvitationTransport()
            transport.createHandler = { _ in throw expected }
            let error = await #expect(throws: (any Error).self) {
                _ = try await create(transport)
            }
            if let error {
                #expect(!InvitationError.isUnauthorized(error))
            }
            #expect(transport.creations.count == 1)
            #expect(transport.reads.isEmpty)
        }
    }

    @Test
    func onlyExactTrimmedMessagesMapToUnauthorizedForReadAndCreate() async throws {
        for message in ["生成邀请码失败，非法用户！", " \n获取自己的邀请码失败，非法用户！\t"] {
            let transport = MockInvitationTransport()
            transport.readHandler = { _ in try InvitationTestSupport.decode(["success": false, "message": message]) }
            transport.createHandler = { _ in try InvitationTestSupport.decode(["success": false, "isCoolingDown": true, "message": message]) }
            let readError = await #expect(throws: InvitationError.self) {
                _ = try await InvitationService(transport: transport).load(credentials: InvitationTestSupport.credentials())
            }
            guard case .unauthorized = readError else {
                Issue.record("Expected unauthorized")
                return
            }
            let writeError = await #expect(throws: InvitationError.self) {
                _ = try await create(transport)
            }
            guard case .unauthorized = writeError else {
                Issue.record("Expected unauthorized")
                return
            }
        }
        for message in ["未知错误", "生成邀请码失败，非法用户！额外文字", "非法用户", ""] {
            let transport = MockInvitationTransport()
            transport.readHandler = { _ in try InvitationTestSupport.decode(["success": false, "message": message]) }
            transport.createHandler = { _ in try InvitationTestSupport.decode(["success": false, "isCoolingDown": false, "message": message]) }
            let readError = await #expect(throws: InvitationError.self) {
                _ = try await InvitationService(transport: transport).load(credentials: InvitationTestSupport.credentials())
            }
            guard case .rejected = readError else {
                Issue.record("Expected rejected")
                return
            }
            let writeError = await #expect(throws: InvitationError.self) {
                _ = try await create(transport)
            }
            guard case .rejected = writeError else {
                Issue.record("Expected rejected")
                return
            }
        }
    }

    @Test
    func http401And403AreUnauthorizedForBothOperations() async throws {
        for status in [401, 403] {
            let transport = MockInvitationTransport()
            transport.readHandler = { _ in throw APIError.httpError(statusCode: status) }
            transport.createHandler = { _ in throw APIError.httpError(statusCode: status) }
            let readError = await #expect(throws: InvitationError.self) {
                _ = try await InvitationService(transport: transport).load(credentials: InvitationTestSupport.credentials())
            }
            guard case .unauthorized = readError else {
                Issue.record("Expected unauthorized")
                return
            }
            let writeError = await #expect(throws: InvitationError.self) {
                _ = try await create(transport)
            }
            guard case .unauthorized = writeError else {
                Issue.record("Expected unauthorized")
                return
            }
        }
        #expect(!InvitationError.isUnauthorized(APIError.httpError(statusCode: 500)))
        #expect(!InvitationError.isUnauthorized(InvitationError.rejected))
        #expect(InvitationError.isUnauthorized(APIError.requestFailed(APIError.httpError(statusCode: 401))))
    }

    @Test
    func readTransportFailuresRemainErrorsRatherThanEmptyResults() async throws {
        let transport = MockInvitationTransport()
        transport.readHandler = { _ in throw URLError(.timedOut) }
        let error = await #expect(throws: URLError.self) {
            _ = try await InvitationService(transport: transport).load(credentials: InvitationTestSupport.credentials())
        }
        #expect(error?.code == .timedOut)
        #expect(transport.reads.count == 1)
        #expect(transport.creations.isEmpty)
    }

    @Test
    func cancellationPropagatesFromBothOperations() async throws {
        let transport = MockInvitationTransport()
        transport.readHandler = { _ in throw CancellationError() }
        transport.createHandler = { _ in throw CancellationError() }
        await #expect(throws: CancellationError.self) {
            _ = try await InvitationService(transport: transport).load(credentials: InvitationTestSupport.credentials())
        }
        await #expect(throws: CancellationError.self) {
            _ = try await create(transport)
        }
    }

    @Test
    func alreadyCancelledTasksDoNotStartRequests() async {
        let transport = MockInvitationTransport()
        let service = InvitationService(transport: transport)
        let credentials = InvitationTestSupport.credentials()
        let read = Task { try await service.load(credentials: credentials) }
        read.cancel()
        await #expect(throws: CancellationError.self) {
            _ = try await read.value
        }
        let write = Task { try await service.create(credentials: credentials) }
        write.cancel()
        await #expect(throws: CancellationError.self) {
            _ = try await write.value
        }
        #expect(transport.reads.isEmpty)
        #expect(transport.creations.isEmpty)
    }

    @Test
    func lateCancelledCreateDoesNotPublishSuccessfulResponse() async {
        let transport = MockInvitationTransport()
        transport.createHandler = { _ in
            withUnsafeCurrentTask { $0?.cancel() }
            return try InvitationTestSupport.creation()
        }
        let service = InvitationService(transport: transport)
        let credentials = InvitationTestSupport.credentials()
        let task = Task { try await service.create(credentials: credentials) }
        await #expect(throws: CancellationError.self) {
            _ = try await task.value
        }
        #expect(transport.creations.count == 1)
        #expect(transport.reads.isEmpty)
    }

    private func create(_ transport: MockInvitationTransport) async throws -> InvitationCreationResult {
        try await InvitationService(transport: transport).create(credentials: InvitationTestSupport.credentials())
    }
}
