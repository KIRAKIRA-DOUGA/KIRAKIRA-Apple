import Foundation

@MainActor @Observable
final class SettingsProfileViewModel {
    let operation: AccountEditOperation
    private let uploader: any AvatarUploading
    private(set) var state: LoadingState<ProfileDraft> = .idle
    var draft: ProfileDraft?
    var tag = ""
    var jpeg: Data? { didSet { uploaded = nil } }
    private var uploaded: String?
    private(set) var pending: ProfileDraft?
    private var confirmed = false
    private var refreshed: AccountProfileDTO?
    private(set) var finished = false
    var dirty: Bool { draft != state.value || jpeg != nil || !tag.isEmpty }

    init(auth: AuthManager, api: any APIServiceProtocol, uploader: any AvatarUploading = AvatarUploader()) {
        operation = AccountEditOperation(auth: auth, api: api)
        self.uploader = uploader
    }

    func load() async {
        guard !state.isLoading, draft == nil, operation.current else { return }
        state.beginLoading()
        do {
            let profile = try await operation.service.profile()
            guard operation.current else { throw CancellationError() }
            let value = ProfileDraft(profile)
            draft = value
            state = .success(value)
        } catch is CancellationError { state.cancelLoading() } catch {
            if operation.current { state = .error(error.localizedDescription) }
        }
    }

    func save() {
        guard pending == nil, var value = draft, dirty, !operation.busy else { return }
        value.addTag(tag)
        value.username = value.username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.validNames, value.signature.utf16.count <= 200 else { return }
        operation.run { [self] id in
            if let jpeg, uploaded == nil {
                let ticket: AvatarTicketDTO = try await operation.service.request(.get("/user/avatar/preUpload"))
                try operation.check(id)
                let name = try await uploader.upload(jpeg, ticket: ticket)
                try operation.check(id)
                uploaded = name
            }
            if let uploaded { value.avatar = uploaded }
            pending = value
            do {
                let result = try await operation.service.save(value)
                try operation.check(id)
                if case .saved = result {
                    confirmed = true
                    operation.success()
                }
            } catch {
                if operation.active(id), !(error is CancellationError) { pending = nil }
                throw error
            }
            operation.finishWrite()
            try await sync(id)
        }
    }

    func retry() {
        guard pending != nil else { return }
        operation.run(writing: false) { [self] id in try await sync(id) }
    }

    private func sync(_ id: UUID) async throws {
        guard let pending else { return }
        do {
            if refreshed == nil {
                let profile = try await operation.service.profile()
                try operation.check(id)
                guard ProfileDraft(profile) == pending else { throw AccountSettingsError.invalid }
                refreshed = profile
            }
            if let refreshed { try operation.auth.publish(refreshed, for: operation.service.snapshot) }
            if !confirmed { operation.success() }
            self.pending = nil
            finished = true
        } catch is CancellationError { throw CancellationError() } catch {
            try operation.check(id)
            operation.error = String(localized: confirmed ? .accountPendingSync : .accountUncertain)
        }
    }
}
