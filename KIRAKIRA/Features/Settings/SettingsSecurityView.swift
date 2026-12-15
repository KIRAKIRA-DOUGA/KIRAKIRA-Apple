import CoreImage.CIFilterBuiltins
import SwiftUI

struct SettingsSecurityView: View {
    let services: AppServices
    @State private var state: LoadingState<AuthenticatorType> = .idle

    var body: some View {
        Group {
            if let factor = state.value {
                Form {
                    Section {
                        NavigationLink(value: SettingsPath.securityAction(.email, factor)) {
                            Label {
                                VStack(alignment: .leading) {
                                    Text(.emailAddress)
                                    Text(verbatim: services.auth.credentials?.email ?? "").font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "envelope")
                            }
                        }
                        NavigationLink(value: SettingsPath.securityAction(.password, factor)) {
                            Label(.password, systemImage: "key")
                        }
                    }
                    Section(.twoFactorAuthentication) {
                        if factor != .totp {
                            NavigationLink(
                                value: SettingsPath.securityAction(
                                    factor == .email ? .disableEmail : .enableEmail, factor)
                            ) {
                                LabeledContent {
                                    Text(factor == .email ? .on : .off)
                                } label: {
                                    Label(.email, systemImage: "envelope")
                                }
                            }
                        }
                        if factor != .email {
                            NavigationLink(
                                value: SettingsPath.securityAction(factor == .totp ? .disableTotp : .setup, factor)
                            ) {
                                LabeledContent {
                                    Text(factor == .totp ? .on : .off)
                                } label: {
                                    Label(.authenticator, systemImage: "lock.badge.clock")
                                }
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .refreshable { await load() }
            } else if let message = state.errorMessage {
                ErrorView(errorMessage: message).refreshable { await load() }
            } else {
                LoadingView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(.security)
        .task {
            state = .idle
            await load()
        }
    }

    private func load() async {
        guard !state.isLoading else { return }
        let snapshot = services.auth.session.snapshot
        state.beginLoading()
        do {
            let status = try await AccountSettingsService(api: services.apiService, snapshot: snapshot).status()
            guard !Task.isCancelled, services.auth.session.snapshot.id == snapshot.id else { throw CancellationError() }
            state = .success(status)
        } catch is CancellationError { state.cancelLoading() } catch {
            if state.value == nil { state = .error(error.localizedDescription) } else { state.cancelLoading() }
        }
    }
}

struct SecurityActionView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var model: SettingsSecurityViewModel
    @State private var confirmLeave = false
    @State private var copiedChange: Int?
    @Environment(\.openURL) private var openURL
    private var protect: Bool {
        model.setup != nil || model.codes != nil || model.pending || (!model.finished && model.input != SecurityInput())
    }

    init(
        services: AppServices, action: SecurityAction, factor: AuthenticatorType, draft: SecuritySetupDraft,
        passwordEnded: @escaping (Bool) -> Void
    ) {
        let value = SettingsSecurityViewModel(
            action: action, factor: factor, auth: services.auth, api: services.apiService, draft: draft)
        value.passwordEnded = passwordEnded
        model = value
    }

    var body: some View {
        let operation = model.operation
        WizardForm(systemImage: step.symbol, title: step.title, subtitle: subtitle) {
            fields
        } footer: {
            actions
        }
        .id(step)
        .disabled(operation.busy)
        .privacySensitive()
        .opacity(phase == .active ? 1 : 0)
        .modifier(AccountEditProtection(operation: operation, retry: model.pending ? { model.retry() } : nil))
        .preference(key: SettingsEditingPreferenceKey.self, value: protect)
        .navigationBarBackButtonHidden(protect || operation.writing)
        .interactiveDismissDisabled(protect || operation.writing)
        .toolbar {
            if protect && !operation.writing && model.codes == nil {
                if step == .verify {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(.actionPrevious, systemImage: "chevron.backward", action: model.editDetails)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { Button(.actionCancel) { confirmLeave = true } }
            }
        }
        .alert(model.codes == nil ? Text(.securityLeave) : Text(.securityCodesDone), isPresented: $confirmLeave) {
            if model.codes == nil {
                Button(.securityLeaveAction, role: .destructive) { dismiss() }
            } else {
                Button(.securityCodesAck) { dismiss() }
            }
            Button(.actionCancel, role: .cancel) {}
        } message: {
            Text(model.codes == nil ? .securityLeaveNotice : .securityKeepCodes)
        }
        .onChange(of: model.setup?.otpAuth) { clearCopy() }
        .onDisappear { clearCopy() }
        .onChange(of: model.finished) { if model.finished && model.action != .setup { dismiss() } }
    }

    private enum Step: Hashable {
        case edit(SecurityAction), verify, scan, codes, unavailable, sync

        var symbol: String? {
            switch self {
            case .edit(.email), .edit(.enableEmail), .edit(.disableEmail): "envelope.badge"
            case .edit(.password): "key"
            case .edit(.setup), .edit(.disableTotp): "lock.badge.clock"
            case .verify: "lock.shield"
            case .scan: nil
            case .codes: "checkmark.shield"
            case .unavailable: "exclamationmark.triangle"
            case .sync: "arrow.triangle.2.circlepath"
            }
        }

        var title: LocalizedStringResource {
            switch self {
            case .edit(let action): action.title
            case .verify: .verifyIdentity
            case .scan, .unavailable: .securitySetup
            case .codes: .securitySaveCodes
            case .sync: .accountSync
            }
        }
    }

    private var step: Step {
        if model.codes != nil { return .codes }
        if model.pending && !model.operation.writing { return .sync }
        if model.setupLost || (model.action == .setup && model.finished) { return .unavailable }
        if model.setup != nil { return .scan }
        if model.verifying { return .verify }
        return .edit(model.action)
    }

    private var subtitle: LocalizedStringResource? {
        switch step {
        case .edit(.email): .securityChangeEmailHelp
        case .edit(.password): .securityPasswordRule
        case .edit(.enableEmail): .securityEnableEmailHelp
        case .edit(.disableEmail): .securityDisableEmailHelp
        case .edit(.disableTotp): .securityDisableHelp
        case .edit(.setup): .securitySetupIntro
        case .verify: model.factor == .totp ? .enterVerificationCodeAuthenticatorDescription : .securityVerifyEmailHelp
        case .scan: .securitySetupHelp
        case .codes: .securityKeepCodes
        case .unavailable: model.notice
        case .sync: model.operation.busy ? .accountWorking : model.syncMessage
        }
    }

    @ViewBuilder private var actions: some View {
        if model.operation.busy {
            ProgressView().controlSize(.regular).accessibilityLabel(Text(.accountWorking))
        } else {
            switch step {
            case .edit(.email), .edit(.password):
                Button(.actionContinue, action: model.verifyIdentity).disabled(!model.canContinue)
            case .edit(.setup):
                Button(.actionContinue, action: model.submit)
            case .edit(.disableEmail), .edit(.disableTotp):
                let remove = Button(model.action.title, role: .destructive, action: model.submit)
                    .disabled(!model.input.valid(for: model.action, currentEmail: model.email))
                if dynamicTypeSize.isAccessibilitySize {
                    remove.buttonStyle(.bordered)
                } else {
                    remove.buttonStyle(.glass)
                }
            case .edit(.enableEmail), .verify, .scan:
                Button(model.action.title, action: model.submit)
                    .disabled(!model.input.valid(for: model.action, currentEmail: model.email))
            case .sync:
                Button(.accountSync, action: model.retry)
            case .codes:
                Button(.actionDone) { confirmLeave = true }
            case .unavailable:
                Button(.actionDone) { dismiss() }
            }
        }
    }

    @ViewBuilder private var fields: some View {
        @Bindable var model = model
        switch step {
        case .edit(.email):
            WizardSection {
                TextField(.newEmailAddress, text: $model.newEmail)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                codeField(.securityNewCode, text: $model.input.newCode)
                sendButton(new: true)
            }
            if !model.newEmail.isEmpty && model.newEmail.lowercased() == model.email.lowercased() {
                hint(.securityEmailUnchanged)
            }
        case .edit(.password):
            WizardSection {
                currentPassword
                SecureField(.securityNewPassword, text: $model.input.replacement).textContentType(.newPassword)
                SecureField(.reenterPassword, text: $model.input.repeated).textContentType(.newPassword)
            }
            if !model.input.password.isEmpty && model.input.password == model.input.replacement {
                hint(.securityPasswordUnchanged)
            } else if !model.input.repeated.isEmpty && model.input.repeated != model.input.replacement {
                hint(.securityPasswordMismatch)
            }
        case .edit(.enableEmail):
            WizardSection { Text(verbatim: model.email) }
        case .verify, .edit(.disableEmail), .edit(.disableTotp):
            if model.action == .email {
                WizardSection {
                    VStack(alignment: .leading) {
                        Text(.newEmailAddress).font(.subheadline).foregroundStyle(.secondary)
                        Text(verbatim: model.newEmail)
                    }
                }
            }
            WizardSection {
                if model.action != .password { currentPassword }
                if model.factor == .totp {
                    codeField(
                        model.action == .disableTotp ? .securityDisableCode : .verificationCode, text: $model.input.code)
                } else {
                    Text(verbatim: model.email).foregroundStyle(.secondary)
                    codeField(.securityCurrentCode, text: $model.input.code)
                    sendButton(new: false)
                }
            }
        case .scan:
            if let setup = model.setup, let secret = setup.secret {
                AuthenticatorQRCode(uri: setup.otpAuth)
                WizardSection {
                    Text(verbatim: secret).monospaced()
                    copyButton(.securityCopyKey, value: secret)
                    if let url = URL(string: setup.otpAuth) {
                        Button(.securityOpenApp) {
                            openURL(url) { opened in
                                if !opened { model.operation.error = String(localized: .securityOpenError) }
                            }
                        }
                    }
                }
                WizardSection { codeField(.verificationCode, text: $model.input.code) }
            }
        case .codes:
            if let codes = model.codes {
                WizardSection {
                    Text(.securityBackup).font(.headline).accessibilityAddTraits(.isHeader)
                    ForEach(codes.backupCode, id: \.self) { Text(verbatim: $0).monospaced() }
                }
                WizardSection {
                    Text(.securityRecovery).font(.headline).accessibilityAddTraits(.isHeader)
                    Text(verbatim: codes.recoveryCode).monospaced()
                }
                copyButton(.securityCopyCodes, value: (codes.backupCode + [codes.recoveryCode]).joined(separator: "\n"))
            }
        case .edit(.setup), .unavailable, .sync:
            EmptyView()
        }
    }

    private var currentPassword: some View {
        @Bindable var model = model
        return SecureField(.securityCurrentPassword, text: $model.input.password).textContentType(.password)
    }

    private func hint(_ message: LocalizedStringResource) -> some View {
        Text(message).font(.footnote).foregroundStyle(.secondary)
    }

    private func copyButton(_ title: LocalizedStringResource, value: String) -> some View {
        Button(copiedChange == nil ? title : .securityCopyDone) {
            let board = UIPasteboard.general
            board.setItems(
                [["public.utf8-plain-text": value]],
                options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(90)])
            copiedChange = board.changeCount
            model.operation.success(.securityCopyDone)
        }
    }

    private func clearCopy() {
        guard let copiedChange else { return }
        if UIPasteboard.general.changeCount == copiedChange { UIPasteboard.general.items = [] }
        self.copiedChange = nil
    }

    private func codeField(_ title: LocalizedStringResource, text: Binding<String>) -> some View {
        TextField(title, text: text).textContentType(.oneTimeCode)
            .keyboardType(model.action == .disableTotp ? .asciiCapable : .numberPad)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
    }

    @ViewBuilder private func sendButton(new: Bool) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let notice = model.deliveryNotice(new: new)
            Button(notice == nil ? .securitySendCode : .authResendVerificationCode) { model.send(new: new) }
                .disabled(!model.canSend(new: new, now: context.date))
        }
        if let notice = model.deliveryNotice(new: new) {
            hint(notice)
        }
    }
}

private struct AuthenticatorQRCode: View {
    let uri: String
    @State private var image: CGImage?
    var body: some View {
        Color.white
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1)
                        .interpolation(.none).resizable().scaledToFit().padding()
                }
            }
            .frame(maxWidth: 210)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
            .task(id: uri) {
                let filter = CIFilter.qrCodeGenerator()
                filter.message = Data(uri.utf8)
                if let result = filter.outputImage { image = CIContext().createCGImage(result, from: result.extent) }
            }
    }
}
