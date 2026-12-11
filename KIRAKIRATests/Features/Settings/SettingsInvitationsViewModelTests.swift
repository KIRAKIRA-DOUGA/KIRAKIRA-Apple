import Foundation
import Testing
@testable import KIRAKIRA

@Suite
@MainActor
struct SettingsInvitationsViewModelTests {
    private func invitation(_ code: String = "KIRA-TEST-0001", used: Bool = false, time: TimeInterval = 1) -> Invitation {
        Invitation(code: code, createdAt: Date(timeIntervalSince1970: time), used: used)
    }

    @Test

    func loadSortsCountsAndFiltersWithoutAdditionalRequests() async {
        let service = MockInvitationService()
        let older = invitation()
        let newer = invitation("KIRA-TEST-0002", time: 2)
        let used = invitation("KIRA-TEST-0003", used: true, time: 3)
        service.loadHandler = { _ in [used, older, newer] }
        let model = SettingsInvitationsViewModel(service: service, session: MockInvitationSession())
        await model.load()
        #expect(model.invitations == [newer, older, used])
        #expect(model.unusedCount == 2)
        #expect(model.usedCount == 1)
        #expect(model.canCreate)
        model.filter = .unused
        #expect(model.visibleInvitations == [newer, older])
        model.filter = .used
        #expect(model.visibleInvitations == [used])
        model.filter = .all
        #expect(model.visibleInvitations.count == 3)
        #expect(service.reads.count == 1)
        #expect(model.canCopy(used))
    }

    @Test

    func creationSuccessFeedbackIsIndependentOfReadOnlySynchronization() async {
        let service = MockInvitationService()
        let session = MockInvitationSession()
        let model = SettingsInvitationsViewModel(service: service, session: session)
        await model.load()
        #expect(!model.creationSucceeded)
        let code = invitation()
        let readGate = InvitationAsyncGate<[Invitation]>()
        service.createHandler = { _ in .created(code) }
        service.loadHandler = { _ in try await readGate.value() }
        model.requestCreation()
        await readGate.waitUntilStarted()
        #expect(model.creationSucceeded)
        #expect(!model.isCreating, "Spinner must finish when POST succeeds, not after a later GET")
        readGate.resume(.failure(URLError(.timedOut)))
        await model.waitForOperations()
        #expect(model.creationSucceeded, "A failed sync must not turn a confirmed generation into a failure")
        service.loadHandler = { _ in [code] }
        await model.load()
        #expect(model.creationSucceeded)
        model.clearMessage()
        #expect(model.creationSucceeded, "Toast consumption must not consume the button feedback")

        let writeGate = InvitationAsyncGate<InvitationCreationResult>()
        service.createHandler = { _ in try await writeGate.value() }
        model.requestCreation()
        #expect(!model.creationSucceeded, "Each new attempt resets the previous completion")
        await writeGate.waitUntilStarted()
        writeGate.resume(.success(.coolingDown))
        await model.waitForOperations()
        #expect(!model.creationSucceeded)
    }

    @Test

    func coolingUnconfirmedFailedAndCancelledCreationNeverSignalSuccess() async {
        let service = MockInvitationService()
        let model = SettingsInvitationsViewModel(service: service, session: MockInvitationSession())
        await model.load()
        let handlers: [(Credentials) async throws -> InvitationCreationResult] = [
            { _ in .coolingDown },
            { _ in throw InvitationError.rejected },
            { _ in throw CancellationError() },
            { _ in .unconfirmed },
        ]
        for handler in handlers {
            service.createHandler = handler
            if model.confirmationPending {
                model.requestCreation()
                model.confirmCreation = false
                model.confirmCreate()
            } else {
                model.requestCreation()
            }
            await model.waitForOperations()
            #expect(!model.creationSucceeded)
            #expect(!model.isCreating)
        }
        #expect(service.creations.count == handlers.count)
    }

    @Test

    func sessionChangesDisappearanceAndUnauthorizedReadResetSuccessFeedback() async {
        let service = MockInvitationService()
        let session = MockInvitationSession()
        let model = SettingsInvitationsViewModel(service: service, session: session)
        let code = invitation()
        service.createHandler = { _ in .created(code) }
        for reset in 0..<3 {
            service.loadHandler = { _ in [] }
            await model.load()
            model.requestCreation()
            await model.waitForOperations()
            #expect(model.creationSucceeded)
            switch reset {
            case 0:
                model.disappear()
            case 1:
                session.transition(to: session.credentials)
                model.synchronizeSession()
            default:
                service.loadHandler = { _ in throw InvitationError.unauthorized }
                await model.load()
            }
            #expect(!model.creationSucceeded)
        }
    }

    @Test

    func emptyListIsLoadedAndCanGenerate() async {
        let model = SettingsInvitationsViewModel(service: MockInvitationService(), session: MockInvitationSession())
        await model.load()
        #expect(model.state == .success([]))
        #expect(model.canCreate)
        #expect(model.unusedCount == 0)
    }

    @Test

    func initialFailureRetriesAndDoesNotAllowGeneration() async {
        let service = MockInvitationService()
        service.loadHandler = { _ in throw URLError(.timedOut) }
        let model = SettingsInvitationsViewModel(service: service, session: MockInvitationSession())
        await model.load()
        #expect(model.state.errorMessage != nil)
        #expect(!model.showConfirmationError, "Initial load errors are not uncertain creation results")
        #expect(!model.canCreate)
        model.requestCreation()
        #expect(service.creations.isEmpty)
        service.loadHandler = { _ in [] }
        model.refresh()
        await model.waitForOperations()
        #expect(model.canCreate)
    }

    @Test

    func initialCancellationReturnsIdleAndRefreshCancellationRestoresContent() async {
        let service = MockInvitationService()
        let model = SettingsInvitationsViewModel(service: service, session: MockInvitationSession())
        service.loadHandler = { _ in throw CancellationError() }
        await model.load()
        #expect(model.state == .idle)
        #expect(model.message == nil)
        let code = invitation()
        service.loadHandler = { _ in [code] }
        await model.load()
        service.loadHandler = { _ in throw CancellationError() }
        await model.load()
        #expect(model.state == .success([code]))
        #expect(model.message == nil)
    }

    @Test

    func refreshPreservesContentAndExcludesGeneration() async {
        let service = MockInvitationService()
        let code = invitation()
        service.loadHandler = { _ in [code] }
        let model = SettingsInvitationsViewModel(service: service, session: MockInvitationSession())
        await model.load()
        let gate = InvitationAsyncGate<[Invitation]>()
        service.loadHandler = { _ in try await gate.value() }
        let read = Task { await model.load() }
        await gate.waitUntilStarted()
        #expect(model.invitations == [code])
        #expect(model.state.isRefreshing)
        #expect(!model.isCreating)
        #expect(!model.canCreate)
        model.requestCreation()
        await model.load()
        #expect(service.reads.count == 2)
        #expect(service.creations.isEmpty)
        gate.resume(.failure(URLError(.notConnectedToInternet)))
        await read.value
        #expect(model.state == .success([code]))
        #expect(model.message != nil)
        #expect(!model.showConfirmationError, "Ordinary refresh failure must not show the creation confirmation alert")
        #expect(model.canCreate)
    }

    @Test

    func cancelledReadIgnoresRacingNetworkFailure() async {
        let service = MockInvitationService()
        let model = SettingsInvitationsViewModel(service: service, session: MockInvitationSession())
        await model.load()
        let gate = InvitationAsyncGate<[Invitation]>()
        service.loadHandler = { _ in try await gate.value() }
        let read = Task { await model.load() }
        await gate.waitUntilStarted()
        read.cancel()
        gate.resume(.failure(URLError(.timedOut)))
        await read.value
        #expect(model.state == .success([]))
        #expect(model.message == nil)
    }

    @Test

    func creationExcludesDuplicateWritesAndReadsAndUsesCapturedCredentials() async {
        let service = MockInvitationService()
        let session = MockInvitationSession()
        let credentials = session.credentials
        let gate = InvitationAsyncGate<InvitationCreationResult>()
        service.createHandler = { _ in try await gate.value() }
        let model = SettingsInvitationsViewModel(service: service, session: session)
        await model.load()
        model.requestCreation()
        await gate.waitUntilStarted()
        #expect(model.isCreating)
        #expect(!model.canCreate)
        model.requestCreation()
        model.refresh()
        await model.load()
        #expect(service.creations.count == 1)
        #expect(service.reads.count == 1)
        #expect(service.creations.first == credentials)
        gate.resume(.success(.coolingDown))
        await model.waitForOperations()
        #expect(!model.busy)
        #expect(model.canCreate)
        #expect(!model.confirmationPending)
        #expect(model.message != nil)
        #expect(service.reads.count == 1)
    }

    @Test

    func confirmedCodeIsVisibleDuringReconciliationAndSurvivesStaleListAndReadFailure() async {
        let service = MockInvitationService()
        let model = SettingsInvitationsViewModel(service: service, session: MockInvitationSession())
        await model.load()
        let newCode = invitation()
        let readGate = InvitationAsyncGate<[Invitation]>()
        service.createHandler = { _ in .created(newCode) }
        service.loadHandler = { _ in try await readGate.value() }
        model.requestCreation()
        await readGate.waitUntilStarted()
        #expect(!model.isCreating, "Read-only synchronization must not protect dismissal")
        #expect(model.state.isRefreshing)
        #expect(model.invitations == [newCode])
        #expect(model.message != nil, "The success feedback must not be cleared by the follow-up read")
        readGate.resume(.success([]))
        await model.waitForOperations()
        #expect(model.invitations == [newCode])
        service.loadHandler = { _ in throw URLError(.timedOut) }
        await model.load()
        #expect(model.invitations == [newCode])
        let used = invitation(used: true)
        service.loadHandler = { _ in [used] }
        await model.load()
        #expect(model.invitations == [used])
        #expect(model.usedCount == 1)
        service.loadHandler = { _ in [] }
        await model.load()
        #expect(model.invitations.isEmpty, "Once listed, the server is authoritative")
        #expect(service.creations.count == 1)
    }

    @Test

    func unconfirmedCreationSilentlyChecksAndSignalsSuccessWhenNewCodeAppears() async {
        let service = MockInvitationService()
        let oldCode = invitation()
        let newCode = invitation("KIRA-TEST-0002", time: 2)
        service.loadHandler = { _ in [oldCode] }
        let model = SettingsInvitationsViewModel(service: service, session: MockInvitationSession())
        await model.load()
        let gate = InvitationAsyncGate<[Invitation]>()
        service.createHandler = { _ in .unconfirmed }
        service.loadHandler = { _ in try await gate.value() }
        model.requestCreation()
        await gate.waitUntilStarted()
        #expect(!model.isCreating, "Read-only confirmation must allow leaving")
        #expect(model.isConfirmingCreation, "The toolbar spinner must continue through confirmation")
        #expect(model.busy)
        #expect(!model.canCreate)
        #expect(!model.creationSucceeded)
        #expect(!model.showConfirmationError)
        #expect(model.message == nil, "Do not show a warning before automatic confirmation finishes")
        #expect(model.invitations == [oldCode])
        model.requestCreation()
        model.refresh()
        await model.load()
        #expect(service.reads.count == 2)
        #expect(service.creations.count == 1)
        gate.resume(.success([oldCode, newCode]))
        await model.waitForOperations()
        #expect(!model.isConfirmingCreation)
        #expect(!model.confirmationPending)
        #expect(model.creationSucceeded)
        #expect(!model.showConfirmationError)
        #expect(model.message == nil)
        #expect(model.invitations == [newCode, oldCode])
        #expect(service.creations.count == 1)
    }

    @Test

    func unresolvedOrFailedConfirmationShowsAlertWithoutToastOrReposting() async {
        for readFails in [false, true] {
            let service = MockInvitationService()
            let code = invitation()
            service.loadHandler = { _ in [code] }
            let model = SettingsInvitationsViewModel(service: service, session: MockInvitationSession())
            await model.load()
            let gate = InvitationAsyncGate<[Invitation]>()
            service.createHandler = { _ in .unconfirmed }
            service.loadHandler = { _ in try await gate.value() }
            model.requestCreation()
            await gate.waitUntilStarted()
            #expect(model.isConfirmingCreation)
            #expect(!model.showConfirmationError)
            if readFails {
                gate.resume(.failure(URLError(.timedOut)))
            } else {
                gate.resume(.success([code]))
            }
            await model.waitForOperations()
            #expect(model.showConfirmationError)
            #expect(model.message == nil)
            #expect(model.confirmationPending)
            #expect(!model.isConfirmingCreation)
            #expect(!model.creationSucceeded)
            #expect(!model.busy)
            #expect(model.invitations == [code], "The confirmation alert must leave the existing list intact")
            #expect(service.reads.count == 2)
            #expect(service.creations.count == 1)
            model.requestCreation()
            #expect(model.confirmCreation, "A new POST still requires explicit confirmation")
        }
    }

    @Test

    func dismissingConfirmationAlertPreservesContentAndFailedRetriesPresentAgain() async {
        let service = MockInvitationService()
        let code = invitation()
        service.loadHandler = { _ in [code] }
        let model = SettingsInvitationsViewModel(service: service, session: MockInvitationSession())
        await model.load()
        service.createHandler = { _ in .unconfirmed }
        model.requestCreation()
        await model.waitForOperations()
        #expect(model.showConfirmationError)
        model.showConfirmationError = false
        #expect(model.state == .success([code]))
        #expect(model.confirmationPending, "Dismissing the alert must not remove the duplicate-write safeguard")
        #expect(service.reads.count == 2)
        #expect(service.creations.count == 1)

        service.loadHandler = { _ in throw URLError(.timedOut) }
        model.refresh()
        await model.waitForOperations()
        #expect(model.showConfirmationError, "An identical retry failure must present the alert again")
        #expect(model.state == .success([code]))
        #expect(!model.isConfirmingCreation)
        #expect(model.message == nil)
        model.showConfirmationError = false

        service.loadHandler = { _ in [code] }
        model.refresh()
        await model.waitForOperations()
        #expect(model.showConfirmationError, "An unchanged list still needs confirmation")
        #expect(model.state == .success([code]))
        #expect(!model.creationSucceeded)
        #expect(service.reads.count == 4)
        #expect(service.creations.count == 1)
    }

    @Test

    func confirmationErrorRetryOnlyReadsAndClearsErrorWhenResolved() async {
        let service = MockInvitationService()
        let model = SettingsInvitationsViewModel(service: service, session: MockInvitationSession())
        await model.load()
        service.createHandler = { _ in .unconfirmed }
        model.requestCreation()
        await model.waitForOperations()
        #expect(model.showConfirmationError)
        let gate = InvitationAsyncGate<[Invitation]>()
        service.loadHandler = { _ in try await gate.value() }
        model.refresh()
        await gate.waitUntilStarted()
        #expect(model.isConfirmingCreation)
        #expect(!model.isCreating)
        #expect(!model.canCreate)
        let code = invitation()
        gate.resume(.success([code]))
        await model.waitForOperations()
        #expect(!model.showConfirmationError)
        #expect(!model.confirmationPending)
        #expect(!model.isConfirmingCreation)
        #expect(model.creationSucceeded)
        #expect(model.invitations == [code])
        #expect(service.creations.count == 1)
        #expect(service.reads.count == 3)
    }

    @Test

    func cancelledConfirmationRestoresContentWithoutErrorOrSuccess() async {
        let service = MockInvitationService()
        let code = invitation()
        service.loadHandler = { _ in [code] }
        let model = SettingsInvitationsViewModel(service: service, session: MockInvitationSession())
        await model.load()
        let gate = InvitationAsyncGate<[Invitation]>()
        service.createHandler = { _ in .unconfirmed }
        service.loadHandler = { _ in try await gate.value() }
        model.requestCreation()
        await gate.waitUntilStarted()
        model.creationTask?.cancel()
        gate.resume(.failure(URLError(.timedOut)))
        await model.waitForOperations()
        #expect(!model.isConfirmingCreation)
        #expect(!model.busy)
        #expect(!model.creationSucceeded)
        #expect(model.confirmationPending)
        #expect(!model.showConfirmationError)
        #expect(model.message == nil)
        #expect(model.state == .success([code]))
        #expect(service.creations.count == 1)
    }

    @Test

    func leavingOrChangingSessionDuringConfirmationSuppressesLateSuccessAndError() async {
        for changeSession in [false, true] {
            for readFails in [false, true] {
                let service = MockInvitationService()
                let session = MockInvitationSession()
                let model = SettingsInvitationsViewModel(service: service, session: session)
                await model.load()
                let gate = InvitationAsyncGate<[Invitation]>()
                service.createHandler = { _ in .unconfirmed }
                service.loadHandler = { _ in try await gate.value() }
                model.requestCreation()
                await gate.waitUntilStarted()
                let oldTask = model.creationTask
                if changeSession {
                    session.transition(to: nil)
                    model.synchronizeSession()
                } else {
                    model.disappear()
                }
                #expect(!model.isConfirmingCreation)
                #expect(!model.busy)
                if readFails {
                    gate.resume(.failure(URLError(.timedOut)))
                } else {
                    gate.resume(.success([invitation()]))
                }
                await oldTask?.value
                #expect(!model.showConfirmationError)
                #expect(model.message == nil)
                #expect(!model.creationSucceeded)
                #expect(model.invitations.isEmpty)
                #expect(model.confirmationPending == !changeSession)
                #expect(service.creations.count == 1)
            }
        }
    }

    @Test

    func unconfirmedCreationChecksOnlyAndRequiresExplicitRetry() async {
        let service = MockInvitationService()
        service.createHandler = { _ in .unconfirmed }
        let model = SettingsInvitationsViewModel(service: service, session: MockInvitationSession())
        await model.load()
        model.requestCreation()
        await model.waitForOperations()
        #expect(model.confirmationPending)
        #expect(service.creations.count == 1)
        #expect(service.reads.count == 2)
        model.requestCreation()
        #expect(model.confirmCreation)
        #expect(service.creations.count == 1)
        model.refresh()
        await model.waitForOperations()
        #expect(!model.confirmCreation)
        #expect(model.confirmationPending, "No new code is not proof of a failed write")
        #expect(service.creations.count == 1)
        model.requestCreation()
        model.confirmCreation = false
        service.createHandler = { _ in .coolingDown }
        model.confirmCreate()
        await model.waitForOperations()
        #expect(service.creations.count == 2)
        #expect(!model.confirmationPending)
    }

    @Test

    func newCodeInReadResolvesUnconfirmedWriteWithoutResending() async {
        let service = MockInvitationService()
        service.createHandler = { _ in .unconfirmed }
        let model = SettingsInvitationsViewModel(service: service, session: MockInvitationSession())
        await model.load()
        model.requestCreation()
        await model.waitForOperations()
        let code = invitation()
        service.loadHandler = { _ in [code] }
        await model.load()
        #expect(!model.confirmationPending)
        #expect(model.invitations == [code])
        #expect(service.creations.count == 1)
    }

    @Test

    func definiteCreationFailureDoesNotReconcileOrMarkPending() async {
        let service = MockInvitationService()
        service.createHandler = { _ in throw InvitationError.rejected }
        let model = SettingsInvitationsViewModel(service: service, session: MockInvitationSession())
        await model.load()
        model.requestCreation()
        await model.waitForOperations()
        #expect(!model.confirmationPending)
        #expect(service.creations.count == 1)
        #expect(service.reads.count == 1)
        #expect(model.message != nil)
        #expect(model.canCreate)
    }

    @Test

    func cancelledCreationStaysPendingWithoutErrorOrAutomaticRetry() async {
        let service = MockInvitationService()
        service.createHandler = { _ in throw CancellationError() }
        let model = SettingsInvitationsViewModel(service: service, session: MockInvitationSession())
        await model.load()
        model.requestCreation()
        await model.waitForOperations()
        #expect(model.confirmationPending)
        #expect(model.message == nil)
        #expect(!model.isCreating)
        #expect(service.reads.count == 1)
        #expect(service.creations.count == 1)
    }

    @Test

    func cancelledCreationWithRacingFailureDoesNotShowError() async {
        let service = MockInvitationService()
        let gate = InvitationAsyncGate<InvitationCreationResult>()
        service.createHandler = { _ in try await gate.value() }
        let model = SettingsInvitationsViewModel(service: service, session: MockInvitationSession())
        await model.load()
        model.requestCreation()
        await gate.waitUntilStarted()
        model.creationTask?.cancel()
        gate.resume(.failure(URLError(.timedOut)))
        await model.waitForOperations()
        #expect(model.confirmationPending)
        #expect(model.message == nil)
        #expect(!model.busy)
    }

    @Test

    func unauthorizedReadAndWriteClearDataAndStopFurtherWork() async {
        for onWrite in [false, true] {
            let service = MockInvitationService()
            let code = invitation()
            service.loadHandler = { _ in [code] }
            let model = SettingsInvitationsViewModel(service: service, session: MockInvitationSession())
            await model.load()
            if onWrite {
                service.createHandler = { _ in throw InvitationError.unauthorized }
                model.requestCreation()
                await model.waitForOperations()
            } else {
                service.loadHandler = { _ in throw InvitationError.unauthorized }
                await model.load()
            }
            #expect(model.requiresSignIn)
            #expect(!model.isSignedIn)
            #expect(model.invitations.isEmpty)
            #expect(model.state == .idle)
            #expect(!model.canCopy(code))
            #expect(!model.busy)
            #expect(!model.confirmationPending)
            #expect(model.message == nil)
            let readCount = service.reads.count
            let writeCount = service.creations.count
            await model.load()
            model.requestCreation()
            #expect(service.reads.count == readCount)
            #expect(service.creations.count == writeCount)
        }
    }

    @Test

    func guestTransitionClearsStateFilterAndPresentations() async {
        let service = MockInvitationService()
        let code = invitation()
        service.loadHandler = { _ in [code] }
        let session = MockInvitationSession()
        let model = SettingsInvitationsViewModel(service: service, session: session)
        await model.load()
        model.filter = .used
        model.confirmCreation = true
        session.transition(to: nil)
        #expect(!model.isCurrentSession)
        #expect(model.invitations.isEmpty)
        #expect(!model.canCopy(code))
        model.synchronizeSession()
        #expect(model.filter == .all)
        #expect(!model.confirmCreation)
        #expect(model.state == .idle)
        await model.load()
        #expect(service.reads.count == 1)
    }

    @Test

    func readAtoBtoAIgnoresLateResponse() async {
        let service = MockInvitationService()
        let session = MockInvitationSession()
        let original = session.credentials
        let model = SettingsInvitationsViewModel(service: service, session: session)
        let gate = InvitationAsyncGate<[Invitation]>()
        service.loadHandler = { _ in try await gate.value() }
        let oldRead = Task { await model.load() }
        await gate.waitUntilStarted()
        session.transition(to: Credentials(email: "b@example.invalid", token: "not-a-credential", uid: 2, uuid: "test-b"))
        model.synchronizeSession()
        session.transition(to: original)
        service.loadHandler = { _ in [] }
        await model.load()
        gate.resume(.success([invitation()]))
        await oldRead.value
        #expect(model.state == .success([]))
        #expect(model.revision == session.sessionID)
    }

    @Test

    func oldCreationCannotClearNewSessionsCreationOrShowFeedback() async {
        let service = MockInvitationService()
        let session = MockInvitationSession()
        let model = SettingsInvitationsViewModel(service: service, session: session)
        let oldGate = InvitationAsyncGate<InvitationCreationResult>()
        let newGate = InvitationAsyncGate<InvitationCreationResult>()
        await model.load()
        service.createHandler = { _ in try await oldGate.value() }
        model.requestCreation()
        await oldGate.waitUntilStarted()
        let oldTask = model.creationTask
        session.transition(to: Credentials(email: "b@example.invalid", token: "not-a-credential", uid: 2, uuid: "test-b"))
        await model.load()
        service.createHandler = { _ in try await newGate.value() }
        model.requestCreation()
        await newGate.waitUntilStarted()
        oldGate.resume(.success(.created(invitation())))
        await oldTask?.value
        #expect(model.isCreating)
        #expect(model.invitations.isEmpty)
        #expect(model.message == nil)
        newGate.resume(.success(.coolingDown))
        await model.waitForOperations()
        #expect(!model.busy)
        #expect(model.invitations.isEmpty)
    }

    @Test

    func disappearReappearIgnoresOldReadInSameSession() async {
        let service = MockInvitationService()
        let model = SettingsInvitationsViewModel(service: service, session: MockInvitationSession())
        let gate = InvitationAsyncGate<[Invitation]>()
        service.loadHandler = { _ in try await gate.value() }
        let oldRead = Task { await model.load() }
        await gate.waitUntilStarted()
        model.disappear()
        service.loadHandler = { _ in [] }
        await model.load()
        gate.resume(.success([invitation()]))
        await oldRead.value
        #expect(model.state == .success([]))
        #expect(model.message == nil)
    }

    @Test

    func disappearDuringWritePreservesPendingAndSuppressesLateResult() async {
        let service = MockInvitationService()
        let model = SettingsInvitationsViewModel(service: service, session: MockInvitationSession())
        await model.load()
        let gate = InvitationAsyncGate<InvitationCreationResult>()
        service.createHandler = { _ in try await gate.value() }
        model.requestCreation()
        await gate.waitUntilStarted()
        let oldTask = model.creationTask
        model.disappear()
        #expect(model.confirmationPending)
        #expect(!model.busy)
        gate.resume(.success(.created(invitation())))
        await oldTask?.value
        #expect(model.message == nil)
        #expect(model.invitations.isEmpty)
        await model.load()
        #expect(model.confirmationPending)
        #expect(service.creations.count == 1)
        model.requestCreation()
        #expect(model.confirmCreation)
    }

    @Test

    func cancelledBeforeTaskStartsNeverCallsCreationService() async {
        for changeSession in [false, true] {
            let service = MockInvitationService()
            let session = MockInvitationSession()
            let model = SettingsInvitationsViewModel(service: service, session: session)
            await model.load()
            model.requestCreation()
            let queued = model.creationTask
            if changeSession {
                session.transition(to: nil)
                model.synchronizeSession()
            } else {
                model.disappear()
            }
            await queued?.value
            #expect(service.creations.isEmpty)
            #expect(model.message == nil)
            #expect(!model.busy)
        }
    }

    @Test

    func queuedButtonRefreshPreventsImmediateCreationAndDuplicateRefresh() async {
        let service = MockInvitationService()
        let model = SettingsInvitationsViewModel(service: service, session: MockInvitationSession())
        await model.load()
        model.refresh()
        model.refresh()
        model.requestCreation()
        await model.waitForOperations()
        #expect(service.reads.count == 2)
        #expect(service.creations.isEmpty)
        #expect(model.canCreate)
    }

    @Test

    func disappearDuringReconciliationKeepsConfirmedCodeAndCancelsRead() async {
        let service = MockInvitationService()
        let session = MockInvitationSession()
        let model = SettingsInvitationsViewModel(service: service, session: session)
        await model.load()
        let code = invitation()
        let gate = InvitationAsyncGate<[Invitation]>()
        service.createHandler = { _ in .created(code) }
        service.loadHandler = { _ in try await gate.value() }
        model.requestCreation()
        await gate.waitUntilStarted()
        let oldTask = model.creationTask
        #expect(!model.isCreating)
        model.disappear()
        #expect(model.invitations == [code])
        #expect(!model.confirmationPending)
        #expect(model.message == nil)
        gate.resume(.success([]))
        await oldTask?.value
        service.loadHandler = { _ in [] }
        await model.load()
        #expect(model.invitations == [code])
        session.transition(to: Credentials(email: "b@example.invalid", token: "not-a-credential", uid: 2, uuid: "test-b"))
        await model.load()
        #expect(model.invitations.isEmpty, "Confirmed local codes must not cross sessions")
    }

    @Test

    func oldCreationCannotAffectNewWriteAfterReenteringSameSession() async {
        let service = MockInvitationService()
        let model = SettingsInvitationsViewModel(service: service, session: MockInvitationSession())
        await model.load()
        let oldGate = InvitationAsyncGate<InvitationCreationResult>()
        let newGate = InvitationAsyncGate<InvitationCreationResult>()
        service.createHandler = { _ in try await oldGate.value() }
        model.requestCreation()
        await oldGate.waitUntilStarted()
        let oldTask = model.creationTask
        model.disappear()
        await model.load()
        service.createHandler = { _ in try await newGate.value() }
        model.requestCreation()
        #expect(model.confirmCreation)
        model.confirmCreation = false
        model.confirmCreate()
        await newGate.waitUntilStarted()
        oldGate.resume(.success(.created(invitation())))
        await oldTask?.value
        #expect(model.isCreating)
        #expect(model.message == nil)
        #expect(model.invitations.isEmpty)
        newGate.resume(.success(.coolingDown))
        await model.waitForOperations()
        #expect(!model.isCreating)
        #expect(!model.confirmationPending)
    }

    @Test

    func disappearCancelsOwnedRefreshAndIgnoresItsLateResponse() async {
        let service = MockInvitationService()
        let model = SettingsInvitationsViewModel(service: service, session: MockInvitationSession())
        await model.load()
        let gate = InvitationAsyncGate<[Invitation]>()
        service.loadHandler = { _ in try await gate.value() }
        model.refresh()
        await gate.waitUntilStarted()
        let oldTask = model.refreshTask
        model.disappear()
        gate.resume(.success([invitation()]))
        await oldTask?.value
        #expect(model.state == .success([]))
        #expect(model.message == nil)
        #expect(model.refreshTask == nil)
    }
}
