import Foundation

// Retain an unfinished enrollment only until the user leaves Security. Rosales has no key read-back API.
@MainActor @Observable
final class SecuritySetupDraft {
    var setup: AuthenticatorSetupDTO.Setup?
    var unavailable = false
    func reset() {
        setup = nil
        unavailable = false
    }
}

@MainActor @Observable
final class SettingsSecurityViewModel {
    let operation: AccountEditOperation
    let action: SecurityAction
    let factor: AuthenticatorType
    var input = SecurityInput()
    var newEmail: String {
        get { input.email }
        set {
            guard input.email != newValue else { return }
            input.email = newValue
            input.newCode = ""
        }
    }
    private(set) var verifying = false
    private let draft: SecuritySetupDraft
    var setup: AuthenticatorSetupDTO.Setup? { action == .setup ? draft.setup : nil }
    private(set) var codes: AuthenticatorCodesDTO.Codes?
    private(set) var notice: LocalizedStringResource?
    private(set) var finished = false
    private(set) var pending = false
    var setupLost: Bool { action == .setup && draft.unavailable }
    private var confirmed = false
    var syncMessage: LocalizedStringResource { confirmed ? .accountPendingSync : .accountUncertain }
    private var refreshed: AccountProfileDTO?
    private var deliveries: [String: (retryAfter: Date, message: LocalizedStringResource)] = [:]
    var email: String { operation.service.snapshot.credentials?.email ?? "" }
    var passwordEnded: ((Bool) -> Void)?

    init(
        action: SecurityAction, factor: AuthenticatorType, auth: AuthManager, api: any APIServiceProtocol,
        draft: SecuritySetupDraft? = nil
    ) {
        self.draft = draft ?? SecuritySetupDraft()
        self.action = action
        self.factor = factor
        operation = AccountEditOperation(auth: auth, api: api)
        if setupLost { notice = .securitySetupLost }
    }

    var canContinue: Bool {
        guard !operation.busy, !pending, !finished, !verifying else { return false }
        switch action {
        case .email: return input.validNewEmail(currentEmail: email)
        case .password: return input.validNewPassword
        default: return false
        }
    }

    func verifyIdentity() {
        guard canContinue else { return }
        verifying = true
    }

    func editDetails() {
        guard verifying, !operation.busy, !pending, !finished else { return }
        input.code = ""
        verifying = false
    }

    func deliveryNotice(new: Bool) -> LocalizedStringResource? {
        deliveries[(new ? input.email : email).lowercased()]?.message
    }

    func canSend(new: Bool, now: Date) -> Bool {
        let address = new ? input.email : email
        guard !new || (input.validEmail && address.lowercased() != email.lowercased()) else { return false }
        return (deliveries[address.lowercased()]?.retryAfter ?? .distantPast) <= now
    }

    func send(new: Bool) {
        guard !pending, !finished, canSend(new: new, now: .now) else { return }
        let address = new ? input.email : email
        operation.run { [self] id in
            let result = try await operation.service.sendCode(
                for: action, factor: factor, newEmail: new ? address : nil)
            try operation.check(id)
            let message: LocalizedStringResource = switch result {
            case .saved: .securityCodeSent
            case .uncertain: .securityCodeUnknown
            }
            deliveries[address.lowercased()] = (Date().addingTimeInterval(60), message)
        }
    }

    func submit() {
        guard !pending, !finished, !setupLost, !operation.busy else { return }
        if action == .setup && setup == nil {
            operation.run { [self] id in
                let response = try await operation.service.beginSetup()
                try operation.check(id)
                guard case .saved(let dto) = response, let result = dto.result, result.secret != nil else {
                    draft.unavailable = true
                    notice = .securitySetupLost
                    return
                }
                draft.setup = result
            }
            return
        }
        guard input.valid(for: action, currentEmail: email) else { return }
        operation.run { [self] id in
            notice = nil
            pending = true
            do {
                if let setup {
                    let response = try await operation.service.confirmSetup(uri: setup.otpAuth, code: input.code)
                    try operation.check(id)
                    if case .saved(let dto) = response {
                        if dto.result?.valid == true { codes = dto.result }
                        confirmed = true
                    }
                } else {
                    let response = try await operation.service.change(action, input: input)
                    try operation.check(id)
                    if case .saved = response { confirmed = true }
                }
            } catch {
                if operation.active(id), !(error is CancellationError) { pending = false }
                throw error
            }
            let target = input.email
            input = SecurityInput()
            input.email = target
            if action == .setup {
                draft.setup = nil
                draft.unavailable = !confirmed
            }
            operation.finishWrite()
            if confirmed { operation.success() }
            try await reconcile(id)
        }
    }

    func retry() {
        guard pending else { return }
        operation.run(writing: false) { [self] id in try await reconcile(id) }
    }

    private func reconcile(_ id: UUID) async throws {
        do {
            switch action {
            case .password:
                // Passwords cannot be read back. Never replay an uncertain change.
                try operation.auth.endPasswordSession(operation.service.snapshot)
                passwordEnded?(confirmed)
                return
            case .email:
                if refreshed == nil {
                    let profile = try await operation.service.profile()
                    try operation.check(id)
                    guard profile.email?.lowercased() == input.email.lowercased() else {
                        throw AccountSettingsError.invalid
                    }
                    refreshed = profile
                }
                if let refreshed { try operation.auth.publish(refreshed, for: operation.service.snapshot) }
            default:
                if !confirmed {
                    let actual = try await operation.service.status()
                    try operation.check(id)
                    let expected: AuthenticatorType = action == .setup ? .totp : action == .enableEmail ? .email : .none
                    guard actual == expected else { throw AccountSettingsError.invalid }
                }
            }
            if !confirmed { operation.success() }
            pending = false
            finished = true
            if action == .setup || action == .disableTotp || action == .enableEmail { draft.reset() }
            if action == .setup && codes == nil { notice = .securityMissingCodes }
        } catch is CancellationError { throw CancellationError() } catch {
            try operation.check(id)
            operation.error = String(localized: syncMessage)
        }
    }
}
