import SwiftUI

struct VideoDetailUploaderView: View {
    @Environment(AppServices.self) private var services
    let uploader: VideoItem.UploaderInfoDTO?
    let animationNamespace: Namespace.ID
    let onShowLogin: () -> Void

    var body: some View {
        HStack {
            if let uploader {
                NavigationLink {
                    UserView(uid: uploader.uid, animationNamespace: animationNamespace)
                } label: {
                    HStack(spacing: 12) {
                        UserAvatarView(imageId: uploader.avatar)
                            .frame(width: 48, height: 48)
                            .glassEffect(.regular.interactive())

                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: uploader.userNickname ?? uploader.username)
                                .bold()
                            Text(verbatim: "@\(uploader.username)")
                                .foregroundStyle(.secondary)
                                .font(.caption)
                                .fontDesign(.monospaced)
                        }
                    }
                }
                .buttonStyle(.plain)
            }

            Spacer()

            if let uploader {
                let relationship = services.relationships.relationship(for: uploader.uid)
                if !relationship.isSelf {
                    Button {
                        if services.auth.isAuthenticated {
                            Task { await services.relationships.toggleFollow(uid: uploader.uid) }
                        } else {
                            onShowLogin()
                        }
                    } label: {
                        if relationship.isLoading {
                            ProgressView()
                                .controlSize(.regular)
                        } else {
                            Label(
                                relationship.isFollowing ? .userFollowing : .userFollow,
                                systemImage: relationship.isFollowing ? "checkmark" : "plus"
                            )
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(relationship.isLoading || relationship.isBlocked || relationship.isBlockedByOther)
                }
            }
        }
        .task(id: UserProfileLoadKey(uid: uploader?.uid, sessionID: services.auth.session.snapshot.id)) {
            guard let uploader else { return }
            services.relationships.seedUploader(
                uid: uploader.uid,
                isFollowing: uploader.isFollowing,
                isSelf: uploader.isSelf,
                session: services.auth.session.snapshot
            )
        }
    }
}
