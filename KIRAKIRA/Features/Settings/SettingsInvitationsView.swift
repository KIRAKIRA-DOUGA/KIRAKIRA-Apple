import Accessibility
import SwiftUI

struct SettingsInvitationsView: View {
    @State private var model: SettingsInvitationsViewModel

    init(apiService: any APIServiceProtocol, session: AuthSession) {
        model = SettingsInvitationsViewModel(apiService: apiService, session: session)
    }

    init(model: SettingsInvitationsViewModel) {
        self.model = model
    }

    private var creating: Bool { model.isCurrentSession && model.isCreating }
    private var loaded: Bool { model.isCurrentSession && model.isSignedIn && model.state.value != nil }
    private var creationSucceeded: Bool { loaded && model.creationSucceeded }

    var body: some View {
        @Bindable var model = model

        Group {
            if !model.isCurrentSession {
                InvitationStatusView(status: .loading)
            } else if !model.isSignedIn || model.requiresSignIn {
                InvitationStatusView(status: .signedOut)
            } else if model.state.isInitialLoading || model.state == .idle {
                InvitationStatusView(status: .loading)
            } else if let message = model.state.errorMessage {
                InvitationStatusView(status: .error(message), retry: model.load)
            } else {
                InvitationsList(
                    invitations: model.visibleInvitations,
                    totalCount: model.invitations.count,
                    unusedCount: model.unusedCount,
                    usedCount: model.usedCount,
                    filter: $model.filter,
                    refresh: model.load,
                    copy: copy
                )
                .id(model.revision)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(.invitationCode)
        .navigationBarBackButtonHidden(creating)
        .toolbar {
            if loaded {
                ToolbarItem(placement: .primaryAction) {
                    InvitationCreationButton(
                        isCreating: creating || model.isConfirmingCreation,
                        enabled: model.canCreate,
                        action: model.requestCreation
                    )
                    .confirmationDialog(
                        .invitationConfirmTitle, isPresented: $model.confirmCreation, titleVisibility: .visible
                    ) {
                        Button(.invitationCheckStatus, action: model.refresh)
                        Button(.invitationGenerateAnyway, action: model.confirmCreate)
                        Button(.actionCancel, role: .cancel) {}
                    } message: {
                        Text(.invitationConfirmMessage)
                    }
                }
            }
        }
        .alert(.invitationConfirmationPending, isPresented: $model.showConfirmationError) {
            Button(.errorTryAgain, action: model.refresh)
            Button(.actionCancel, role: .cancel) {}
        } message: {
            Text(.invitationCreationUnconfirmed)
        }
        .interactiveDismissDisabled(creating)
        .preference(key: SettingsOperationInProgressPreferenceKey.self, value: creating)
        .task(id: model.sessionID) { await model.load() }
        .onChange(of: model.sessionID) {
            model.synchronizeSession()
        }
        .onChange(of: creationSucceeded) { _, succeeded in
            if succeeded {
                AccessibilityNotification.Announcement(String(localized: .invitationCreated)).post()
            }
        }
        .onChange(of: model.message) { _, message in
            guard let message else { return }
            if model.isCurrentSession && model.isSignedIn && !model.requiresSignIn {
                // Unresolved writes use an alert; ordinary failures and cooldowns use a toast.
                switch model.messageStyle {
                case .success:
                    break
                default:
                    ToastManager.shared.show(message, style: model.messageStyle)
                }
            }
            model.clearMessage()
        }
        .sensoryFeedback(.success, trigger: creationSucceeded) { _, succeeded in
            succeeded
        }
        .onDisappear {
            model.disappear()
        }
    }

    private func copy(_ invitation: Invitation) -> Bool {
        guard model.canCopy(invitation) else { return false }
        UIPasteboard.general.string = invitation.code
        return true
    }
}

// MARK: - Toolbar action

private struct InvitationCreationButton: View {
    let isCreating: Bool
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if isCreating {
                    ProgressView()
                        .controlSize(.regular)
                } else {
                    Image(systemName: "plus")
                }
            }
            .frame(width: 24, height: 24)
        }
        .disabled(!enabled)
        .accessibilityLabel(Text(.invitationGenerate))
        .accessibilityValue(isCreating ? Text(.invitationCreating) : Text(verbatim: ""))
    }
}

// MARK: - Invitation list

private struct InvitationsList: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let invitations: [Invitation]
    let totalCount: Int
    let unusedCount: Int
    let usedCount: Int
    @Binding var filter: InvitationFilter
    let refresh: () async -> Void
    let copy: (Invitation) -> Bool

    var body: some View {
        List {
            Section {
                InvitationSummary(
                    totalCount: totalCount,
                    unusedCount: unusedCount,
                    usedCount: usedCount
                )
            }
            .listSectionMargins(.bottom, .zero)

            Section {
                if dynamicTypeSize.isAccessibilitySize {
                    filterPicker.pickerStyle(.menu)
                } else {
                    filterPicker
                        .pickerStyle(.segmented)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            }
            .listSectionMargins(.vertical, 8)

            Section {
                if invitations.isEmpty {
                    ContentUnavailableView {
                        Label(.invitationEmptyTitle, systemImage: "gift")
                    } description: {
                        if totalCount > 0 {
                            Text(.invitationFilterEmptyDescription)
                        }
                    }
                } else {
                    ForEach(invitations) { invitation in
                        InvitationRow(invitation: invitation) { copy(invitation) }
                    }
                }
            }
            .listSectionMargins(.top, .zero)
        }
        .listStyle(.insetGrouped)
        .scrollBounceBehavior(.always, axes: .vertical)
        .animation(reduceMotion ? nil : .smooth, value: invitations)
        .refreshable {
            await refresh()
        }
    }

    private var filterPicker: some View {
        Picker(.invitationFilter, selection: $filter) {
            ForEach(InvitationFilter.allCases) { filter in
                Text(filter.title).tag(filter)
            }
        }
    }
}

// MARK: - Statistics

private struct InvitationSummary: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let totalCount: Int
    let unusedCount: Int
    let usedCount: Int

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            statistic(.invitationUnused, count: unusedCount, highlighted: true)
            Divider()
            statistic(.invitationTotal, count: totalCount)
            Divider()
            statistic(.invitationUsed, count: usedCount)
        }
        .animation(reduceMotion ? nil : .snappy, value: unusedCount)
        .animation(reduceMotion ? nil : .snappy, value: usedCount)
        .animation(reduceMotion ? nil : .snappy, value: totalCount)
    }

    private func statistic(_ title: LocalizedStringResource, count: Int, highlighted: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(highlighted ? Color.accentColor : Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(count, format: .number)
                .font(.system(.largeTitle, design: .rounded).weight(.semibold))
                .foregroundStyle(highlighted ? Color.accentColor : Color.primary)
                .contentTransition(reduceMotion ? .identity : .numericText())
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct InvitationRow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var copyFeedback: UUID?

    let invitation: Invitation
    let copy: () -> Bool

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: invitation.code)
                    .font(.body.monospaced())
                    .fixedSize(horizontal: false, vertical: true)
                Text(invitation.used ? .invitationUsed : .invitationUnused)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                guard copy() else { return }
                withAnimation(reduceMotion ? nil : .snappy) {
                    copyFeedback = UUID()
                }
            } label: {
                Image(systemName: copyFeedback != nil ? "checkmark" : "document.on.document")
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text(.invitationCopyCode(invitation.code)))
            .accessibilityValue(copyFeedback != nil ? Text(.invitationCopied) : Text(verbatim: ""))
        }
        .task(id: copyFeedback) {
            guard let feedback = copyFeedback else { return }
            do {
                try await Task.sleep(for: .seconds(2))
            } catch {
                return
            }
            guard copyFeedback == feedback else { return }
            withAnimation(reduceMotion ? nil : .snappy) {
                copyFeedback = nil
            }
        }
        .sensoryFeedback(.success, trigger: copyFeedback) { _, newValue in
            newValue != nil
        }
        .onDisappear { copyFeedback = nil }
    }
}

// MARK: - Loading and error states

private struct InvitationStatusView: View {
    enum Status {
        case loading
        case signedOut
        case error(String)
    }

    let status: Status
    var retry: () async -> Void = {}

    var body: some View {
        switch status {
        case .loading:
            LoadingView()
        case .signedOut:
            ContentUnavailableView {
                Label(.invitationSignInTitle, systemImage: "person.crop.circle.badge.exclamationmark")
            } description: {
                Text(.invitationSignInRequired)
            }
        case .error(let message):
            ErrorView(errorMessage: message)
                .refreshable {
                    await retry()
                }
        }
    }
}

extension InvitationFilter {
    fileprivate var title: LocalizedStringResource {
        switch self {
        case .all: .invitationAll
        case .unused: .invitationUnused
        case .used: .invitationUsed
        }
    }
}

// MARK: - Previews (presentation only; no service or account access)

private struct InvitationsPreview: View {
    @State private var filter: InvitationFilter = .all
    @State private var invitations: [Invitation]
    @State private var creationRequest: UUID?

    init(invitations: [Invitation] = [
        Invitation(code: "EXAMPLE-UNUSED-0001", createdAt: .distantPast, used: false),
        Invitation(code: "EXAMPLE-USED-0002", createdAt: .distantPast, used: true),
    ]) {
        self.invitations = invitations
    }

    var body: some View {
        let isCreating = creationRequest != nil
        let usedCount = invitations.filter(\.used).count

        NavigationStack {
            InvitationsList(
                invitations: invitations.filter { invitation in
                    switch filter {
                    case .all: true
                    case .unused: !invitation.used
                    case .used: invitation.used
                    }
                },
                totalCount: invitations.count,
                unusedCount: invitations.count - usedCount,
                usedCount: usedCount,
                filter: $filter,
                refresh: {},
                copy: { _ in true }
            )
            .navigationTitle(.invitationCode)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    InvitationCreationButton(
                        isCreating: isCreating,
                        enabled: !isCreating,
                        action: { creationRequest = UUID() }
                    )
                }
            }
        }
        .task(id: creationRequest) { [request = creationRequest] in
            guard let request else { return }
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                return
            }
            guard !Task.isCancelled, creationRequest == request else { return }

            let invitation = Invitation(
                code: "EXAMPLE-NEW-\(invitations.count + 1)",
                createdAt: .now,
                used: false
            )
            invitations = Invitation.sorted(invitations + [invitation])
            creationRequest = nil
        }
        .onDisappear { creationRequest = nil }
    }
}

#Preview("生成邀请码 · 中文 · 浅色") {
    InvitationsPreview()
        .environment(\.locale, Locale(identifier: "zh-Hans"))
        .preferredColorScheme(.light)
}

#Preview("Data · English · Dark · Large Type") {
    InvitationsPreview()
        .environment(\.locale, Locale(identifier: "en"))
        .environment(\.dynamicTypeSize, .accessibility3)
        .preferredColorScheme(.dark)
}

#Preview("空列表") { InvitationsPreview(invitations: []) }
#Preview("加载中") { InvitationStatusView(status: .loading) }
#Preview("加载失败") {
    InvitationStatusView(status: .error(String(localized: "INVITATION_REQUEST_FAILED")))
}
#Preview("需要登录") { InvitationStatusView(status: .signedOut) }
