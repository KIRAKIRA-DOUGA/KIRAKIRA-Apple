import CryptoKit
import Foundation
import OSLog

@MainActor
@Observable
final class AuthManager {
    let session: AuthSession

    private(set) var accounts: [UserAccount] = []
    var credentials: Credentials? { session.credentials }
    var currentAccount: UserAccount? {
        guard let credentials else { return nil }
        return accounts.first {
            $0.credentials.uuid == credentials.uuid && $0.credentials.token == credentials.token
        }
    }
    private(set) var isLoading = false
    private(set) var isRefreshingProfiles = false
    var errorMessage: String?

    var isAuthenticated: Bool { credentials != nil }

    private let currentAccountDefaultsKey = "currentAccountUUID"
    private let guestModeDefaultsKey = "accountGuestMode"
    private let logger = Logger(subsystem: "moe.kirakira", category: "Auth")
    private let apiService: any APIServiceProtocol
    private let credentialStore: any CredentialStoreProtocol
    private let defaults: UserDefaults
    private var didLoadAccounts = false
    private var hasPendingLegacyCleanup = false

    init(
        apiService: any APIServiceProtocol,
        credentialStore: any CredentialStoreProtocol,
        defaults: UserDefaults = .standard,
        session: AuthSession? = nil
    ) {
        self.apiService = apiService
        self.credentialStore = credentialStore
        self.defaults = defaults
        let session = session ?? AuthSession()
        self.session = session

        do {
            try ensureAccountsLoaded()
        } catch {
            reportPersistenceError(error)
        }

        guard !defaults.bool(forKey: guestModeDefaultsKey) else { return }
        let selectedID = defaults.string(forKey: currentAccountDefaultsKey)
        let valid = accounts.filter { !$0.credentials.token.isEmpty }
        let selectedAccount = valid.first { $0.credentials.uuid == selectedID } ?? valid.first
        session.activate(selectedAccount?.credentials, bootstrapHint: selectedAccount?.userDataBootstrapHint)
    }

    func checkLoginMethod(email: String) async -> AuthenticatorType? {
        await perform {
            let response = try await apiService.request(.checkTwoFactor(email: email), credentials: nil)
            guard response.success else { throw AuthFailure.server(response.message) }
            return response.have2FA ? (response.type ?? .none) : .none
        }
    }

    func login(
        email: String,
        password: String,
        clientOtp: String? = nil,
        verificationCode: String? = nil
    ) async -> Bool {
        let requestSessionID = session.snapshot.id
        let result: Bool? = await perform(changesSession: true) {
            let request = UserLoginRequestDTO(
                email: email,
                passwordHash: sha256(password),
                clientOtp: clientOtp?.nilIfEmpty,
                verificationCode: verificationCode?.nilIfEmpty
            )
            let response = try await apiService.request(.login(request), credentials: nil)
            guard response.success,
                let token = response.token,
                let uid = response.uid,
                let uuid = response.uuid
            else {
                let hint = response.passwordHint.map {
                    String.localizedStringWithFormat(
                        String(localized: "AUTH_LOGIN_FAILED_WITH_PASSWORD_HINT"),
                        response.message ?? String(localized: .authLoginFailed),
                        $0
                    )
                }
                throw AuthFailure.server(hint ?? response.message)
            }
            let account = UserAccount(
                credentials: Credentials(email: response.email ?? email, token: token, uid: uid, uuid: uuid),
                userDataBootstrapHint: response.userDataBootstrapHint
            )
            try validateSession(requestSessionID)
            try activate(account)
            let activatedSessionID = session.snapshot.id
            await refreshAccountProfile(id: account.id)
            // Activation is committed. Cancelling an optional profile refresh cannot undo a successful login.
            guard session.snapshot.id == activatedSessionID else { throw CancellationError() }
            return true
        }
        return result == true
    }

    func register(
        username: String,
        nickname: String,
        email: String,
        password: String,
        invitationCode: String,
        verificationCode: String
    ) async -> Bool {
        let requestSessionID = session.snapshot.id
        let result: Bool? = await perform(changesSession: true) {
            let request = UserRegistrationRequestDTO(
                email: email,
                verificationCode: verificationCode,
                passwordHash: sha256(password),
                invitationCode: invitationCode,
                username: username,
                userNickname: nickname.nilIfEmpty
            )
            let response = try await apiService.request(.register(request), credentials: nil)
            guard response.success,
                let token = response.token,
                let uid = response.uid,
                let uuid = response.uuid
            else { throw AuthFailure.server(response.message) }
            let account = UserAccount(
                credentials: Credentials(email: email, token: token, uid: uid, uuid: uuid),
                userDataBootstrapHint: response.userDataBootstrapHint,
                username: username,
                userNickname: nickname.nilIfEmpty
            )
            try validateSession(requestSessionID)
            try activate(account)
            let activatedSessionID = session.snapshot.id
            await refreshAccountProfile(id: account.id)
            // Activation is committed. Cancelling an optional profile refresh cannot undo a successful login.
            guard session.snapshot.id == activatedSessionID else { throw CancellationError() }
            return true
        }
        return result == true
    }

    func sendVerificationCode(email: String, purpose: VerificationPurpose) async -> Bool {
        let result: Bool? = await perform {
            let request = SendEmailVerificationCodeRequestDTO(
                email: email,
                clientLanguage: Locale.current.identifier,
                mailTemplate: purpose.mailTemplate,
                exclusiveBusinessName: purpose.rawValue
            )
            let response = try await apiService.request(.sendEmailVerificationCode(request), credentials: nil)
            guard response.success else {
                if response.isCoolingDown {
                    throw AuthFailure.server(String(localized: .authTooManyRequests))
                }
                if response.isMaxDailyCreateAttempts || response.isMaxDailyVerifierAttempts {
                    throw AuthFailure.server(String(localized: .authVerificationDailyLimit))
                }
                throw AuthFailure.server(response.message)
            }
            return true
        }
        return result == true
    }

    func isEmailAvailable(_ email: String) async -> Bool {
        let result: Bool? = await perform {
            let response = try await apiService.request(.checkEmailExists(email: email), credentials: nil)
            guard response.success else { throw AuthFailure.server(response.message) }
            guard !response.exists else {
                throw AuthFailure.server(String(localized: .authEmailAlreadyRegistered))
            }
            return true
        }
        return result == true
    }

    func isUsernameAvailable(_ username: String) async -> Bool {
        let result: Bool? = await perform {
            let response = try await apiService.request(.checkUsername(username: username), credentials: nil)
            guard response.success else { throw AuthFailure.server(response.message) }
            guard response.isAvailableUsername else {
                throw AuthFailure.server(String(localized: .authUsernameUnavailable))
            }
            return true
        }
        return result == true
    }

    func isInvitationCodeAvailable(_ invitationCode: String) async -> Bool {
        let result: Bool? = await perform {
            let request = InvitationCodeRequestDTO(invitationCode: invitationCode)
            let response = try await apiService.request(.checkInvitationCode(request), credentials: nil)
            guard response.success, response.isAvailableInvitationCode else {
                throw AuthFailure.server(response.message ?? String(localized: .authInvitationCodeInvalid))
            }
            return true
        }
        return result == true
    }

    func verifyAndSwitch(to target: UserAccount) async throws {
        let revision = session.snapshot.id
        guard accounts.contains(target), !isLoading else { throw CancellationError() }
        let request = SessionSnapshot(id: revision, credentials: target.credentials, bootstrapHint: target.userDataBootstrapHint)
        do {
            let profile = try await AccountSettingsService(api: apiService, snapshot: request).profile()
            try publish(profile, for: request)
            switchAccount(to: target.id)
        } catch AccountSettingsError.expired {
            try validateSession(revision)
            if credentials?.uuid != target.id, let index = accounts.firstIndex(where: { $0.credentials == target.credentials }) {
                var updated = accounts
                updated[index] = target.replacingCredentials(email: target.credentials.email, token: "")
                try persistAccounts(updated)
                accounts = updated
            }
            throw AccountSettingsError.expired
        }
    }

    func publish(_ profile: AccountProfileDTO, for request: SessionSnapshot) throws {
        try validateSession(request.id)
        guard let credentials = request.credentials, profile.uid == credentials.uid, profile.uuid == credentials.uuid,
            let account = accounts.first(where: { $0.credentials == credentials }) else { throw CancellationError() }
        let updated = account.updatingProfile(profile).replacingCredentials(
            email: profile.email ?? credentials.email, token: credentials.token)
        guard try storeUpdatedAccount(updated, originalToken: credentials.token) else { throw CancellationError() }
    }

    func endPasswordSession(_ request: SessionSnapshot) throws {
        try validateSession(request.id)
        guard let credentials = request.credentials, self.credentials == credentials else { throw CancellationError() }
        let updated = accounts.filter { $0.id != credentials.uuid }
        try persistAccounts(updated)
        accounts = updated
        continueAsGuest()
    }

    func switchAccount(to id: String) {
        guard let account = accounts.first(where: { $0.id == id }), !account.credentials.token.isEmpty else { return }
        session.activate(account.credentials, bootstrapHint: account.userDataBootstrapHint)
        defaults.set(account.credentials.uuid, forKey: currentAccountDefaultsKey)
        defaults.set(false, forKey: guestModeDefaultsKey)
        errorMessage = nil
    }

    func continueAsGuest() {
        session.activate(nil)
        defaults.removeObject(forKey: currentAccountDefaultsKey)
        defaults.set(true, forKey: guestModeDefaultsKey)
        errorMessage = nil
    }

    func removeAccounts(at offsets: IndexSet) {
        do {
            try ensureAccountsLoaded()
            var updatedAccounts = accounts
            for offset in offsets.sorted(by: >) where updatedAccounts.indices.contains(offset) {
                updatedAccounts.remove(at: offset)
            }
            try persistAccounts(updatedAccounts)
            accounts = updatedAccounts
            if let currentID = credentials?.uuid, !accounts.contains(where: { $0.id == currentID }) {
                continueAsGuest()
            }
        } catch {
            reportPersistenceError(error)
        }
    }

    func logout() async {
        guard !isLoading else { return }
        let requestSession = session.snapshot
        guard let account = requestSession.credentials else { return }
        let _: Bool? = await perform(changesSession: true) {
            // Persist local removal first: a failed save must not revoke a still-stored token.
            try ensureAccountsLoaded()
            let updatedAccounts = accounts.filter { $0.id != account.uuid }
            try persistAccounts(updatedAccounts)
            accounts = updatedAccounts
            continueAsGuest()
            do {
                try await apiService.request(
                    .logout, credentials: account, bootstrapHint: requestSession.bootstrapHint)
            } catch is CancellationError {
                return true
            } catch {
                // Local logout has succeeded; a network failure must not restore the account.
                logger.warning("Failed to revoke logged-out session: \(error.localizedDescription)")
            }
            return true
        }
    }

    func clearError() {
        errorMessage = nil
    }

    func refreshAccountProfiles() async {
        guard !isRefreshingProfiles else { return }
        isRefreshingProfiles = true
        defer { isRefreshingProfiles = false }

        let refreshSessionID = session.snapshot.id
        for accountID in accounts.map(\.id) {
            guard session.snapshot.id == refreshSessionID, !Task.isCancelled else { return }
            await refreshAccountProfile(id: accountID)
        }
    }

    private func activate(_ account: UserAccount) throws {
        try ensureAccountsLoaded()
        var updatedAccounts = accounts.filter {
            $0.credentials.uuid != account.credentials.uuid
                && $0.credentials.email.caseInsensitiveCompare(account.credentials.email) != .orderedSame
        }
        updatedAccounts.append(account)
        try persistAccounts(updatedAccounts)
        accounts = updatedAccounts
        switchAccount(to: account.id)
        logger.info("Stored and activated account \(account.credentials.uid)")
    }

    private func refreshAccountProfile(id: String) async {
        let refreshSessionID = session.snapshot.id
        guard let account = accounts.first(where: { $0.id == id }), !account.credentials.token.isEmpty else { return }
        do {
            let request = SelfUserInfoRequestDTO(uuid: account.credentials.uuid, token: account.credentials.token)
            let response = try await apiService.request(
                .getSelfInfo(request),
                credentials: account.credentials,
                bootstrapHint: account.userDataBootstrapHint
            )
            try validateSession(refreshSessionID)
            guard accounts.contains(account), response.success, let profile = response.result else { return }

            guard profile.uid == nil || profile.uid == account.credentials.uid,
                profile.uuid == nil || profile.uuid == account.id else { return }
            let updatedAccount = account.updatingProfile(profile).replacingCredentials(
                email: profile.email ?? account.credentials.email, token: account.credentials.token)
            guard try storeUpdatedAccount(updatedAccount, originalToken: account.credentials.token) else { return }

            let stats = try await apiService.request(
                .getFollowStats(uid: account.credentials.uid),
                credentials: account.credentials,
                bootstrapHint: account.userDataBootstrapHint
            )
            try validateSession(refreshSessionID)
            if stats.success, accounts.contains(updatedAccount) {
                _ = try storeUpdatedAccount(
                    updatedAccount.updatingFollowStats(stats), originalToken: account.credentials.token)
            }
        } catch is CancellationError {
            return
        } catch {
            logger.warning(
                "Failed to refresh profile for account \(account.credentials.uid): \(error.localizedDescription)")
        }
    }

    private func storeUpdatedAccount(_ account: UserAccount, originalToken: String) throws -> Bool {
        guard let index = accounts.firstIndex(where: { $0.id == account.id && $0.credentials.token == originalToken })
        else {
            return false
        }
        var updatedAccounts = accounts
        updatedAccounts[index] = account
        do {
            try persistAccounts(updatedAccounts)
        } catch {
            reportPersistenceError(error)
            throw error
        }
        accounts = updatedAccounts
        session.updateCredentials(account.credentials, bootstrapHint: account.userDataBootstrapHint)
        return true
    }

    /// A failed read is not an empty store. Retry it before allowing any write.
    private func ensureAccountsLoaded() throws {
        guard !didLoadAccounts else { return }
        var storedAccounts = try credentialStore.loadAccounts()
        if storedAccounts.isEmpty, let legacy = try credentialStore.loadLegacyAccount() {
            try credentialStore.saveAccounts([legacy])
            storedAccounts = [legacy]
        }
        if !storedAccounts.isEmpty {
            // Retry cleanup on launch too: the previous process may have saved v2 but failed to delete legacy.
            hasPendingLegacyCleanup = true
            do {
                try finishLegacyCleanup()
            } catch {
                // The replacement is persisted; retain the source and report cleanup failure.
                reportPersistenceError(error)
            }
        }
        accounts = storedAccounts
        didLoadAccounts = true
    }

    private func persistAccounts(_ proposedAccounts: [UserAccount]) throws {
        try ensureAccountsLoaded()
        // Leaving a legacy item behind would resurrect a removed account when v2 becomes empty.
        try finishLegacyCleanup()
        try credentialStore.saveAccounts(proposedAccounts)
    }

    private func finishLegacyCleanup() throws {
        guard hasPendingLegacyCleanup else { return }
        try credentialStore.deleteLegacyAccount()
        hasPendingLegacyCleanup = false
    }

    private func validateSession(_ id: UUID) throws {
        try Task.checkCancellation()
        guard session.snapshot.id == id else { throw CancellationError() }
    }

    private func reportPersistenceError(_ error: Error) {
        logger.error("Failed to persist accounts: \(error.localizedDescription)")
        errorMessage = error.localizedDescription
    }

    private func perform<T>(changesSession: Bool = false, _ operation: () async throws -> T) async -> T? {
        guard !isLoading else { return nil }
        let requestSessionID = session.snapshot.id
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let result = try await operation()
            if !changesSession { try validateSession(requestSessionID) }
            return result
        } catch is CancellationError {
            return nil
        } catch {
            guard session.snapshot.id == requestSessionID else { return nil }
            logger.error("Authentication operation failed: \(error.localizedDescription)")
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return nil
        }
    }

    private func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

extension String {
    fileprivate var nilIfEmpty: String? { isEmpty ? nil : self }
}
