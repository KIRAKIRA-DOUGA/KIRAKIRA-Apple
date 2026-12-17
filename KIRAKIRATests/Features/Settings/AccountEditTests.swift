import Foundation
import Testing

@testable import KIRAKIRA

@Suite @MainActor
struct AccountEditTests {
    private let suite = UUID().uuidString
    private let defaults: UserDefaults
    private let store: AuthTestCredentialStore
    private let auth: AuthManager
    private let api = AuthTestAPIService()
    private let profile =
        #"{"success":true,"result":{"uid":1,"uuid":"test-session-a","username":"sample","userNickname":"Original","gender":"custom","label":[{"id":4,"labelName":"test"}]}}"#
    private let success = #"{"success":true}"#

    init() {
        defaults = UserDefaults(suiteName: suite)!
        store = AuthTestCredentialStore(accounts: [
            UserAccount(credentials: PrivacyTestSupport.credentials()),
            UserAccount(credentials: PrivacyTestSupport.credentials(uid: 2, uuid: "second")),
        ])
        auth = AuthManager(apiService: api, credentialStore: store, defaults: defaults)
    }

    private func editor() async -> SettingsProfileViewModel {
        let model = SettingsProfileViewModel(auth: auth, api: api)
        let read = Task { await model.load() }
        await reply(0, profile)
        await read.value
        model.draft?.userNickname = "Edited"
        return model
    }

    private func reply(_ index: Int, _ body: String) async {
        await api.waitForRequests(index + 1)
        await api.respond(to: index, json: body)
    }

    @Test func uncertainProfileOnlyReadsUntilMatchingAndDoesNotRepeatSave() async {
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = await editor()
        #expect(model.draft?.gender == "custom")
        #expect(model.draft?.label.first?.id == 4)
        model.save()
        model.save()
        await api.waitForRequests(2)
        await api.fail(at: 1, with: URLError(.timedOut))
        await reply(2, profile)
        await model.operation.task?.value
        #expect(model.pending != nil && model.operation.error != nil)
        #expect(model.operation.successes == 0)
        model.operation.error = nil
        model.save()
        model.retry()
        await reply(3, #"{"success":false}"#)
        await model.operation.task?.value
        #expect(model.operation.error != nil)
        model.retry()
        await reply(4, profile.replacingOccurrences(of: "Original", with: "Edited"))
        await model.operation.task?.value
        #expect(model.finished && model.operation.successes == 1)
        #expect(auth.currentAccount?.userNickname == "Edited")
        #expect(await api.paths == ["/user/self", "/user/update/info", "/user/self", "/user/self", "/user/self"])
    }

    @Test func rejectedProfileKeepsDraftAndAllowsCorrection() async {
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = await editor()
        model.save()
        await reply(1, #"{"success":false}"#)
        await model.operation.task?.value
        #expect(model.pending == nil && model.dirty && !model.finished)
        #expect(model.operation.error != nil)
        #expect(await api.requestCount == 2)
    }

    @Test func cancelledQueuedSaveAndLateReadCannotPublish() async {
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = await editor()
        model.save()
        let queued = model.operation.task
        model.operation.cancel()
        await queued?.value
        #expect(await api.requestCount == 1)
        model.save()
        await reply(1, success)
        await api.waitForRequests(3)
        #expect(!model.operation.writing && model.operation.busy)
        let old = model.operation.task
        model.operation.cancel()
        model.retry()
        await api.waitForRequests(4)
        await reply(2, profile)
        await old?.value
        #expect(model.operation.busy && model.operation.error == nil)
        auth.switchAccount(to: "second")
        await reply(3, profile.replacingOccurrences(of: "Original", with: "Edited"))
        await model.operation.task?.value
        #expect(!model.finished && store.saveAttempts == 0)
    }

    @Test func switchOnlyPublishesVerifiedAndPersistedIdentity() async throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        let target = auth.accounts[1]
        let original = auth.session.snapshot
        for index in 0...2 {
            store.shouldFailSaving = index == 1
            let task = Task { try await auth.verifyAndSwitch(to: target) }
            await reply(
                index, index == 0 ? profile : #"{"success":true,"result":{"uid":2,"uuid":"second","username":"other"}}"#
            )
            if index < 2 {
                await #expect(throws: (any Error).self) { try await task.value }
                #expect(auth.session.snapshot == original)
            } else {
                try await task.value
                #expect(auth.currentAccount?.username == "other")
            }
        }
    }

    @Test func switchNetworkFailurePreservesTokenButExplicitExpiryRequiresLogin() async {
        defer { defaults.removePersistentDomain(forName: suite) }
        let target = auth.accounts[1]
        let original = auth.session.snapshot
        let first = Task { try await auth.verifyAndSwitch(to: target) }
        await api.waitForRequests(1)
        await api.fail(at: 0, with: URLError(.timedOut))
        _ = await first.result
        #expect(auth.accounts[1] == target)
        let second = Task { try await auth.verifyAndSwitch(to: target) }
        await reply(1, #"{"success":false,"message":"通过 UUID 获取用户信息时失败，用户的 token 校验未通过，非法用户！"} "#)
        _ = await second.result
        #expect(auth.accounts[1].credentials.token.isEmpty)
        auth.switchAccount(to: target.id)
        #expect(auth.session.snapshot == original)
    }

    @Test func passwordTimeoutDoesNotReportSuccessOrRevokeOtherAccounts() async {
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = SettingsSecurityViewModel(action: .password, factor: .none, auth: auth, api: api)
        var confirmed: Bool?
        model.passwordEnded = { confirmed = $0 }
        model.input = SecurityInput(
            password: "fixture-old", replacement: "fixture-new", repeated: "fixture-new", code: "123456")
        model.submit()
        model.submit()
        await api.waitForRequests(1)
        await api.fail(at: 0, with: URLError(.timedOut))
        await model.operation.task?.value
        #expect(confirmed == false && model.operation.successes == 0)
        #expect(!auth.isAuthenticated && auth.accounts.map(\.id) == ["second"])
        #expect(await api.paths == ["/user/update/password"])
    }

    @Test func emailSyncFailureCanRetryWithoutResubmittingCredentials() async {
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = SettingsSecurityViewModel(action: .email, factor: .none, auth: auth, api: api)
        model.input = SecurityInput(
            password: "fixture", email: "other@example.invalid", code: "123456", newCode: "234567")
        let revision = auth.session.snapshot.id
        model.submit()
        await reply(0, success)
        await reply(1, profile)
        await model.operation.task?.value
        #expect(model.pending && !model.finished && model.input.password.isEmpty)
        model.retry()
        await reply(2, #"{"success":true,"result":{"uid":1,"uuid":"test-session-a","email":"other@example.invalid"}}"#)
        await model.operation.task?.value
        #expect(model.finished && auth.credentials?.email == "other@example.invalid")
        #expect(auth.session.snapshot.id == revision)
        #expect(await api.paths == ["/user/update/email", "/user/self", "/user/self"])
    }

    @Test func uncertainBindingRequiresAnActualEnabledFactor() async {
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = SettingsSecurityViewModel(action: .enableEmail, factor: .none, auth: auth, api: api)
        model.submit()
        await reply(0, "malformed")
        await reply(1, #"{"success":false,"have2FA":false}"#)
        await model.operation.task?.value
        #expect(model.pending && !model.finished && model.operation.successes == 0)
        model.submit()
        model.retry()
        await reply(2, #"{"success":true,"have2FA":true,"type":"email"}"#)
        await model.operation.task?.value
        #expect(model.finished && model.operation.successes == 1)
        #expect(
            await api.paths == [
                "/user/createEmailAuthenticator", "/user/checkUserHave2FAByUUID", "/user/checkUserHave2FAByUUID",
            ])
    }

    @Test func malformedOneTimeCodesDoNotReplayBinding() async {
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = SettingsSecurityViewModel(action: .setup, factor: .none, auth: auth, api: api)
        model.submit()
        await reply(0, #"{"success":true,"result":{"otpAuth":"otpauth://totp/test?secret=FAKE"}}"#)
        await model.operation.task?.value
        #expect(model.setup?.secret == "FAKE")
        model.input.code = "123456"
        model.submit()
        await reply(1, #"{"success":true,"result":{"backupCode":42}}"#)
        await model.operation.task?.value
        model.submit()
        #expect(model.finished && model.setup == nil && model.codes == nil && model.notice != nil)
        #expect(await api.requestCount == 2)
    }

    @Test func searchFiltersGuestItemsAndFindsNestedSettings() {
        defer { defaults.removePersistentDomain(forName: suite) }
        let profile = String(localized: .settingsProfile)
        #expect(SettingsSearchEntry.matches(profile, signedIn: true).contains { $0.id == .profile })
        #expect(!SettingsSearchEntry.matches(profile, signedIn: false).contains { $0.id == .profile })
        let query = String(localized: .securityChangePassword)
        #expect(SettingsSearchEntry.matches(query, signedIn: true).map(\.id) == [.security])
        #expect(SettingsSearchEntry.matches(query, signedIn: false).isEmpty)
        #expect(SettingsSearchEntry.matches(String(localized: .danmakuRegion), signedIn: false).map(\.id) == [.danmaku])
    }

    @Test func localPersistenceFailureRetriesOnlyPublication() async {
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = await editor()
        store.shouldFailSaving = true
        model.save()
        await reply(1, success)
        await reply(2, profile.replacingOccurrences(of: "Original", with: "Edited"))
        await model.operation.task?.value
        #expect(!model.finished && model.pending != nil && model.operation.successes == 1)
        #expect(auth.currentAccount?.userNickname == nil)
        store.shouldFailSaving = false
        model.retry()
        await model.operation.task?.value
        #expect(model.finished && model.operation.successes == 1)
        #expect(auth.currentAccount?.userNickname == "Edited")
        #expect(await api.requestCount == 3)
    }

    @Test func avatarUploadIsDeferredAndReusedWhenCorrectingARejectedDraft() async {
        defer { defaults.removePersistentDomain(forName: suite) }
        let uploader = MockAvatarUploader()
        let model = SettingsProfileViewModel(auth: auth, api: api, uploader: uploader)
        let read = Task { await model.load() }
        await reply(0, profile)
        await read.value
        model.jpeg = Data([1])
        #expect(await uploader.calls == 0)
        model.save()
        await reply(1, #"{"success":true,"userAvatarFilename":"fixture-avatar"}"#)
        await reply(2, #"{"success":false}"#)
        await model.operation.task?.value
        model.save()
        await reply(3, success)
        await reply(4, profile.replacingOccurrences(of: "\"uid\":1", with: "\"uid\":1,\"avatar\":\"fixture-avatar\""))
        await model.operation.task?.value
        #expect(await uploader.calls == 1)
        #expect(model.finished && auth.currentAccount?.avatar == "fixture-avatar")
        #expect(
            await api.paths == [
                "/user/self", "/user/avatar/preUpload", "/user/update/info", "/user/update/info", "/user/self",
            ])
    }

    @Test func accountChangeWhileVerifyingCannotActivateOldTarget() async {
        defer { defaults.removePersistentDomain(forName: suite) }
        let target = auth.accounts[1]
        let task = Task { try await auth.verifyAndSwitch(to: target) }
        await api.waitForRequests(1)
        auth.continueAsGuest()
        await reply(0, #"{"success":true,"result":{"uid":2,"uuid":"second"}}"#)
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(auth.currentAccount == nil && store.saveAttempts == 0)
    }

    @Test func noCodeOrSecretFromAnotherSession() async {
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = SettingsSecurityViewModel(action: .setup, factor: .none, auth: auth, api: api)
        model.submit()
        await api.waitForRequests(1)
        auth.switchAccount(to: "second")
        await reply(0, #"{"success":true,"result":{"otpAuth":"otpauth://totp/test?secret=FAKE"}}"#)
        await model.operation.task?.value
        #expect(model.setup == nil && model.operation.successes == 0 && model.operation.error == nil)
    }

    @Test func bindingDraftLivesOnlyWithinSecurityAndValidCodesAreAvailableOnce() async {
        defer { defaults.removePersistentDomain(forName: suite) }
        let draft = SecuritySetupDraft()
        let start = SettingsSecurityViewModel(action: .setup, factor: .none, auth: auth, api: api, draft: draft)
        start.submit()
        await reply(0, #"{"success":true,"result":{"otpAuth":"otpauth://totp/test?secret=FAKE"}}"#)
        await start.operation.task?.value
        let model = SettingsSecurityViewModel(action: .setup, factor: .none, auth: auth, api: api, draft: draft)
        #expect(model.setup != nil)
        model.input.code = "123456"
        model.submit()
        await reply(
            1,
            #"{"success":true,"result":{"backupCode":["FAKE01","FAKE02","FAKE03","FAKE04","FAKE05"],"recoveryCode":"FAKE01FAKE02FAKE03FAKE04"}}"#
        )
        await model.operation.task?.value
        #expect(model.codes?.valid == true && model.finished && draft.setup == nil)
        #expect(await api.paths == ["/user/createTotpAuthenticator", "/user/confirmUserTotpAuthenticator"])
    }

    @Test func passwordConfirmedButLocalRemovalFailedDoesNotRepeatWrite() async {
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = SettingsSecurityViewModel(action: .password, factor: .totp, auth: auth, api: api)
        var confirmed: Bool?
        model.passwordEnded = { confirmed = $0 }
        store.shouldFailSaving = true
        model.input = SecurityInput(
            password: "old-fixture", replacement: "new-fixture", repeated: "new-fixture", code: "123456")
        model.submit()
        await reply(0, success)
        await model.operation.task?.value
        #expect(confirmed == nil && model.pending && model.operation.error != nil)
        store.shouldFailSaving = false
        model.retry()
        await model.operation.task?.value
        #expect(confirmed == true && !auth.isAuthenticated && auth.accounts.count == 1)
        #expect(await api.requestCount == 1)
    }

    @Test func emailWizardKeepsTheNewCodeOnlyForItsAddress() async {
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = SettingsSecurityViewModel(action: .email, factor: .email, auth: auth, api: api)
        model.newEmail = model.email.uppercased()
        model.input.newCode = "123456"
        model.verifyIdentity()
        #expect(!model.verifying && !model.canContinue)
        model.newEmail = "replacement@example.invalid"
        #expect(model.input.newCode.isEmpty && !model.canContinue)
        model.input.newCode = "12345X"
        #expect(!model.canContinue)
        model.input.newCode = "123456"
        model.verifyIdentity()
        #expect(model.verifying && !model.canContinue)
        model.input.code = "654321"
        model.editDetails()
        #expect(!model.verifying && model.input.code.isEmpty && model.input.newCode == "123456")
        #expect(await api.requestCount == 0)
    }

    @Test func passwordWizardChecksTheDraftBeforeRequestingIdentityVerification() async {
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = SettingsSecurityViewModel(action: .password, factor: .totp, auth: auth, api: api)
        model.input = SecurityInput(password: "old", replacement: "old", repeated: "old")
        #expect(!model.canContinue)
        model.input.replacement = "replacement"
        model.verifyIdentity()
        #expect(!model.verifying)
        model.input.repeated = "replacement"
        model.verifyIdentity()
        #expect(model.verifying)
        model.submit()
        #expect(await api.requestCount == 0)
        model.input.code = "123456"
        model.submit()
        model.editDetails()
        #expect(model.verifying && model.operation.busy)
        await reply(0, #"{"success":false}"#)
        await model.operation.task?.value
        model.editDetails()
        #expect(!model.verifying && model.canContinue && model.input.code.isEmpty)
        #expect(await api.paths == ["/user/update/password"])
    }

    @Test func otpDeliveryUsesSeparateAddressesAndCooldowns() async {
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = SettingsSecurityViewModel(action: .email, factor: .email, auth: auth, api: api)
        model.input.email = "replacement@example.invalid"
        model.send(new: false)
        model.send(new: false)
        await reply(0, success)
        await model.operation.task?.value
        #expect(!model.canSend(new: false, now: .now))
        #expect(model.deliveryNotice(new: false) == .securityCodeSent)
        #expect(model.deliveryNotice(new: true) == nil)
        #expect(model.canSend(new: true, now: .now))
        model.send(new: true)
        await reply(1, success)
        await model.operation.task?.value
        #expect(!model.canSend(new: true, now: .now))
        #expect(model.canSend(new: true, now: .now.addingTimeInterval(61)))
        #expect(model.deliveryNotice(new: true) == .securityCodeSent)
        model.newEmail = "another@example.invalid"
        #expect(model.deliveryNotice(new: true) == nil)
        #expect(
            await api.paths == ["/user/sendGeneral2FAEmailVerificationCode", "/user/sendGeneralEmailVerificationCode"])
    }

    @Test func uncertainCodeDeliveryDoesNotCarryAcrossWizardSteps() async {
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = SettingsSecurityViewModel(action: .email, factor: .email, auth: auth, api: api)
        model.newEmail = "new@example.invalid"
        model.input.newCode = "123456"
        model.send(new: true)
        model.verifyIdentity()
        #expect(!model.verifying)
        await api.waitForRequests(1)
        await api.fail(at: 0, with: URLError(.timedOut))
        await model.operation.task?.value
        #expect(model.deliveryNotice(new: true) == .securityCodeUnknown)
        #expect(!model.canSend(new: true, now: .now))
        model.verifyIdentity()
        #expect(model.verifying && model.deliveryNotice(new: false) == nil)
        model.editDetails()
        model.send(new: true)
        #expect(!model.operation.busy)
        #expect(await api.requestCount == 1)
    }

    @Test func factorRemovalRequiresPasswordAndDoesNotAcceptRecoveryCode() async {
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = SettingsSecurityViewModel(action: .disableTotp, factor: .totp, auth: auth, api: api)
        model.input.code = "FAKE01"
        model.submit()
        #expect(!model.operation.busy)
        model.input.password = "fixture"
        model.input.code = "FAKE01FAKE02FAKE03FAKE04"
        model.submit()
        #expect(!model.operation.busy)
        model.input.code = "FAKE01"
        model.submit()
        await reply(0, #"{"success":false}"#)
        await model.operation.task?.value
        #expect(!model.finished && !model.pending && model.operation.error != nil)
        #expect(await api.paths == ["/user/deleteTotpAuthenticatorByTotpVerificationCodeController"])
    }

    @Test func uncertainSetupCannotBeRepeatedOnReentry() async {
        defer { defaults.removePersistentDomain(forName: suite) }
        let draft = SecuritySetupDraft()
        let model = SettingsSecurityViewModel(action: .setup, factor: .none, auth: auth, api: api, draft: draft)
        model.submit()
        await api.waitForRequests(1)
        await api.fail(at: 0, with: URLError(.timedOut))
        await model.operation.task?.value
        let reopened = SettingsSecurityViewModel(action: .setup, factor: .none, auth: auth, api: api, draft: draft)
        reopened.submit()
        #expect(reopened.setupLost && !reopened.operation.busy && reopened.setup == nil)
        #expect(await api.requestCount == 1)
    }
}
