import SwiftUI

struct UserView: View {
    let uid: Int?
    let animationNamespace: Namespace.ID

    @Environment(\.presentLogin) private var presentLogin
    @Environment(AppServices.self) private var services
    @State private var viewModel = UserProfileViewModel()
    @State private var reloadID: UUID?
    @State private var avatarTransitionSource = ZoomTransitionSource()

    @State private var showingView: UserViewTab = .videos
    @State private var isShowingEditProfile = false
    @State private var isShowingBlockConfirmation = false
    @State private var isShowingHideConfirmation = false
    @State private var isBannerVisible = true
    @State private var isUsernameVisible = true

    init(uid: Int? = nil, animationNamespace: Namespace.ID) {
        self.uid = uid
        self.animationNamespace = animationNamespace
    }

    private var resolvedUID: Int? { uid ?? services.auth.credentials?.uid }

    var body: some View {
        Group {
            if let resolvedUID {
                userContent(uid: resolvedUID)
            } else {
                ContentUnavailableView {
                    Label(.userLoginRequiredTitle, systemImage: "person.crop.circle.badge.questionmark")
                } description: {
                    Button(.logIn) {
                        presentLogin()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .task(id: UserProfileLoadKey(uid: resolvedUID, sessionID: services.auth.session.snapshot.id, reloadID: reloadID)) {
            guard let resolvedUID else { return }
            await load(uid: resolvedUID)
        }
        .onChange(of: viewModel.isBlocked) { wasBlocked, isBlocked in
            // The blocked response may have contained no profile. Unblocking can also
            // happen in Settings in another scene, not just through this view's button.
            if wasBlocked, !isBlocked, viewModel.loadedSessionID == services.auth.session.sessionID,
               viewModel.uid == resolvedUID {
                reloadID = UUID()
            }
        }
        .sheet(
            isPresented: $isShowingEditProfile,
            onDismiss: { reloadID = UUID() }
        ) {
            SettingsView(initialDestination: .profile)
        }
        .confirmationDialog(
            String(localized: .userBlockConfirmTitle),
            isPresented: $isShowingBlockConfirmation,
            titleVisibility: .visible
        ) {
            Button(.userBlock, role: .destructive) {
                Task { await toggleBlock() }
            }
            Button(.actionCancel, role: .cancel) {}
        } message: {
            Text(.userBlockConfirmMessage)
        }
        .confirmationDialog(
            String(localized: .userHideConfirmTitle),
            isPresented: $isShowingHideConfirmation,
            titleVisibility: .visible
        ) {
            Button(.userHide, role: .destructive) {
                Task { await toggleHidden() }
            }
            Button(.actionCancel, role: .cancel) {}
        } message: {
            Text(.userHideConfirmMessage)
        }
        .alert(
            String(localized: .errorOperationFailed),
            isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.clearError() } }
            )
        ) {
            Button(.actionOk) { viewModel.clearError() }
        } message: {
            Text(viewModel.errorMessage ?? String(localized: .errorRequestFailed))
        }
        #if !os(macOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    @ViewBuilder
    private func userContent(uid: Int) -> some View {
        if viewModel.loadedSessionID != services.auth.session.snapshot.id || viewModel.uid != uid {
            LoadingView()
        } else if viewModel.isBlocked {
            blockedContent(uid: uid)
        } else {
            switch viewModel.profileState {
            case .idle, .loading(previous: nil):
                LoadingView()
                    .refreshable { await load(uid: uid) }
            case .success(let profile), .loading(previous: .some(let profile)):
                profileContent(profile: profile, uid: uid)
                    .refreshable {
                        await load(uid: uid)
                    }
                    .toolbar { toolbarContent(profile: profile, uid: uid) }
                    .ignoresSafeArea(edges: .top)
                    .scrollEdgeEffectHidden(isBannerVisible, for: .top)
            case .empty:
                blockedContent(uid: uid)
            case .error(let message):
                ErrorView(errorMessage: message)
                    .refreshable { await load(uid: uid) }
            }
        }

    }

    @ViewBuilder
    private func profileContent(profile: PublicUserProfile, uid: Int) -> some View {
        profileScrollView(profile: profile, uid: uid) {
            switch showingView {
            case .videos:
                videosContent(profile: profile, uid: uid)
                    .transition(.opacity)
            case .collections:
                ContentUnavailableView(.featureNotAvailableYet, systemImage: "star")
                    .frame(minHeight: 240)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showingView)
    }

    private func profileScrollView<Content: View>(
        profile: PublicUserProfile,
        uid: Int,
        @ViewBuilder content: () -> Content
    ) -> some View {
        ScrollView {
            profileHeader(profile: profile, uid: uid)
            content()
        }
    }

    private func profileHeader(profile: PublicUserProfile, uid: Int) -> some View {
        VStack(spacing: 0) {
            BannerView(imageId: profile.userBannerImage)
                .padding(.bottom, -74)
                .onScrollVisibilityChange { isBannerVisible = $0 }

            VStack(spacing: 16) {
                VStack(spacing: 6) {
                    ZoomTransitionSourceImageView(
                        imageURL: CFImageURLBuilder.url(for: profile.avatar, pixelWidth: 240),
                        source: avatarTransitionSource
                    ) {
                        guard let imageURL = CFImageURLBuilder.url(for: profile.avatar) else { return }
                        LargeImageViewerPresenter.present(
                            imageURL: imageURL,
                            title: profile.displayName,
                            source: avatarTransitionSource
                        )
                    }
                    .frame(width: 100, height: 100)
                    .allowsHitTesting(profile.avatar?.isEmpty == false)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(.userAvatarPreviewAccessibility))
                    .accessibilityAddTraits(.isButton)

                    Text(verbatim: profile.displayName)
                        .font(.title)
                        .bold()

                    if let username = profile.username, !username.isEmpty {
                        Text(verbatim: "@\(username)")
                            .foregroundStyle(.secondary)
                            .fontDesign(.monospaced)
                    }
                }
                .onScrollVisibilityChange { visible in
                    withAnimation { isUsernameVisible = visible }
                }

                if let signature = profile.signature, !signature.isEmpty {
                    Text(verbatim: signature)
                        .fontWeight(.medium)
                        .textSelection(.enabled)
                }

                if viewModel.isBlockedByOther {
                    Label(.userBlockedByTarget, systemImage: "nosign")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else if viewModel.isHidden {
                    Label(.userHiddenStatus, systemImage: "eye.slash")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 16) {
                    NavigationLink {
                        UserFollowListView(
                            uid: uid,
                            kind: .following,
                            animationNamespace: animationNamespace
                        )
                    } label: {
                        Text(.userFollowingCount(count: viewModel.followingCount ?? 0))
                    }

                    NavigationLink {
                        UserFollowListView(
                            uid: uid,
                            kind: .followers,
                            animationNamespace: animationNamespace
                        )
                    } label: {
                        Text(.userFollowersCount(count: viewModel.followerCount ?? 0))
                    }
                }

                mainActions(profile: profile)
            }
            .padding()
            .textSelection(.enabled)
            .multilineTextAlignment(.center)

            Picker(
                .userTabPicker,
                selection: Binding(
                    get: { showingView },
                    set: { newValue in
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showingView = newValue
                        }
                    }
                )
            ) {
                Text(.videos).tag(UserViewTab.videos)
                Text(.userCollections).tag(UserViewTab.collections)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.bottom, 16)
        }
    }

    @ViewBuilder
    private func mainActions(profile: PublicUserProfile) -> some View {
        HStack {
            if viewModel.isSelf {
                Button(.userEditProfile) {
                    isShowingEditProfile = true
                }
            } else {
                // Button(.message, systemImage: "message") {}
                //     .labelStyle(.iconOnly)
                //     .buttonBorderShape(.circle)

                Button {
                    requireAuthentication {
                        Task { await toggleFollow() }
                    }
                } label: {
                    if viewModel.isRelationshipLoading {
                        ProgressView()
                            .controlSize(.regular)
                    } else {
                        Label(
                            viewModel.isFollowing ? .userFollowing : .userFollow,
                            systemImage: viewModel.isFollowing ? "checkmark" : "plus"
                        )
                    }
                }
                .disabled(viewModel.isRelationshipLoading || viewModel.isBlocked || viewModel.isBlockedByOther)
            }
        }
        .buttonStyle(.bordered)
        .tint(.accent)
        .fontWeight(.medium)
        .controlSize(.large)
    }

    @ViewBuilder
    private func videosContent(profile: PublicUserProfile, uid: Int) -> some View {
        switch viewModel.videosState {
        case .idle, .loading(previous: nil):
            ProgressView()
                .controlSize(.regular)
                .frame(maxWidth: .infinity, minHeight: 160)
        case .success(let videos), .loading(previous: .some(let videos)):
            VideoListView(
                videos: videos,
                animationNamespace: animationNamespace,
                uploaderNameOverride: profile.displayName,
                isEmbedded: true
            )
        case .empty:
            ContentUnavailableView(
                String(localized: .userNoVideos),
                systemImage: "play.rectangle.on.rectangle"
            )
            .frame(minHeight: 240)
        case .error(let message):
            ContentUnavailableView {
                Label(message, systemImage: "exclamationmark.triangle")
            } description: {
                Button(.errorTryAgain) {
                    Task { await load(uid: uid) }
                }
            }
            .frame(minHeight: 240)
        }
    }

    @ToolbarContentBuilder
    private func toolbarContent(profile: PublicUserProfile, uid: Int) -> some ToolbarContent {
        if !isUsernameVisible {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text(verbatim: profile.displayName)
                    if let username = profile.username, !username.isEmpty {
                        Text(verbatim: "@\(username)")
                            .foregroundStyle(.secondary)
                            .font(.caption)
                            .fontDesign(.monospaced)
                    }
                }
            }
        }

        ToolbarItem {
            Menu {
                ShareLink(item: ShareURL.profile(uid: uid), preview: SharePreview(profile.displayName)) {
                    Label(.share, systemImage: "square.and.arrow.up")
                }

                if !viewModel.isSelf {
                    Divider()
                    relationshipActions
                }
            } label: {
                Image(systemName: "ellipsis")
            }
        }
    }

    private var relationshipActions: some View {
        Group {
            Button(role: viewModel.isHidden ? nil : .destructive) {
                requireAuthentication {
                    if viewModel.isHidden {
                        Task { await toggleHidden() }
                    } else {
                        isShowingHideConfirmation = true
                    }
                }
            } label: {
                Label(
                    viewModel.isHidden
                        ? String(localized: .userUnhide)
                        : String(localized: .userHide),
                    systemImage: viewModel.isHidden ? "eye" : "eye.slash"
                )
            }

            Button(role: viewModel.isBlocked ? nil : .destructive) {
                requireAuthentication {
                    if viewModel.isBlocked {
                        Task { await toggleBlock() }
                    } else {
                        isShowingBlockConfirmation = true
                    }
                }
            } label: {
                Label(
                    viewModel.isBlocked
                        ? String(localized: .userUnblock)
                        : String(localized: .userBlock),
                    systemImage: viewModel.isBlocked ? "person.crop.circle.badge.checkmark" : "nosign"
                )
            }
        }
        .disabled(viewModel.isRelationshipLoading)
    }

    private func blockedContent(uid: Int) -> some View {
        ContentUnavailableView {
            Label(
                viewModel.isBlocked
                    ? String(localized: .userBlockedStatus)
                    : String(localized: .userUnavailable),
                systemImage: "nosign"
            )
        } description: {
            if viewModel.isBlocked {
                Button {
                    Task { await toggleBlock() }
                } label: {
                    if viewModel.isRelationshipLoading {
                        ProgressView()
                            .controlSize(.regular)
                    } else {
                        Text(.userUnblock)
                    }
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.isRelationshipLoading)
            } else {
                Button(.errorTryAgain) {
                    Task { await load(uid: uid) }
                }
            }
        }
    }

    private func load(uid: Int) async {
        await viewModel.load(
            uid: uid,
            apiService: services.apiService,
            session: services.auth.session,
            relationships: services.relationships
        )
    }

    private func toggleFollow() async {
        guard let resolvedUID else { return }
        await services.relationships.toggleFollow(uid: resolvedUID)
    }

    private func toggleBlock() async {
        guard let resolvedUID else { return }
        await services.relationships.toggleBlock(uid: resolvedUID)
    }

    private func toggleHidden() async {
        guard let resolvedUID else { return }
        await services.relationships.toggleHidden(uid: resolvedUID)
    }

    private func requireAuthentication(_ action: () -> Void) {
        if services.auth.isAuthenticated {
            action()
        } else {
            presentLogin()
        }
    }
}

private enum UserViewTab: Hashable {
    case videos
    case collections
}

#Preview(traits: .commonPreviewTrait) {
    @Previewable @Namespace var animationNamespace
    NavigationStack {
        UserView(uid: 1, animationNamespace: animationNamespace)
    }
    .environment(\.locale, .init(identifier: "zh-Hans"))
}
