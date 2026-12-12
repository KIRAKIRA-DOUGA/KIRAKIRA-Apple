import SwiftUI

struct MainView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @AppSetting(\.tabViewCustomization) private var tabViewCustomization
    @Environment(AppServices.self) private var services
    private var authManager: AuthManager { services.auth }
    @Namespace private var animationNamespace

    @State private var mainTabSelection: MainTab = .home
    @State private var presentedVideo: VideoPresentation?
    @State private var isShowingSettings = false
    @State private var isShowingLogin = false

    private var isRegularWidth: Bool {
        horizontalSizeClass == .regular
    }

    private var tabSelectionBinding: Binding<MainTab> {
        Binding(
            get: {
                resolvedTabSelection(
                    for: mainTabSelection,
                    isRegularWidth: isRegularWidth
                )
            },
            set: { newValue in
                mainTabSelection = newValue
            }
        )
    }

    var body: some View {
        TabView(selection: tabSelectionBinding) {
            Tab(.maintabHome, systemImage: "house", value: MainTab.home) {
                HomeView(animationNamespace: animationNamespace)
            }

            Tab(.maintabFollowing, systemImage: "rectangle.stack", value: MainTab.feed) {
                FollowingFeedView()
            }

            TabSection(.category) {
                ForEach(Category.allCases) { category in
                    Tab(category.name, systemImage: category.systemImage, value: MainTab.category(category)) {
                        NavigationStack {
                            CategoryVideoListView(category: category, animationNamespace: animationNamespace)
                        }
                    }
                    .customizationID(MainTab.category(category).customizationID)
                }
            }
            .customizationID("moe.kirakira.tab.category")
            .defaultVisibility(.hidden, for: .tabBar)
            .hidden(!isRegularWidth)

            TabSection(.maintabMy) {
                Tab(.userPage, systemImage: "person", value: MainTab.myUserPage) {
                    NavigationStack {
                        UserView(animationNamespace: animationNamespace)
                    }
                }
                .customizationID(MainTab.myUserPage.customizationID)

                Tab(.notifications, systemImage: "bell", value: MainTab.myNotifications) {
                    NavigationStack {
                        MyNotificationsView(animationNamespace: animationNamespace)
                    }
                }
                .customizationID(MainTab.myNotifications.customizationID)

                Tab(.messages, systemImage: "message", value: MainTab.myMessages) {
                    NavigationStack {
                        MyMessagesView()
                    }
                }
                .customizationID(MainTab.myMessages.customizationID)

                Tab(.userCollections, systemImage: "star", value: MainTab.myCollections) {
                    NavigationStack {
                        MyCollectionsView()
                    }
                }
                .customizationID(MainTab.myCollections.customizationID)

                Tab(
                    .userHistory,
                    systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90",
                    value: MainTab.myHistory
                ) {
                    NavigationStack {
                        MyHistoryView(animationNamespace: animationNamespace)
                    }
                }
                .customizationID(MainTab.myHistory.customizationID)
            }
            .customizationID("moe.kirakira.tab.my")
            .hidden(!isRegularWidth)

            Tab(.maintabMy, systemImage: "person.crop.circle", value: MainTab.me) {
                MyView(animationNamespace: animationNamespace)
            }
            .hidden(isRegularWidth)

            Tab(value: MainTab.search, role: .search) {
                SearchView(animationNamespace: animationNamespace)
            }
        }
        .tabViewSidebarBottomBar {
            Button {
                if authManager.isAuthenticated {
                    isShowingSettings = true
                } else {
                    isShowingLogin = true
                }
            } label: {
                HStack(spacing: 12) {
                    UserAvatarView(imageId: authManager.currentAccount?.avatar)
                        .frame(width: 30, height: 30)

                    if let account = authManager.currentAccount {
                        Text(verbatim: account.displayName)
                            .fontWeight(.medium)
                            .lineLimit(1)
                    } else {
                        Text(.logIn)
                            .fontWeight(.medium)
                            .lineLimit(1)
                    }

                    Spacer()

                    if authManager.isAuthenticated {
                        Image(systemName: "gear")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding()
            .buttonStyle(.plain)
            .buttonSizing(.flexible)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .tabViewStyle(.sidebarAdaptable)
        .tabViewCustomization($tabViewCustomization)
        .tabBarMinimizeBehavior(.onScrollDown)
        .defaultTabBarPlacement(.sidebar)
        .onChange(of: horizontalSizeClass, initial: true) { _, newSizeClass in
            reconcileTabSelection(for: newSizeClass)
        }
        .environment(
            \.presentLogin,
            PresentLoginAction(id: animationNamespace) {
                isShowingLogin = true
            }
        )
        .environment(
            \.selectTab,
            SelectTabAction(id: animationNamespace) { tab in
                mainTabSelection = tab
            }
        )
        .fullScreenCover(item: $presentedVideo) { presentation in
            let detail = VideoDetailView(
                videoId: presentation.videoId,
                animationNamespace: animationNamespace
            )
            // Opening another video from inside the player (e.g. a tag page) starts a fresh player.
            .id(presentation.videoId)
            .interactiveDismissDisabled()

            if case .video = presentation.transitionSource {
                detail.navigationTransition(.zoom(sourceID: presentation.transitionSource, in: animationNamespace))
            } else {
                detail
            }
        }
        .environment(
            \.openVideo,
            OpenVideoAction(id: animationNamespace) { presentation in
                presentedVideo = presentation
            }
        )
        .sheet(isPresented: $isShowingSettings) {
            SettingsView()
        }
        .sheet(isPresented: $isShowingLogin) {
            AuthView()
        }
        .task {
            await authManager.refreshAccountProfiles()
        }
    }

    private func resolvedTabSelection(for selection: MainTab, isRegularWidth: Bool) -> MainTab {
        if isRegularWidth {
            return selection == .me ? .myUserPage : selection
        } else {
            switch selection {
            case .myUserPage, .myNotifications, .myMessages, .myCollections, .myHistory:
                return .me
            case .category:
                return .home
            case .home, .feed, .search, .me:
                return selection
            }
        }
    }

    private func reconcileTabSelection(for sizeClass: UserInterfaceSizeClass?) {
        let resolved = resolvedTabSelection(
            for: mainTabSelection,
            isRegularWidth: sizeClass == .regular
        )
        if mainTabSelection != resolved {
            mainTabSelection = resolved
        }
    }
}

#Preview(traits: .commonPreviewTrait) {
    MainView()
}
