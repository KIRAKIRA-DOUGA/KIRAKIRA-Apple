import SwiftUI

struct SettingsSwitchAccountView: View {
    let onLogin: (String) -> Void
    @State private var accountError: String?
    @Environment(AppServices.self) private var services
    private var authManager: AuthManager { services.auth }
    private let hStackSpacing: CGFloat = 12

    @State private var removal: UserAccount?
    @State private var target: UserAccount?
    @State private var failed: UserAccount?

    private func select(_ account: UserAccount) {
        guard target == nil, authManager.credentials != account.credentials else { return }
        if account.credentials.token.isEmpty {
            onLogin(account.credentials.email)
        } else {
            target = account
        }
    }

    private func remove(_ account: UserAccount) {
        guard let index = authManager.accounts.firstIndex(where: { $0.credentials == account.credentials }) else {
            return
        }
        failed = nil
        authManager.clearError()
        authManager.removeAccounts(at: IndexSet(integer: index))
        accountError = authManager.errorMessage
    }

    var body: some View {
        List {
            Group {
                Button(action: { authManager.continueAsGuest() }) {
                    HStack(spacing: hStackSpacing) {
                        Image(systemName: "person.crop.circle")
                            .resizable()
                            .frame(width: 50, height: 50)
                            .foregroundStyle(.secondary)
                        Text(.guest)

                        Spacer()

                        if !authManager.isAuthenticated { checkmark }
                    }
                }

                ForEach(authManager.accounts) { account in
                    Button(action: { select(account) }) {
                        HStack(spacing: hStackSpacing) {
                            accountAvatar(account)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: account.displayName)
                                if let username = account.username, !username.isEmpty {
                                    Text(verbatim: "@\(username)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }

                            Spacer()

                            if target?.id == account.id {
                                ProgressView()
                            } else if account.credentials.token.isEmpty {
                                Text(.accountRelogin).foregroundStyle(.secondary)
                            } else if authManager.credentials?.uuid == account.id {
                                checkmark
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    if let index = offsets.first { removal = authManager.accounts[index] }
                }
            }
            .foregroundStyle(.opacity(1))  // HACK: 让按钮不使用强调色，不用.primary是因为它其实会让不透明度降低。

            Button(.addAccount, systemImage: "plus") {
                onLogin("")
            }
        }
        .disabled(target != nil || authManager.isLoading)
        .navigationTitle(.switchAccount)
        .confirmationDialog(
            .accountRemoveTitle,
            isPresented: Binding(
                get: { removal != nil }, set: { if !$0 { removal = nil } }
            ), titleVisibility: .visible, presenting: removal
        ) { account in
            Button(.accountRemove, role: .destructive) { remove(account) }
            Button(.actionCancel, role: .cancel) {}
        } message: { account in
            Text(verbatim: account.displayName)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if !authManager.accounts.isEmpty { EditButton() }
            }
        }
        .task(id: target) { [target] in
            guard let target else { return }
            do {
                try await authManager.verifyAndSwitch(to: target)
            } catch is CancellationError {
                // The sheet closed or the active session changed.
            } catch {
                guard !Task.isCancelled, self.target == target else { return }
                failed = target
                accountError = target.displayName + "\n" + error.localizedDescription
            }
            if self.target == target { self.target = nil }
        }
        .onChange(of: authManager.session.snapshot.id) {
            removal = nil
            target = nil
            failed = nil
            accountError = nil
        }
        .onDisappear {
            target = nil
            removal = nil
            failed = nil
            accountError = nil
        }
        .alert(
            String(localized: .errorOperationFailed),
            isPresented: Binding(
                get: { accountError != nil },
                set: { if !$0 { accountError = nil } }
            )
        ) {
            if let failed {
                if authManager.accounts.contains(where: { $0.credentials == failed.credentials }) {
                    Button(.errorTryAgain) { select(failed) }
                }
                Button(.accountRelogin) {
                    onLogin(failed.credentials.email)
                }
                Button(.actionCancel, role: .cancel) {}
            } else {
                Button(.actionOk) {}
            }
        } message: {
            Text(accountError ?? "")
        }
    }

    var checkmark: some View {
        Image(systemName: "checkmark")
            .foregroundStyle(.accent)
            .fontWeight(.semibold)
    }

    @ViewBuilder
    private func accountAvatar(_ account: UserAccount) -> some View {
        UserAvatarView(imageId: account.avatar)
            .frame(width: 50, height: 50)
    }
}

#Preview(traits: .commonPreviewTrait) {
    SettingsSwitchAccountView { _ in }
}
