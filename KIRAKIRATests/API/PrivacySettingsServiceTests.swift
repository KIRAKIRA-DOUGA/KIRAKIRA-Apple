import Foundation
import Testing
@testable import KIRAKIRA

@Suite
@MainActor
struct PrivacySettingsServiceTests {
    @Test
    func endpointsArePostAndReadBodyIsEmptyObject() async throws {
        let baseURL = "https://rosales.kirakira.moe"
        let readRequest = try Endpoint.getPrivacySettings.makeURLRequest(baseURL: baseURL)
        let body = try PrivacySettingsUpdateDTO(original: PrivacyTestSupport.settings(), values: PrivacyTestSupport.values(.private))
        let updateRequest = try Endpoint.updatePrivacySettings(body).makeURLRequest(baseURL: baseURL)

        #expect(readRequest.url?.path == "/user/settings")
        #expect(updateRequest.url?.path == "/user/settings/update")
        #expect(readRequest.httpMethod == "POST")
        #expect(updateRequest.httpMethod == "POST")
        #expect(readRequest.httpBody.flatMap { String(data: $0, encoding: .utf8) } == "{}")
    }

    @Test
    func loadValidatesAccount() async throws {
        let transport = MockPrivacyTransport()
        transport.readHandler = { _ in try PrivacyTestSupport.response(uid: 2) }
        await #expect(throws: PrivacySettingsError.self) {
            _ = try await PrivacySettingsService(transport: transport).load(credentials: PrivacyTestSupport.credentials())
        }
    }

    @Test
    func confirmedWriteWithUIDDoesNotReadAgain() async throws {
        let transport = MockPrivacyTransport()
        transport.updateHandler = { _, _ in try PrivacyTestSupport.response(visibility: .private) }
        let result = try await save(transport)
        #expect(result == .confirmed(PrivacyTestSupport.settings(visibility: .private)))
        #expect(transport.updates.count == 1)
        #expect(transport.reads.isEmpty)
    }

    @Test
    func missingUIDLeavesConfirmationReadToCaller() async throws {
        let transport = MockPrivacyTransport()
        transport.updateHandler = { _, _ in try PrivacyTestSupport.response(uid: nil, visibility: .private) }
        transport.readHandler = { _ in try PrivacyTestSupport.response(visibility: .private) }
        let result = try await save(transport)
        #expect(result == .unconfirmed)
        #expect(transport.reads.isEmpty)
        #expect(transport.updates.first?.1 == PrivacyTestSupport.credentials())
    }

    @Test
    func acceptedWriteWithoutUIDDoesNotAutomaticallyReadOrReplay() async throws {
        let transport = MockPrivacyTransport()
        transport.updateHandler = { _, _ in try PrivacyTestSupport.response(uid: nil) }
        transport.readHandler = { _ in throw URLError(.timedOut) }
        let result = try await save(transport)
        #expect(result == .unconfirmed)
        #expect(transport.updates.count == 1)
        #expect(transport.reads.isEmpty)
    }

    @Test
    func wrongValuesAndMissingKnownEntriesArePending() async throws {
        let transport = MockPrivacyTransport()
        let result = try await save(transport)
        #expect(result == .unconfirmed)
        transport.updateHandler = { _, _ in
            try PrivacyTestSupport.decode(["success": true, "userSettings": ["uid": 1]])
        }
        let missing = try await PrivacySettingsService(transport: transport).save(
            original: PrivacyTestSupport.settings(), values: PrivacyTestSupport.values(), credentials: PrivacyTestSupport.credentials()
        )
        #expect(missing == .unconfirmed)
    }

    @Test
    func timeoutServerFailureAndDecodingFailureArePending() async throws {
        for error: Error in [
            URLError(.timedOut),
            APIError.requestFailed(URLError(.timedOut)),
            APIError.httpError(statusCode: 500),
            APIError.decodingError(PrivacySettingsError.invalidResponse),
        ] {
            let transport = MockPrivacyTransport()
            transport.updateHandler = { _, _ in throw error }
            let result = try await save(transport)
            #expect(result == .unconfirmed)
            #expect(transport.updates.count == 1)
            #expect(transport.reads.isEmpty)
        }
    }

    @Test
    func definiteRejectionAndUnauthorizedThrow() async throws {
        for error: Error in [
            PrivacySettingsError.rejected,
            APIError.httpError(statusCode: 401),
            URLError(.notConnectedToInternet),
            APIError.requestFailed(URLError(.notConnectedToInternet)),
        ] {
            let transport = MockPrivacyTransport()
            transport.updateHandler = { _, _ in throw error }
            let caught = await #expect(throws: (any Error).self) {
                _ = try await save(transport)
            }
            if let caught, PrivacySettingsError.isUnauthorized(caught) {
                #expect(caught.localizedDescription == PrivacySettingsError.unauthorized.localizedDescription)
            }
            #expect(transport.updates.count == 1)
        }
        let transport = MockPrivacyTransport()
        transport.updateHandler = { _, _ in try PrivacyTestSupport.decode(["success": false]) }
        await #expect(throws: PrivacySettingsError.self) {
            _ = try await save(transport)
        }
    }

    // A returned DTO models an HTTP 200 response: non-2xx responses throw at the APIService boundary.
    @Test
    func loadMapsHTTP200AuthenticationFailureToUnauthorized() async throws {
        let transport = MockPrivacyTransport()
        transport.readHandler = { _ in
            try PrivacyTestSupport.decode([
                "success": false,
                "message": "获取用户个性设置失败，用户验证时未通过"
            ])
        }
        let error = await #expect(throws: PrivacySettingsError.self) {
            _ = try await PrivacySettingsService(transport: transport).load(credentials: PrivacyTestSupport.credentials())
        }
        guard case .unauthorized = error else {
            Issue.record("Expected unauthorized, got \(String(describing: error))")
            return
        }
        #expect(transport.reads.count == 1)
    }

    @Test
    func saveMapsHTTP200AuthenticationFailureToUnauthorizedWithoutConfirmationRead() async throws {
        let transport = MockPrivacyTransport()
        transport.updateHandler = { _, _ in
            try PrivacyTestSupport.decode([
                "success": false,
                "message": "更新或创建用户设置失败，非法用户！"
            ])
        }
        let error = await #expect(throws: PrivacySettingsError.self) {
            _ = try await save(transport)
        }
        guard case .unauthorized = error else {
            Issue.record("Expected unauthorized, got \(String(describing: error))")
            return
        }
        #expect(transport.updates.count == 1)
        #expect(transport.reads.isEmpty)
    }

    @Test
    func explicitConfirmationReadHTTP200AuthenticationFailureThrows() async throws {
        let transport = MockPrivacyTransport()
        transport.updateHandler = { _, _ in try PrivacyTestSupport.response(uid: nil, visibility: .private) }
        transport.readHandler = { _ in
            try PrivacyTestSupport.decode([
                "success": false,
                "message": "获取用户个性设置失败，用户验证时未通过"
            ])
        }
        let result = try await save(transport)
        #expect(result == .unconfirmed)
        #expect(transport.reads.isEmpty)
        let error = await #expect(throws: PrivacySettingsError.self) {
            _ = try await PrivacySettingsService(transport: transport).load(credentials: PrivacyTestSupport.credentials())
        }
        guard case .unauthorized = error else {
            Issue.record("Expected unauthorized, got \(String(describing: error))")
            return
        }
        #expect(transport.updates.count == 1)
        #expect(transport.reads.count == 1)
    }

    @Test
    func otherHTTP200FailuresRemainRejected() async throws {
        for message in [
            "获取用户个性设置失败，查询未成功",
            "更新或创建用户设置失败，必要的数据为空或关联平台信息出错",
            "更新或创建用户设置失败，未知异常"
        ] {
            let transport = MockPrivacyTransport()
            transport.readHandler = { _ in try PrivacyTestSupport.decode(["success": false, "message": message]) }
            transport.updateHandler = { _, _ in try PrivacyTestSupport.decode(["success": false, "message": message]) }
            let readError = await #expect(throws: PrivacySettingsError.self) {
                _ = try await PrivacySettingsService(transport: transport).load(credentials: PrivacyTestSupport.credentials())
            }
            guard case .rejected = readError else {
                Issue.record("Expected rejected, got \(String(describing: readError))")
                return
            }
            let writeError = await #expect(throws: PrivacySettingsError.self) {
                _ = try await save(transport)
            }
            guard case .rejected = writeError else {
                Issue.record("Expected rejected, got \(String(describing: writeError))")
                return
            }
        }
    }

    @Test
    func cancellationPropagatesRatherThanBecomingFailure() async throws {
        let transport = MockPrivacyTransport()
        transport.updateHandler = { _, _ in throw CancellationError() }
        await #expect(throws: CancellationError.self) {
            _ = try await save(transport)
        }
    }

    private func save(_ transport: MockPrivacyTransport) async throws -> PrivacySaveResult {
        try await PrivacySettingsService(transport: transport).save(
            original: PrivacyTestSupport.settings(),
            values: PrivacyTestSupport.values(.private),
            credentials: PrivacyTestSupport.credentials()
        )
    }
}
