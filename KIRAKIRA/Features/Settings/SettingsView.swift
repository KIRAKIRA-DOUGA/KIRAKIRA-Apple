import SwiftUI

struct SettingsView: View {
    @Environment(AppServices.self) private var services
    let initialDestination: SettingsPath?

    init(initialDestination: SettingsPath? = nil) {
        self.initialDestination = initialDestination
    }

    var body: some View {
        SettingsContentView(services: services, initialDestination: initialDestination)
    }
}

private struct SettingsContentView: View {
    @Environment(\.dismiss) private var dismiss
    let services: AppServices
    @State private var path: NavigationPath
    @State private var blocking: SettingsBlockingViewModel
    @State private var operationInProgress = false
    @State private var logoutError: String?

    private var authManager: AuthManager { services.auth }

    init(services: AppServices, initialDestination: SettingsPath?) {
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

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if authManager.isAuthenticated {
                    Section {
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
                    } header: {
                        Text(.settingsMe)
                    }
                }

                Section {
                    NavigationLink(value: SettingsPath.appearance) {
                        Label(.settingsAppearance, systemImage: "paintbrush")
                    }

                    NavigationLink(value: SettingsPath.player) {
                        Label(.settingsPlaying, systemImage: "play")
                    }

                    NavigationLink(value: SettingsPath.danmaku) {
                        Label(.settingsDanmaku, systemImage: "list.bullet.indent")
                    }

                    NavigationLink(value: SettingsPath.about) {
                        Label(.settingsAbout, systemImage: "info.circle")
                    }
                } header: {
                    Text(.settingsGeneral)
                }

                Section {
                    NavigationLink(value: SettingsPath.switchAccount) {
                        Text(.switchAccount)
                    }

                    if authManager.isAuthenticated {
                        Button(.logOut, role: .destructive) {
                            Task {
                                await authManager.logout()
                                logoutError = authManager.errorMessage
                            }
                        }
                        .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(.settings)
            .alert(
                String(localized: .errorOperationFailed),
                isPresented: Binding(
                    get: { logoutError != nil },
                    set: { if !$0 { logoutError = nil } }
                )
            ) {
                Button(.actionOk) { logoutError = nil }
            } message: {
                Text(logoutError ?? "")
            }
            .navigationDestination(for: SettingsPath.self) { route in
                switch route {
                case .profile:
                    SettingsProfileView(account: authManager.currentAccount)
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
                    SettingsSecurityView(path: $path)
                case .changeEmailPasswordVerification:
                    ChangeEmailPasswordVerification(path: $path)
                case .changeEmailNewAddress:
                    ChangeEmailViewNewAddress(path: $path)
                case .changeEmailNewAddressVerification:
                    ChangeEmailViewNewAddressVerification(path: $path)
                case .changeEmailSuccess:
                    ChangeEmailViewSuccess(path: $path)
                case .appearance:
                    SettingsAppearanceView()
                case .player:
                    SettingsPlayerView()
                case .danmaku:
                    SettingsDanmakuView()
                case .about:
                    SettingsAboutView()
                case .switchAccount:
                    SettingsSwitchAccountView()
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.close, systemImage: "xmark", role: .close) {
                        guard !operationInProgress else { return }
                        dismiss()
                    }
                    .disabled(operationInProgress)
                }
            }
            #if !os(macOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
        }
        .onPreferenceChange(SettingsOperationInProgressPreferenceKey.self) { operationInProgress = $0 }
        .onChange(of: authManager.session.snapshot.id) { blocking.synchronizeSession() }
        .interactiveDismissDisabled(operationInProgress)
    }
}

enum SettingsPath: Hashable {
    case profile
    case privacy
    case invitations
    case blocking
    case blockingRules(BlockingRuleCategory)
    case security
    case changeEmailPasswordVerification
    case changeEmailNewAddress
    case changeEmailNewAddressVerification
    case changeEmailSuccess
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

#Preview(traits: .commonPreviewTrait) {
    SettingsView()
}
