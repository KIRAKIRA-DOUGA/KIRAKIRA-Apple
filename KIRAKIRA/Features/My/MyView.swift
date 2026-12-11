import SwiftUI

struct MyView: View {
    @Environment(\.presentLogin) private var presentLogin
    @Environment(AppServices.self) private var services
    private var authManager: AuthManager { services.auth }
    @State private var isShowingSettings = false
    let animationNamespace: Namespace.ID

    let avatarSize: CGFloat = 60
    let userInfoSpacing: CGFloat = 8

    var body: some View {
        NavigationStack {
            List {
                if authManager.isAuthenticated {
                    Section {
                        NavigationLink {
                            UserView(animationNamespace: animationNamespace)
                        } label: {
                            HStack(spacing: userInfoSpacing) {
                                UserAvatarView(imageId: authManager.currentAccount?.avatar)
                                    .frame(width: avatarSize, height: avatarSize)

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(
                                        verbatim: authManager.currentAccount?.displayName ?? authManager.credentials?
                                            .email
                                            ?? ""
                                    )
                                    .font(.title3)
                                    .bold()

                                    if let username = authManager.currentAccount?.username, !username.isEmpty {
                                        Text(verbatim: "@\(username)")
                                            .font(.footnote)
                                            .fontDesign(.monospaced)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }

                    Section {
                        NavigationLink {
                            MyNotificationsView(animationNamespace: animationNamespace)
                        } label: {
                            Label(.notifications, systemImage: "bell")
                        }

                        NavigationLink {
                            MyMessagesView()
                        } label: {
                            Label(.messages, systemImage: "message")
                        }
                    }

                    Section {
                        NavigationLink {
                            MyCollectionsView()
                        } label: {
                            Label(.userCollections, systemImage: "star")
                        }

                        NavigationLink {
                            MyHistoryView(animationNamespace: animationNamespace)
                        } label: {
                            Label(.userHistory, systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                        }
                    }
                } else {
                    Button(action: { presentLogin() }) {  // TODO: 打开登录fullscreenCover
                        HStack(spacing: userInfoSpacing) {
                            Image(systemName: "person.crop.circle")
                                .resizable()
                                .frame(width: avatarSize, height: avatarSize)
                            Text(.logIn)
                                .font(.title3)
                                .bold()
                        }
                    }
                }

            }
            #if os(iOS)
                .contentMargins(.top, 16)
            #endif
            .navigationTitle(.maintabMy)
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar {
                ToolbarItem {
                    Button(.settings, systemImage: "gear") {
                        isShowingSettings = true
                    }
                }
            }
            .sheet(isPresented: $isShowingSettings) {
                SettingsView()
            }
        }
    }
}

#Preview(traits: .commonPreviewTrait) {
    @Previewable @Namespace var animationNamespace
    MyView(animationNamespace: animationNamespace)
}
