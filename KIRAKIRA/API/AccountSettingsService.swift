import CryptoKit
import Foundation

nonisolated enum AccountSettingsError: LocalizedError {
    case rejected, expired, limited, daily, invalid

    var errorDescription: String? {
        switch self {
        case .expired: String(localized: .accountExpired)
        case .limited: String(localized: .authTooManyRequests)
        case .daily: String(localized: .authVerificationDailyLimit)
        case .rejected: String(localized: .accountRejected)
        case .invalid: String(localized: .errorResponseDecodingFailed)
        }
    }
}

nonisolated enum AccountWrite<Value: Sendable>: Sendable {
    case saved(Value)
    case uncertain
}

nonisolated enum SecurityAction: Hashable, Sendable {
    case email, password, enableEmail, disableEmail, setup, disableTotp

    var title: LocalizedStringResource {
        switch self {
        case .email: .securityChangeEmail
        case .password: .securityChangePassword
        case .enableEmail: .securityEnableEmail
        case .disableEmail: .securityDisableEmail
        case .setup: .securitySetup
        case .disableTotp: .securityDisable
        }
    }
}

nonisolated struct SecurityInput: Equatable, Sendable {
    var password = ""
    var replacement = ""
    var repeated = ""
    var email = ""
    var code = ""
    var newCode = ""

    var validEmail: Bool {
        email.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) != nil
    }

    func validNewEmail(currentEmail: String) -> Bool {
        validEmail && email.lowercased() != currentEmail.lowercased() && newCode.count == 6
            && newCode.allSatisfy { $0.isASCII && $0.isNumber }
    }

    var validNewPassword: Bool {
        !password.isEmpty && !replacement.isEmpty && password != replacement && replacement == repeated
    }

    func valid(for action: SecurityAction, currentEmail: String) -> Bool {
        if action == .enableEmail { return true }
        guard code.count == 6,
            code.allSatisfy({ $0.isASCII && ($0.isNumber || (action == .disableTotp && $0.isLetter)) })
        else { return false }
        if action == .setup { return true }
        guard !password.isEmpty else { return false }
        switch action {
        case .email: return validNewEmail(currentEmail: currentEmail)
        case .password: return validNewPassword
        default: return true
        }
    }
}

nonisolated struct AccountSettingsService: Sendable {
    let api: any APIServiceProtocol
    let snapshot: SessionSnapshot

    func request<T>(_ endpoint: Endpoint<T>) async throws -> T {
        try Task.checkCancellation()
        guard let credentials = snapshot.credentials, !credentials.token.isEmpty else {
            throw AccountSettingsError.expired
        }
        return try await api.request(endpoint, credentials: credentials, bootstrapHint: snapshot.bootstrapHint)
    }

    func profile() async throws -> AccountProfileDTO {
        guard let credentials = snapshot.credentials else { throw AccountSettingsError.expired }
        let response: SelfUserInfoResponseDTO
        do {
            response = try await request(.getSelfInfo(.init(uuid: credentials.uuid, token: credentials.token)))
        } catch APIError.httpError(statusCode: 401) { throw AccountSettingsError.expired }
        // Other success=false responses can also indicate a database failure.
        guard response.success else {
            if response.message == "通过 UUID 获取用户信息时失败，用户的 token 校验未通过，非法用户！" {
                throw AccountSettingsError.expired
            }
            throw AccountSettingsError.rejected
        }
        guard let profile = response.result, profile.uuid == credentials.uuid, profile.uid == credentials.uid
        else { throw AccountSettingsError.invalid }
        return profile
    }

    func status() async throws -> AuthenticatorType {
        let response: CheckTwoFactorResponseDTO = try await request(.get("/user/checkUserHave2FAByUUID"))
        guard response.success else { throw AccountSettingsError.rejected }
        switch (response.have2FA, response.type) {
        case (false, nil): return .none
        case (true, .email): return .email
        case (true, .totp): return .totp
        default: throw AccountSettingsError.invalid
        }
    }

    private func write<T>(_ endpoint: Endpoint<T>, accepted: (T) throws -> Bool) async throws -> AccountWrite<T> {
        try Task.checkCancellation()
        do {
            let response = try await request(endpoint)
            guard try accepted(response) else { throw AccountSettingsError.rejected }
            return .saved(response)
        } catch {
            if APIError.isDefiniteWriteRejection(error, businessRejection: { $0 is AccountSettingsError }) {
                throw error
            }
            return .uncertain
        }
    }

    private func submit(_ endpoint: Endpoint<AccountMutationDTO>) async throws -> AccountWrite<AccountMutationDTO> {
        try await write(endpoint) { response in
            if response.isCoolingDown == true { throw AccountSettingsError.limited }
            if response.isMaxDailyCreateAttempts == true || response.isMaxDailyVerifierAttempts == true {
                throw AccountSettingsError.daily
            }
            return response.success && response.isExists != true
        }
    }

    func save(_ profile: ProfileDraft) async throws -> AccountWrite<AccountMutationDTO> {
        try await submit(.post("/user/update/info", body: profile))
    }

    func sendCode(for action: SecurityAction, factor: AuthenticatorType, newEmail: String?) async throws
        -> AccountWrite<AccountMutationDTO>
    {
        let template: String
        let business: String
        switch action {
        case .email: (template, business) = ("SendChangeEmailVerificationCode", "update-email")
        case .password:
            // Rosales strict-mode verification uses update-email for accounts without a second factor.
            (template, business) = (
                "SendChangePasswordVerificationCode", factor == .none ? "update-email" : "update-password"
            )
        case .disableEmail: (template, business) = ("SendDisableUserEmail2FAVerificationCode", "delete-email-2fa")
        default: throw AccountSettingsError.invalid
        }
        var body = [
            "clientLanguage": Locale.current.identifier, "mailTemplate": template, "exclusiveBusinessName": business,
        ]
        body["email"] = newEmail
        let path =
            newEmail == nil ? "/user/sendGeneral2FAEmailVerificationCode" : "/user/sendGeneralEmailVerificationCode"
        return try await submit(.post(path, body: body))
    }

    func beginSetup() async throws -> AccountWrite<AuthenticatorSetupDTO> {
        try await write(.post("/user/createTotpAuthenticator", body: [String: String]())) {
            $0.success && $0.isExists != true
        }
    }

    func confirmSetup(uri: String, code: String) async throws -> AccountWrite<AuthenticatorCodesDTO> {
        try await write(.post("/user/confirmUserTotpAuthenticator", body: ["otpAuth": uri, "clientOtp": code])) {
            $0.success
        }
    }

    func change(_ action: SecurityAction, input: SecurityInput) async throws -> AccountWrite<AccountMutationDTO> {
        func hash(_ password: String) -> String {
            SHA256.hash(data: Data(password.utf8)).map { String(format: "%02x", $0) }.joined()
        }
        switch action {
        case .email:
            guard let email = snapshot.credentials?.email else { throw AccountSettingsError.expired }
            return try await submit(
                .post(
                    "/user/update/email",
                    body: [
                        "oldEmail": email, "newEmail": input.email, "passwordHash": hash(input.password),
                        "changeEmailVerificationCode": input.code, "changeEmailNewEmailVerificationCode": input.newCode,
                    ]))
        case .password:
            return try await submit(
                .post(
                    "/user/update/password",
                    body: [
                        "oldPasswordHash": hash(input.password), "newPasswordHash": hash(input.replacement),
                        "verificationCode": input.code,
                    ]))
        case .enableEmail: return try await submit(.post("/user/createEmailAuthenticator", body: [String: String]()))
        case .disableEmail:
            return try await submit(
                .delete(
                    "/user/deleteUserEmailAuthenticator",
                    body: [
                        "passwordHash": hash(input.password), "verificationCode": input.code,
                    ]))
        case .disableTotp:
            return try await submit(
                .delete(
                    "/user/deleteTotpAuthenticatorByTotpVerificationCodeController",
                    body: [
                        "passwordHash": hash(input.password), "clientOtp": input.code,
                    ]))
        case .setup: throw AccountSettingsError.invalid
        }
    }
}
