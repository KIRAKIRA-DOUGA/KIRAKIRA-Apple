import Accessibility
import SwiftUI

/// A screen owns exactly one operation. The token also fences tasks from a previous appearance.
@MainActor @Observable
final class AccountEditOperation {
    let auth: AuthManager
    let service: AccountSettingsService
    private(set) var writing = false
    private(set) var busy = false
    private(set) var successes = 0
    var error: String?
    private var revision = UUID()
    @ObservationIgnored private(set) var task: Task<Void, Never>?

    init(auth: AuthManager, api: any APIServiceProtocol) {
        self.auth = auth
        service = AccountSettingsService(api: api, snapshot: auth.session.snapshot)
    }

    var current: Bool { auth.session.snapshot.id == service.snapshot.id && !Task.isCancelled }
    func active(_ id: UUID) -> Bool { current && revision == id }
    func check(_ id: UUID) throws {
        guard active(id) else { throw CancellationError() }
    }

    func run(writing: Bool = true, _ body: @escaping @MainActor (UUID) async throws -> Void) {
        guard !busy, current else { return }
        let id = UUID()
        revision = id
        busy = true
        self.writing = writing
        error = nil
        task = Task { [weak self] in
            guard let self else { return }
            defer {
                if revision == id {
                    self.writing = false
                    busy = false
                    task = nil
                }
            }
            guard active(id) else { return }
            do { try await body(id) } catch is CancellationError { return } catch {
                if active(id) { self.error = error.localizedDescription }
            }
        }
    }

    func finishWrite() { writing = false }

    func success(_ message: LocalizedStringResource = .accountSaved) {
        successes += 1
        AccessibilityNotification.Announcement(String(localized: message)).post()
    }

    func cancel() {
        revision = UUID()
        task?.cancel()
        task = nil
        busy = false
        writing = false
        error = nil
    }
}

struct AccountEditProtection: ViewModifier {
    @Bindable var operation: AccountEditOperation
    var retry: (() -> Void)?

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .navigationBarBackButtonHidden(operation.writing)
            .interactiveDismissDisabled(operation.writing)
            .preference(key: SettingsOperationInProgressPreferenceKey.self, value: operation.writing)
            .sensoryFeedback(.success, trigger: operation.successes)
            .alert(
                .errorOperationFailed,
                isPresented: Binding(
                    get: { operation.error != nil }, set: { if !$0 { operation.error = nil } }
                )
            ) {
                if let retry {
                    Button(.errorTryAgain, action: retry)
                    Button(.actionCancel, role: .cancel) {}
                } else {
                    Button(.actionOk) {}
                }
            } message: {
                Text(operation.error ?? "")
            }
            .onDisappear { operation.cancel() }
    }
}
