import Foundation

// MARK: - Session boundary

@MainActor
protocol PrivacySessionProviding: AnyObject {
    var sessionID: UUID { get }
    var credentials: Credentials? { get }
}

extension AuthSession: PrivacySessionProviding {}

// MARK: - Privacy settings state

@MainActor
@Observable
final class SettingsPrivacyViewModel {
    private(set) var state: LoadingState<PrivacySettings> = .idle
    private(set) var values: [PrivacyItem: PrivacyVisibility] = [:]
    private(set) var isSaving = false
    private(set) var isConfirmingSave = false
    private(set) var saveSucceeded = false
    var showConfirmationError = false
    private(set) var confirmationPending = false
    private var pendingValues: [PrivacyItem: PrivacyVisibility]?
    private(set) var requiresSignIn = false
    private(set) var revision: UUID?
    var confirmReset = false
    private(set) var message: String?
    private(set) var savedMessage = false

    private let service: any PrivacySettingsServiceProtocol
    private let session: any PrivacySessionProviding
    // Own button-initiated work, including read-only retries of an uncertain save.
    @ObservationIgnored private(set) var saveTask: Task<Void, Never>?

    // Identity leases protect lifecycle cancellation (including disappear/reappear in one session).
    // Requests remain strictly exclusive; these are not latest-request-wins refresh generations.
    private final class Operation {}
    private var readOperation: Operation?
    private var saveOperation: Operation?

    init(service: any PrivacySettingsServiceProtocol, session: any PrivacySessionProviding) {
        self.service = service
        self.session = session
    }

    convenience init(apiService: any APIServiceProtocol, session: AuthSession) {
        self.init(service: PrivacySettingsService(apiService: apiService), session: session)
    }

    var sessionID: UUID { session.sessionID }
    var isCurrentSession: Bool { revision == session.sessionID }
    var isSignedIn: Bool { session.credentials != nil && !requiresSignIn }
    var busy: Bool { state.isLoading || isSaving }
    var editable: Bool { isCurrentSession && isSignedIn && state.value != nil && !busy && !confirmationPending }
    var canReset: Bool { editable && values.values.contains { $0 != .public } }
    var uniformVisibility: PrivacyVisibility? {
        guard values.count == PrivacyItem.allCases.count, Set(values.values).count == 1 else { return nil }
        return values.values.first
    }

    /// Synchronous reset prevents one-frame disclosure before the new account's task starts.
    func synchronizeSession() {
        guard !isCurrentSession else { return }
        saveTask?.cancel()
        saveTask = nil
        readOperation = nil
        saveOperation = nil
        revision = session.sessionID
        state = .idle
        values = [:]
        isSaving = false
        isConfirmingSave = false
        saveSucceeded = false
        showConfirmationError = false
        confirmationPending = false
        pendingValues = nil
        requiresSignIn = false
        confirmReset = false
        clearMessage()
    }

    func load() async {
        synchronizeSession()
        guard let credentials = session.credentials, !requiresSignIn, !busy, !Task.isCancelled else { return }
        let expected = session.sessionID
        let operation = Operation()
        readOperation = operation
        isConfirmingSave = confirmationPending
        showConfirmationError = false
        saveSucceeded = false
        confirmReset = false
        clearMessage()
        state.beginLoading()
        defer {
            if readOperation === operation {
                readOperation = nil
                isConfirmingSave = false
            }
        }
        do {
            let settings = try await service.load(credentials: credentials)
            try Task.checkCancellation()
            guard current(expected), readOperation === operation else { return }
            // A read always restores the server's actual settings. Only matching the
            // attempted values acknowledges the uncertain save as successful.
            saveSucceeded = confirmationPending && pendingValues == settings.values
            state = .success(settings)
            values = settings.values
            confirmationPending = false
            pendingValues = nil
        } catch is CancellationError {
            guard current(expected), readOperation === operation else { return }
            state.cancelLoading()
        } catch {
            guard current(expected), readOperation === operation else { return }
            if Task.isCancelled {
                state.cancelLoading()
                return
            }
            if PrivacySettingsError.isUnauthorized(error) {
                invalidateAuthorization()
            } else if confirmationPending {
                state.cancelLoading()
                showConfirmationError = true
            } else if state.value != nil {
                state.cancelLoading()
                message = error.localizedDescription
            } else {
                state = .error(error.localizedDescription)
            }
        }
    }

    func retryConfirmation() {
        guard isCurrentSession, isSignedIn, confirmationPending, !busy, saveTask == nil else { return }
        let expected = session.sessionID
        let operation = Operation()
        saveOperation = operation
        saveTask = Task { [weak self] in
            guard let self, self.current(expected), self.saveOperation === operation else { return }
            if self.confirmationPending, !Task.isCancelled {
                await self.load()
            }
            guard self.current(expected), self.saveOperation === operation else { return }
            self.saveOperation = nil
            self.saveTask = nil
        }
    }

    func setVisibility(_ visibility: PrivacyVisibility, for item: PrivacyItem) {
        var updated = values
        updated[item] = visibility
        apply(updated)
    }

    func selectAll(_ visibility: PrivacyVisibility) {
        apply(Dictionary(uniqueKeysWithValues: PrivacyItem.allCases.map { ($0, visibility) }))
    }

    func requestReset() {
        guard canReset else { return }
        confirmReset = true
    }

    func reset() {
        // SwiftUI dismisses the confirmation binding before invoking its action.
        guard canReset else { return }
        confirmReset = false
        selectAll(.public)
    }

    private func apply(_ updated: [PrivacyItem: PrivacyVisibility]) {
        guard editable, let original = state.value, let credentials = session.credentials else { return }
        confirmReset = false
        guard updated != original.values else { return }
        let expected = session.sessionID
        let operation = Operation()
        saveOperation = operation
        clearMessage()
        saveSucceeded = false
        showConfirmationError = false
        pendingValues = updated
        values = updated
        isSaving = true
        saveTask = Task { [weak self, service] in
            guard let self, self.current(expected), self.saveOperation === operation else { return }
            var shouldConfirm = false
            do {
                try Task.checkCancellation()
                let result = try await service.save(original: original, values: updated, credentials: credentials)
                try Task.checkCancellation()
                guard self.current(expected), self.saveOperation === operation else { return }
                switch result {
                case .confirmed(let settings):
                    self.state = .success(settings)
                    self.values = settings.values
                    self.pendingValues = nil
                    self.saveSucceeded = true
                    self.savedMessage = true
                    self.message = String(localized: .privacySaved)
                case .unconfirmed:
                    self.confirmationPending = true
                    shouldConfirm = true
                }
            } catch is CancellationError {
                guard self.current(expected), self.saveOperation === operation else { return }
                self.confirmationPending = true
            } catch {
                guard self.current(expected), self.saveOperation === operation else { return }
                if Task.isCancelled {
                    self.confirmationPending = true
                } else if PrivacySettingsError.isUnauthorized(error) {
                    self.invalidateAuthorization()
                } else {
                    self.pendingValues = nil
                    self.values = original.values
                    self.message = error.localizedDescription
                }
            }
            guard self.current(expected), self.saveOperation === operation else { return }
            self.isSaving = false
            // An uncertain write gets one read, never another save. Read-only
            // confirmation must not prevent leaving the screen.
            if shouldConfirm && !Task.isCancelled {
                await self.load()
            }
            guard self.current(expected), self.saveOperation === operation else { return }
            self.saveOperation = nil
            self.saveTask = nil
        }
    }

    /// No notification or retry outlives the page. A cancelled write needs a fresh read on return.
    func disappear() {
        saveTask?.cancel()
        saveTask = nil
        saveOperation = nil
        if isSaving { confirmationPending = true }
        isSaving = false
        isConfirmingSave = false
        saveSucceeded = false
        showConfirmationError = false
        readOperation = nil
        state.cancelLoading()
        confirmReset = false
        clearMessage()
    }

    func waitForSave() async {
        await saveTask?.value
    }

    func clearMessage() {
        message = nil
        savedMessage = false
    }

    private func current(_ expected: UUID) -> Bool {
        revision == expected && session.sessionID == expected
    }

    private func invalidateAuthorization() {
        requiresSignIn = true
        state = .idle
        values = [:]
        confirmReset = false
        confirmationPending = false
        pendingValues = nil
        isConfirmingSave = false
        saveSucceeded = false
        showConfirmationError = false
        clearMessage()
    }
}
