import SwiftUI

extension View {
    func settingsSheet(
        isPresented: Binding<Bool>, services: AppServices, initialDestination: SettingsPath? = nil,
        onEditing: @escaping (Bool) -> Void = { _ in },
        onSaving: @escaping (Bool) -> Void = { _ in },
        onDismiss: (() -> Void)? = nil
    ) -> some View {
        sheet(isPresented: isPresented, onDismiss: onDismiss) {
            SettingsView(services: services, initialDestination: initialDestination)
                .onPreferenceChange(SettingsEditingPreferenceKey.self, perform: onEditing)
                .onPreferenceChange(SettingsOperationInProgressPreferenceKey.self, perform: onSaving)
        }
    }
}

private struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    private let services: AppServices
    @State private var path: NavigationPath
    @State private var blocking: SettingsBlockingViewModel
    @State private var securityDraft = SecuritySetupDraft()
    @State private var editing = false
    @State private var passwordResult: Bool?
    @State private var login = false
    @State private var loginEmail = ""
    @State private var operationInProgress = false
    @State private var logout = SettingsLogout()

    private var authManager: AuthManager { services.auth }

    init(services: AppServices, initialDestination: SettingsPath? = nil) {
        self.services = services
        var initialPath = NavigationPath()
        if let initialDestination {
            initialPath.append(initialDestination)
        }
        path = initialPath
        blocking = SettingsBlockingViewModel(
            apiService: services.apiService, session: services.auth.session, relationships: services.relationships
        )
    }

    private var settingsNavigation: some View {
        NavigationStack(path: $path) {
            SettingsHomeList(
                signedInSessionID: authManager.isAuthenticated ? authManager.session.snapshot.id : nil,
                logout: logout,
                authBusy: authManager.isLoading
            )
            .navigationDestination(for: SettingsPath.self) { route in
                switch route {
                case .profile:
                    SettingsProfileView(services: services)
                        .id(authManager.session.snapshot.id)
                case .privacy:
                    SettingsPrivacyView(apiService: services.apiService, session: authManager.session)
                case .invitations:
                    SettingsInvitationsView(apiService: services.apiService, session: authManager.session)
                case .blocking:
                    SettingsBlockingView(model: blocking)
                case .blockingRules(let category):
                    SettingsBlockingRulesView(model: blocking.rulesModel(for: category))
                        .onAppear { blocking.disappear() }
                case .security:
                    SettingsSecurityView(services: services)
                        .id(authManager.session.snapshot.id)
                case .securityAction(let action, let factor):
                    let email = authManager.credentials?.email ?? ""
                    SecurityActionView(services: services, action: action, factor: factor, draft: securityDraft) {
                        confirmed in
                        loginEmail = email
                        passwordResult = confirmed
                    }
                case .appearance:
                    SettingsAppearanceView()
                case .player:
                    SettingsPlayerView()
                case .danmaku:
                    SettingsDanmakuView()
                case .about:
                    SettingsAboutView()
                case .switchAccount:
                    SettingsSwitchAccountView { email in
                        loginEmail = email
                        login = true
                    }
                }
            }
            .toolbar {
                if !editing {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(.close, systemImage: "xmark", role: .close) {
                            guard !operationInProgress else { return }
                            dismiss()
                        }
                        .disabled(operationInProgress)
                    }
                }
            }
            #if !os(macOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
        }
    }

    var body: some View {
        ZStack {
            #if targetEnvironment(macCatalyst)
                // Catalyst detaches the settings sheet's presenter. Keep login in the same window.
                if login {
                    AuthView(email: loginEmail) { login = false }
                } else {
                    settingsNavigation
                }
            #else
                settingsNavigation.sheet(isPresented: $login) {
                    AuthView(email: loginEmail).environment(services)
                }
            #endif
        }
        .environment(services)
        .task(id: logout.pending) { [request = logout.pending] in
            if let request { await logout.perform(request, using: authManager) }
        }
        .onDisappear {
            logout.reset()
            securityDraft.reset()
        }
        .onChange(of: path.count) { if path.isEmpty { securityDraft.reset() } }
        .onPreferenceChange(SettingsEditingPreferenceKey.self) { editing = $0 }
        .onPreferenceChange(SettingsOperationInProgressPreferenceKey.self) { operationInProgress = $0 }
        .onChange(of: authManager.session.snapshot.id) {
            securityDraft.reset()
            path = NavigationPath()
            blocking.synchronizeSession()
            logout.sessionChanged(signedIn: authManager.isAuthenticated)
        }
        .alert(
            passwordResult == true ? Text(.securityPasswordDone) : Text(.securityPasswordUnknown),
            isPresented: Binding(get: { passwordResult != nil }, set: { if !$0 { passwordResult = nil } })
        ) {
            Button(.accountRelogin) { login = true }
            Button(.actionCancel, role: .cancel) {}
        }
        .interactiveDismissDisabled(operationInProgress || editing)
    }
}

enum SettingsPath: Hashable {
    case profile
    case privacy
    case invitations
    case blocking
    case blockingRules(BlockingRuleCategory)
    case security
    case securityAction(SecurityAction, AuthenticatorType)
    case appearance
    case player
    case danmaku
    case about
    case switchAccount
}

// MARK: - Child operation dismissal protection

struct SettingsOperationInProgressPreferenceKey: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

struct SettingsEditingPreferenceKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

// MARK: - Settings home

private struct SettingsHomeList: View {
    let signedInSessionID: UUID?
    let logout: SettingsLogout
    let authBusy: Bool
    @State private var query = ""

    var body: some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        List {
            if term.isEmpty {
                sections
            } else {
                SettingsSearchResults(query: term, signedIn: signedInSessionID != nil)
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic))
        .onChange(of: signedInSessionID) { query = "" }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .contentMargins(.top, 16, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(.settings)
        .alert(
            .errorOperationFailed,
            isPresented: Binding(
                get: { logout.errorMessage != nil },
                set: { if !$0 { logout.errorMessage = nil } }
            )
        ) {
            Button(.actionOk) { logout.errorMessage = nil }
        } message: {
            Text(verbatim: logout.errorMessage ?? "")
        }
    }

    @ViewBuilder private var sections: some View {
        if signedInSessionID != nil {
            Section(.settingsMe) {
                NavigationLink(value: SettingsPath.profile) {
                    Label(.settingsProfile, systemImage: "person.crop.circle")
                }

                NavigationLink(value: SettingsPath.privacy) {
                    Label(.settingsPrivacy, systemImage: "hand.raised")
                }
                NavigationLink(value: SettingsPath.security) {
                    Label(.security, systemImage: "lock")
                }
                NavigationLink(value: SettingsPath.blocking) {
                    Label(.settingsBlockAndHide, systemImage: "nosign")
                }
                NavigationLink(value: SettingsPath.invitations) {
                    Label(.invitationCode, systemImage: "gift")
                }
            }
        }

        Section(.settingsGeneral) {
            NavigationLink(value: SettingsPath.appearance) {
                Label(.settingsAppearance, systemImage: "circle.lefthalf.filled")
            }
            NavigationLink(value: SettingsPath.player) {
                Label(.settingsPlaying, systemImage: "play.rectangle")
            }
            NavigationLink(value: SettingsPath.danmaku) {
                Label(.settingsDanmaku, systemImage: "text.bubble")
            }
            NavigationLink(value: SettingsPath.about) {
                Label(.settingsAbout, systemImage: "info.circle")
            }
        }

        Section {
            NavigationLink(value: SettingsPath.switchAccount) {
                Label(.switchAccount, systemImage: "person.2")
            }
        }

        if let signedInSessionID {
            Section {
                SettingsLogoutButton(logout: logout, sessionID: signedInSessionID)
                    .disabled(authBusy || logout.pending != nil)
            }
        }
    }
}

// MARK: - Logout confirmation

private struct SettingsLogoutButton: View {
    @Bindable var logout: SettingsLogout
    let sessionID: UUID

    var body: some View {
        Button(role: .destructive) {
            logout.requestConfirmation(sessionID: sessionID)
        } label: {
            Text(.logOut)
                .frame(maxWidth: .infinity)
        }
        .alert(
            .settingsLogoutTitle, isPresented: $logout.showConfirmation, presenting: logout.confirmation
        ) { request in
            Button(.logOut, role: .destructive) { logout.confirm(request) }
            Button(.actionCancel, role: .cancel) {}
        } message: { _ in
            Text(.settingsLogoutMessage)
        }
    }
}

@MainActor
@Observable
final class SettingsLogout {
    struct Request: Equatable {
        let id = UUID()
        let sessionID: UUID
    }

    private(set) var confirmation: Request?
    private(set) var pending: Request?
    var errorMessage: String?

    var showConfirmation: Bool {
        get { confirmation != nil }
        set { if !newValue { confirmation = nil } }
    }

    func requestConfirmation(sessionID: UUID) {
        guard confirmation == nil, pending == nil else { return }
        confirmation = Request(sessionID: sessionID)
    }

    func confirm(_ request: Request) {
        guard confirmation == request else { return }
        confirmation = nil
        pending = request
    }

    func perform(_ request: Request, using auth: AuthManager) async {
        guard pending == request else { return }
        defer { if pending == request { pending = nil } }
        guard !Task.isCancelled, auth.session.snapshot.id == request.sessionID,
            auth.isAuthenticated, !auth.isLoading
        else { return }

        await auth.logout()
        guard !Task.isCancelled, pending == request, auth.session.snapshot.id == request.sessionID else { return }
        errorMessage = auth.errorMessage
    }

    func sessionChanged(signedIn: Bool) {
        // Local logout switches to guest before the server revocation finishes. Keep that task alive.
        confirmation = nil
        errorMessage = nil
        if signedIn { pending = nil }
    }

    func reset() {
        confirmation = nil
        pending = nil
        errorMessage = nil
    }
}

// MARK: - Previews

private struct SettingsHomePreview: View {
    @State private var logout = SettingsLogout()
    let signedInSessionID: UUID?

    var body: some View {
        NavigationStack {
            SettingsHomeList(signedInSessionID: signedInSessionID, logout: logout, authBusy: false)
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(for: SettingsPath.self) { _ in EmptyView() }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(.close, systemImage: "xmark", role: .close) {}
                    }
                }
        }
    }
}

#Preview("已登录") {
    SettingsHomePreview(signedInSessionID: UUID())
        .environment(\.locale, Locale(identifier: "zh-Hans"))
}

#Preview("Guest") {
    SettingsHomePreview(signedInSessionID: nil)
        .preferredColorScheme(.dark)
}

#Preview("Large Text") {
    SettingsHomePreview(signedInSessionID: UUID())
        .environment(\.locale, Locale(identifier: "en"))
        .environment(\.dynamicTypeSize, .accessibility5)
}
