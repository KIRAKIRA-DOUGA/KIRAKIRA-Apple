import Foundation
import Testing
@testable import KIRAKIRA

@Suite
@MainActor
struct SettingsPrivacyViewModelTests {
    @Test
    func initialLoadAndSameValueDoNotWrite() async {
        let service = MockPrivacyService()
        let model = SettingsPrivacyViewModel(service: service, session: MockPrivacySession())
        await model.load()
        #expect(model.editable)
        #expect(model.uniformVisibility == .public)
        model.selectAll(.public)
        await model.waitForSave()
        #expect(service.savedValues.isEmpty)
        #expect(model.message == nil)
    }

    @Test

    func initialLoadCancellationReturnsIdleAndRefreshCancellationRestoresContent() async {
        let service = MockPrivacyService()
        let model = SettingsPrivacyViewModel(service: service, session: MockPrivacySession())
        service.loadHandler = { _ in throw CancellationError() }
        await model.load()
        #expect(model.state == .idle)
        #expect(model.message == nil)
        service.loadHandler = { _ in PrivacyTestSupport.settings() }
        await model.load()
        service.loadHandler = { _ in throw CancellationError() }
        await model.load()
        #expect(model.state == .success(PrivacyTestSupport.settings()))
        #expect(model.message == nil)
    }

    @Test

    func refreshFailureKeepsConfirmedValues() async {
        let service = MockPrivacyService()
        let model = SettingsPrivacyViewModel(service: service, session: MockPrivacySession())
        await model.load()
        service.loadHandler = { _ in throw URLError(.notConnectedToInternet) }
        await model.load()
        #expect(model.state == .success(PrivacyTestSupport.settings()))
        #expect(model.message != nil)
        #expect(model.editable)
    }

    @Test

    func initialFailureHasRetryableError() async {
        let service = MockPrivacyService()
        service.loadHandler = { _ in throw URLError(.notConnectedToInternet) }
        let model = SettingsPrivacyViewModel(service: service, session: MockPrivacySession())
        await model.load()
        #expect(model.state.errorMessage != nil)
        #expect(!model.editable)
        service.loadHandler = { _ in PrivacyTestSupport.settings() }
        await model.load()
        #expect(model.editable)
    }

    @Test

    func singleSelectionBatchAndResetUseOneSaveEach() async {
        let service = MockPrivacyService()
        let model = SettingsPrivacyViewModel(service: service, session: MockPrivacySession())
        await model.load()
        model.setVisibility(.private, for: .birthday)
        await model.waitForSave()
        #expect(model.values[.birthday] == .private)
        #expect(model.uniformVisibility == nil)
        #expect(model.savedMessage)
        model.selectAll(.following)
        await model.waitForSave()
        #expect(model.uniformVisibility == .following)
        model.requestReset()
        #expect(model.confirmReset)
        // The presentation binding can be dismissed before the confirmed action executes.
        model.confirmReset = false
        model.reset()
        await model.waitForSave()
        #expect(model.values == PrivacyTestSupport.values())
        #expect(!model.canReset)
        #expect(service.savedValues.count == 3)
    }

    @Test

    func sameSingleSelectionDoesNotWrite() async {
        let service = MockPrivacyService()
        let model = SettingsPrivacyViewModel(service: service, session: MockPrivacySession())
        await model.load()
        model.setVisibility(.public, for: .age)
        await model.waitForSave()
        #expect(service.savedValues.isEmpty)
        #expect(model.message == nil)
    }

    @Test

    func saveExcludesOtherSavesRefreshAndSuccessUntilConfirmed() async {
        let gate = PrivacyAsyncGate<PrivacySaveResult>()
        let service = MockPrivacyService()
        service.saveHandler = { _, _, _ in try await gate.value() }
        let model = SettingsPrivacyViewModel(service: service, session: MockPrivacySession())
        await model.load()
        model.selectAll(.private)
        await gate.waitUntilStarted()
        #expect(model.busy)
        #expect(!model.editable)
        #expect(model.message == nil)
        model.selectAll(.following)
        model.requestReset()
        await model.load()
        #expect(!model.confirmReset)
        #expect(service.loadCount == 1)
        #expect(service.savedValues.count == 1)
        gate.resume(.success(.confirmed(PrivacyTestSupport.settings(visibility: .private))))
        await model.waitForSave()
        #expect(!model.busy)
        #expect(model.savedMessage)
    }

    @Test

    func definiteSaveFailureRollsBack() async {
        let service = MockPrivacyService()
        service.saveHandler = { _, _, _ in throw PrivacySettingsError.rejected }
        let model = SettingsPrivacyViewModel(service: service, session: MockPrivacySession())
        await model.load()
        model.selectAll(.private)
        await model.waitForSave()
        #expect(model.values == PrivacyTestSupport.values())
        #expect(model.editable)
        #expect(model.message != nil)
        #expect(!model.savedMessage)
    }

    @Test

    func unconfirmedWriteBlocksEditingAndReadUsesActualServerValues() async {
        let service = MockPrivacyService()
        service.saveHandler = { _, _, _ in .unconfirmed }
        let model = SettingsPrivacyViewModel(service: service, session: MockPrivacySession())
        await model.load()
        service.loadHandler = { _ in throw URLError(.timedOut) }
        model.selectAll(.private)
        await model.waitForSave()
        #expect(model.confirmationPending)
        #expect(model.showConfirmationError)
        #expect(!model.editable)
        #expect(model.message == nil)
        model.selectAll(.following)
        #expect(service.savedValues.count == 1)
        service.loadHandler = { _ in throw URLError(.timedOut) }
        await model.load()
        #expect(model.confirmationPending)
        service.loadHandler = { _ in PrivacyTestSupport.settings(visibility: .following) }
        await model.load()
        #expect(!model.confirmationPending)
        #expect(model.editable)
        #expect(model.uniformVisibility == .following)
        #expect(service.savedValues.count == 1)
    }

    @Test

    func cancelledSaveIsPendingWithoutCancelledMessage() async {
        let service = MockPrivacyService()
        service.saveHandler = { _, _, _ in throw CancellationError() }
        let model = SettingsPrivacyViewModel(service: service, session: MockPrivacySession())
        await model.load()
        model.selectAll(.private)
        await model.waitForSave()
        #expect(model.confirmationPending)
        #expect(model.message == nil)
        #expect(!model.busy)
    }

    @Test

    func unauthorizedClearsDataAndStopsEditing() async {
        let service = MockPrivacyService()
        let model = SettingsPrivacyViewModel(service: service, session: MockPrivacySession())
        await model.load()
        service.saveHandler = { _, _, _ in throw PrivacySettingsError.unauthorized }
        model.selectAll(.private)
        await model.waitForSave()
        #expect(model.requiresSignIn)
        #expect(!model.editable)
        #expect(model.values.isEmpty)
        #expect(model.state.value == nil)
        #expect(model.message == nil)
    }

    @Test

    func hTTP200ReadAuthenticationFailureClearsDataAndStopsFurtherLoads() async {
        for initiallyLoaded in [false, true] {
            let transport = MockPrivacyTransport()
            let service = PrivacySettingsService(transport: transport)
            let model = SettingsPrivacyViewModel(service: service, session: MockPrivacySession())
            if initiallyLoaded { await model.load() }
            transport.readHandler = { _ in
                try PrivacyTestSupport.decode([
                    "success": false,
                    "message": "获取用户个性设置失败，用户验证时未通过"
                ])
            }
            await model.load()
            #expect(model.requiresSignIn)
            #expect(!model.editable)
            #expect(model.values.isEmpty)
            #expect(model.state == .idle)
            #expect(!model.busy)
            #expect(model.message == nil)
            let readCount = transport.reads.count
            await model.load()
            #expect(transport.reads.count == readCount)
        }
    }

    @Test

    func hTTP200SaveAuthenticationFailureClearsDataInsteadOfRestoringEditing() async {
        let transport = MockPrivacyTransport()
        let service = PrivacySettingsService(transport: transport)
        let model = SettingsPrivacyViewModel(service: service, session: MockPrivacySession())
        await model.load()
        transport.updateHandler = { _, _ in
            try PrivacyTestSupport.decode([
                "success": false,
                "message": "更新或创建用户设置失败，非法用户！"
            ])
        }
        model.selectAll(.private)
        await model.waitForSave()
        #expect(model.requiresSignIn)
        #expect(!model.editable)
        #expect(model.values.isEmpty)
        #expect(model.state == .idle)
        #expect(!model.busy)
        #expect(!model.confirmationPending)
        #expect(!model.savedMessage)
        #expect(model.message == nil)
        model.selectAll(.following)
        #expect(transport.updates.count == 1)
    }

    @Test

    func readAtoBtoAIgnoresLateResponse() async {
        let gate = PrivacyAsyncGate<PrivacySettings>()
        let service = MockPrivacyService()
        let session = MockPrivacySession()
        let model = SettingsPrivacyViewModel(service: service, session: session)
        service.loadHandler = { _ in try await gate.value() }
        let oldRead = Task { await model.load() }
        await gate.waitUntilStarted()
        session.transition(to: PrivacyTestSupport.credentials(uid: 2, uuid: "test-session-b"))
        model.synchronizeSession()
        #expect(model.values.isEmpty)
        session.transition(to: PrivacyTestSupport.credentials())
        service.loadHandler = { _ in PrivacyTestSupport.settings(visibility: .following) }
        await model.load()
        gate.resume(.success(PrivacyTestSupport.settings(visibility: .private)))
        await oldRead.value
        #expect(model.uniformVisibility == .following)
        #expect(model.revision == session.sessionID)
    }

    @Test

    func oldSaveCannotClearNewSessionsBusyOrShowSuccess() async {
        let oldGate = PrivacyAsyncGate<PrivacySaveResult>()
        let newGate = PrivacyAsyncGate<PrivacySaveResult>()
        let service = MockPrivacyService()
        let session = MockPrivacySession()
        let model = SettingsPrivacyViewModel(service: service, session: session)
        await model.load()
        service.saveHandler = { _, _, _ in try await oldGate.value() }
        model.selectAll(.private)
        await oldGate.waitUntilStarted()
        let oldSaveFinished = model.saveTask
        session.transition(to: PrivacyTestSupport.credentials(uid: 2, uuid: "test-session-b"))
        await model.load()
        service.saveHandler = { _, _, _ in try await newGate.value() }
        model.selectAll(.following)
        await newGate.waitUntilStarted()
        oldGate.resume(.success(.confirmed(PrivacyTestSupport.settings(visibility: .private))))
        await oldSaveFinished?.value
        #expect(model.isSaving)
        #expect(model.message == nil)
        newGate.resume(.success(.confirmed(PrivacyTestSupport.settings(uid: 2, visibility: .following))))
        await model.waitForSave()
        #expect(!model.busy)
        #expect(model.state.value?.uid == 2)
        #expect(model.uniformVisibility == .following)
    }

    @Test

    func disappearCancelsWriteAndSuppressesLateFeedback() async {
        let gate = PrivacyAsyncGate<PrivacySaveResult>()
        let service = MockPrivacyService()
        let model = SettingsPrivacyViewModel(service: service, session: MockPrivacySession())
        await model.load()
        service.saveHandler = { _, _, _ in try await gate.value() }
        model.selectAll(.private)
        await gate.waitUntilStarted()
        let finished = model.saveTask
        model.disappear()
        #expect(model.confirmationPending)
        #expect(!model.busy)
        gate.resume(.success(.confirmed(PrivacyTestSupport.settings(visibility: .private))))
        await finished?.value
        #expect(model.message == nil)
        await model.load()
        #expect(model.uniformVisibility == .public)
        #expect(model.editable)
    }

    @Test

    func cancelledRefreshDoesNotSurfaceRacingNetworkFailure() async {
        let service = MockPrivacyService()
        let gate = PrivacyAsyncGate<PrivacySettings>()
        let model = SettingsPrivacyViewModel(service: service, session: MockPrivacySession())
        await model.load()
        service.loadHandler = { _ in try await gate.value() }
        let refresh = Task { await model.load() }
        await gate.waitUntilStarted()
        refresh.cancel()
        gate.resume(.failure(URLError(.timedOut)))
        await refresh.value
        #expect(model.state == .success(PrivacyTestSupport.settings()))
        #expect(model.message == nil)
    }

    @Test

    func disappearReappearInSameSessionIgnoresOldRead() async {
        let service = MockPrivacyService()
        let gate = PrivacyAsyncGate<PrivacySettings>()
        let model = SettingsPrivacyViewModel(service: service, session: MockPrivacySession())
        service.loadHandler = { _ in try await gate.value() }
        let oldRead = Task { await model.load() }
        await gate.waitUntilStarted()
        model.disappear()
        service.loadHandler = { _ in PrivacyTestSupport.settings(visibility: .following) }
        await model.load()
        gate.resume(.success(PrivacyTestSupport.settings(visibility: .private)))
        await oldRead.value
        #expect(model.uniformVisibility == .following)
        #expect(model.editable)
    }

    @Test

    func cancelledWriteWithRacingFailureStaysPendingWithoutMessage() async {
        let service = MockPrivacyService()
        let gate = PrivacyAsyncGate<PrivacySaveResult>()
        let model = SettingsPrivacyViewModel(service: service, session: MockPrivacySession())
        await model.load()
        service.saveHandler = { _, _, _ in try await gate.value() }
        model.selectAll(.private)
        await gate.waitUntilStarted()
        model.saveTask?.cancel()
        gate.resume(.failure(URLError(.timedOut)))
        await model.waitForSave()
        #expect(model.confirmationPending)
        #expect(model.message == nil)
        #expect(!model.isSaving)
    }

    @Test

    func unconfirmedSaveAutomaticallyReadsOnceAndConfirmsMatchingValues() async {
        let service = MockPrivacyService()
        let gate = PrivacyAsyncGate<PrivacySettings>()
        let model = SettingsPrivacyViewModel(service: service, session: MockPrivacySession())
        await model.load()
        service.saveHandler = { _, _, _ in .unconfirmed }
        service.loadHandler = { _ in try await gate.value() }
        model.selectAll(.private)
        await gate.waitUntilStarted()
        #expect(!model.isSaving)
        #expect(model.isConfirmingSave)
        #expect(model.confirmationPending)
        #expect(!model.editable)
        #expect(!model.saveSucceeded)
        #expect(!model.showConfirmationError)
        #expect(model.message == nil)
        #expect(model.state.value == PrivacyTestSupport.settings())
        #expect(model.values == PrivacyTestSupport.values(.private))
        gate.resume(.success(PrivacyTestSupport.settings(visibility: .private)))
        await model.waitForSave()
        #expect(!model.isConfirmingSave)
        #expect(!model.confirmationPending)
        #expect(model.saveSucceeded)
        #expect(model.editable)
        #expect(model.message == nil)
        #expect(service.loadCount == 2)
        #expect(service.savedValues.count == 1)
    }

    @Test

    func confirmationUsesActualValuesWithoutFalselyAcknowledgingSave() async {
        let service = MockPrivacyService()
        let model = SettingsPrivacyViewModel(service: service, session: MockPrivacySession())
        await model.load()
        service.saveHandler = { _, _, _ in .unconfirmed }
        service.loadHandler = { _ in PrivacyTestSupport.settings(visibility: .following) }
        model.selectAll(.private)
        await model.waitForSave()
        #expect(model.uniformVisibility == .following)
        #expect(model.editable)
        #expect(!model.confirmationPending)
        #expect(!model.saveSucceeded)
        #expect(!model.showConfirmationError)
        #expect(service.loadCount == 2)
        #expect(service.savedValues.count == 1)
    }

    @Test

    func confirmationAlertCanBeDismissedAndReadRetriesNeverResave() async {
        let service = MockPrivacyService()
        let model = SettingsPrivacyViewModel(service: service, session: MockPrivacySession())
        await model.load()
        service.saveHandler = { _, _, _ in .unconfirmed }
        service.loadHandler = { _ in throw URLError(.timedOut) }
        model.selectAll(.private)
        await model.waitForSave()
        #expect(model.showConfirmationError)
        #expect(model.message == nil)
        #expect(model.state.value == PrivacyTestSupport.settings())
        model.showConfirmationError = false
        #expect(model.confirmationPending)
        #expect(!model.editable)
        model.selectAll(.following)
        model.retryConfirmation()
        model.retryConfirmation()
        await model.waitForSave()
        #expect(model.showConfirmationError)
        #expect(model.confirmationPending)
        #expect(model.message == nil)
        #expect(service.loadCount == 3)
        #expect(service.savedValues.count == 1)
        service.loadHandler = { _ in PrivacyTestSupport.settings(visibility: .private) }
        model.retryConfirmation()
        await model.waitForSave()
        #expect(!model.showConfirmationError)
        #expect(model.saveSucceeded)
        #expect(model.editable)
        #expect(service.loadCount == 4)
        #expect(service.savedValues.count == 1)
    }

    @Test
    func leavingCancelsQueuedAndInFlightConfirmationRetries() async throws {
        let service = MockPrivacyService()
        let model = SettingsPrivacyViewModel(service: service, session: MockPrivacySession())
        await model.load()
        service.saveHandler = { _, _, _ in .unconfirmed }
        service.loadHandler = { _ in throw URLError(.timedOut) }
        model.selectAll(.private)
        await model.waitForSave()

        model.retryConfirmation()
        let queued = try #require(model.saveTask)
        model.disappear()
        await queued.value
        #expect(queued.isCancelled)
        #expect(service.loadCount == 2)
        #expect(model.confirmationPending)

        let oldGate = PrivacyAsyncGate<PrivacySettings>()
        service.loadHandler = { _ in try await oldGate.value() }
        model.retryConfirmation()
        let old = try #require(model.saveTask)
        await oldGate.waitUntilStarted()
        model.disappear()
        #expect(old.isCancelled)
        #expect(!model.isConfirmingSave)
        let newGate = PrivacyAsyncGate<PrivacySettings>()
        service.loadHandler = { _ in try await newGate.value() }
        model.retryConfirmation()
        await newGate.waitUntilStarted()
        oldGate.resume(.success(PrivacyTestSupport.settings(visibility: .private)))
        await old.value
        #expect(model.isConfirmingSave && !model.isSaving)
        #expect(model.saveTask != nil)
        #expect(!model.saveSucceeded && !model.showConfirmationError)
        newGate.resume(.success(PrivacyTestSupport.settings(visibility: .following)))
        await model.waitForSave()
        #expect(model.uniformVisibility == .following)
        #expect(model.editable && !model.saveSucceeded)
        #expect(service.loadCount == 4)
        #expect(service.savedValues.count == 1)
    }

    @Test
    func sessionChangeCancelsButtonRetryAndDiscardsItsFeedback() async throws {
        let service = MockPrivacyService()
        let session = MockPrivacySession()
        let model = SettingsPrivacyViewModel(service: service, session: session)
        await model.load()
        service.saveHandler = { _, _, _ in .unconfirmed }
        service.loadHandler = { _ in throw URLError(.timedOut) }
        model.selectAll(.private)
        await model.waitForSave()
        let gate = PrivacyAsyncGate<PrivacySettings>()
        service.loadHandler = { _ in try await gate.value() }
        model.retryConfirmation()
        let retry = try #require(model.saveTask)
        await gate.waitUntilStarted()
        session.transition(to: PrivacyTestSupport.credentials(uid: 2, uuid: "test-session-b"))
        model.synchronizeSession()
        #expect(retry.isCancelled)
        service.loadHandler = { _ in PrivacyTestSupport.settings(uid: 2, visibility: .following) }
        await model.load()
        gate.resume(.failure(URLError(.timedOut)))
        await retry.value
        #expect(model.state.value?.uid == 2)
        #expect(!model.showConfirmationError && !model.confirmationPending)
        #expect(model.message == nil)
        #expect(service.loadCount == 4)
        #expect(service.savedValues.count == 1)
    }

    @Test

    func cancelledConfirmationPreservesPendingAndSuppressesAlert() async {
        let service = MockPrivacyService()
        let gate = PrivacyAsyncGate<PrivacySettings>()
        let model = SettingsPrivacyViewModel(service: service, session: MockPrivacySession())
        await model.load()
        service.saveHandler = { _, _, _ in .unconfirmed }
        service.loadHandler = { _ in try await gate.value() }
        model.selectAll(.private)
        await gate.waitUntilStarted()
        model.saveTask?.cancel()
        gate.resume(.failure(URLError(.timedOut)))
        await model.waitForSave()
        #expect(!model.isConfirmingSave)
        #expect(model.confirmationPending)
        #expect(!model.showConfirmationError)
        #expect(!model.saveSucceeded)
        #expect(model.message == nil)
        #expect(model.state.value != nil)
    }

    @Test

    func leavingDuringConfirmationIgnoresLateResponseAndCanReadOnReturn() async {
        let service = MockPrivacyService()
        let gate = PrivacyAsyncGate<PrivacySettings>()
        let model = SettingsPrivacyViewModel(service: service, session: MockPrivacySession())
        await model.load()
        service.saveHandler = { _, _, _ in .unconfirmed }
        service.loadHandler = { _ in try await gate.value() }
        model.selectAll(.private)
        await gate.waitUntilStarted()
        let finished = model.saveTask
        model.disappear()
        #expect(!model.isConfirmingSave)
        #expect(!model.isSaving)
        #expect(model.confirmationPending)
        service.loadHandler = { _ in PrivacyTestSupport.settings(visibility: .following) }
        await model.load()
        gate.resume(.success(PrivacyTestSupport.settings(visibility: .private)))
        await finished?.value
        #expect(model.uniformVisibility == .following)
        #expect(!model.saveSucceeded)
        #expect(!model.showConfirmationError)
        #expect(model.editable)
    }

    @Test

    func sessionTransitionDuringConfirmationSuppressesOldFeedback() async {
        let service = MockPrivacyService()
        let session = MockPrivacySession()
        let gate = PrivacyAsyncGate<PrivacySettings>()
        let model = SettingsPrivacyViewModel(service: service, session: session)
        await model.load()
        service.saveHandler = { _, _, _ in .unconfirmed }
        service.loadHandler = { _ in try await gate.value() }
        model.selectAll(.private)
        await gate.waitUntilStarted()
        let finished = model.saveTask
        session.transition(to: PrivacyTestSupport.credentials(uid: 2, uuid: "test-session-b"))
        model.synchronizeSession()
        service.loadHandler = { _ in PrivacyTestSupport.settings(uid: 2, visibility: .following) }
        await model.load()
        gate.resume(.success(PrivacyTestSupport.settings(visibility: .private)))
        await finished?.value
        #expect(model.state.value?.uid == 2)
        #expect(model.uniformVisibility == .following)
        #expect(!model.isConfirmingSave)
        #expect(!model.confirmationPending)
        #expect(!model.saveSucceeded)
        #expect(!model.showConfirmationError)
        #expect(model.message == nil)
    }

    @Test

    func realServiceMissingUIDHasOneReadOnlyConfirmationOutsideSaving() async throws {
        for actual: PrivacyVisibility? in [.private, .following, nil] {
            let transport = MockPrivacyTransport()
            let gate = PrivacyAsyncGate<PrivacySettingsResponseDTO>()
            let model = SettingsPrivacyViewModel(
                service: PrivacySettingsService(transport: transport),
                session: MockPrivacySession()
            )
            await model.load()
            transport.updateHandler = { _, _ in try PrivacyTestSupport.response(uid: nil, visibility: .private) }
            transport.readHandler = { _ in try await gate.value() }
            model.selectAll(.private)
            await gate.waitUntilStarted()
            #expect(!model.isSaving)
            #expect(model.isConfirmingSave)
            #expect(transport.updates.count == 1)
            #expect(transport.reads.count == 2)
            #expect(transport.updates.first?.1 == transport.reads.last)
            if let actual {
                gate.resume(.success(try PrivacyTestSupport.response(visibility: actual)))
            } else {
                gate.resume(.failure(URLError(.timedOut)))
            }
            await model.waitForSave()
            #expect(transport.updates.count == 1)
            #expect(transport.reads.count == 2)
            #expect(!model.isConfirmingSave)
            #expect(model.showConfirmationError == (actual == nil))
            #expect(model.confirmationPending == (actual == nil))
            #expect(model.saveSucceeded == (actual == .private))
            #expect(model.uniformVisibility == (actual ?? .private))
            #expect(model.message == nil)
        }
    }

    @Test

    func realServiceConfirmationUnauthorizedClearsData() async {
        let transport = MockPrivacyTransport()
        let model = SettingsPrivacyViewModel(
            service: PrivacySettingsService(transport: transport),
            session: MockPrivacySession()
        )
        await model.load()
        transport.updateHandler = { _, _ in try PrivacyTestSupport.response(uid: nil, visibility: .private) }
        transport.readHandler = { _ in
            try PrivacyTestSupport.decode([
                "success": false,
                "message": "获取用户个性设置失败，用户验证时未通过"
            ])
        }
        model.selectAll(.private)
        await model.waitForSave()
        #expect(model.requiresSignIn)
        #expect(model.values.isEmpty)
        #expect(!model.confirmationPending)
        #expect(!model.showConfirmationError)
        #expect(!model.saveSucceeded)
        #expect(!model.isSaving)
        #expect(!model.isConfirmingSave)
        #expect(transport.updates.count == 1)
        #expect(transport.reads.count == 2)
    }

    @Test

    func cancelledBeforeSaveStartsDoesNotSendRequest() async {
        let service = MockPrivacyService()
        let model = SettingsPrivacyViewModel(service: service, session: MockPrivacySession())
        await model.load()
        model.selectAll(.private)
        model.saveTask?.cancel()
        await model.waitForSave()
        #expect(service.savedValues.isEmpty)
        #expect(!model.isSaving)
        #expect(!model.isConfirmingSave)
        #expect(!model.showConfirmationError)
        #expect(model.message == nil)
    }

    @Test

    func guestAndSessionChangeClearPresentationsAndValues() async {
        let service = MockPrivacyService()
        let session = MockPrivacySession()
        let model = SettingsPrivacyViewModel(service: service, session: session)
        await model.load()
        session.transition(to: nil)
        #expect(!model.isCurrentSession)
        model.synchronizeSession()
        #expect(!model.confirmReset)
        #expect(model.values.isEmpty)
        await model.load()
        #expect(service.loadCount == 1)
        #expect(!model.isSignedIn)
    }
}
