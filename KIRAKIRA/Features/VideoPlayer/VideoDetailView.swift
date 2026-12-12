import AVFoundation
import SwiftUI

struct VideoDetailView: View {
    let videoId: Int
    let animationNamespace: Namespace.ID
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.toolbarVerticalEdge) private var verticalEdge
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(AppServices.self) private var services
    @State private var isShowingLogin = false
    @State private var isShowingEditTag = false
    @State private var isShowingDetailsSheet = false
    @State private var viewModel = VideoViewModel()
    @State private var commentViewModel = CommentViewModel()
    @State private var danmakuViewModel = DanmakuViewModel()
    @State private var playbackHistoryController: VideoPlaybackHistoryController?
    @State private var selectedTab: VideoDetailTab = .info
    @Namespace private var namespace
    @State private var reactions = VideoDetailActions.Reactions()
    @State private var isCompactLandscape = false
    @State private var isPortrait = true
    @State private var hasDeviceHinge = false
    @State private var player: AVPlayer?

    private var historyManager: BrowsingHistoryManager { services.history }

    private var showsCloseButton: Bool {
        verticalEdge != nil || player == nil
    }

    private var usesBlackStatusBar: Bool {
        #if os(iOS)
            guard UIDevice.current.userInterfaceIdiom == .phone, verticalEdge == nil else {
                return false
            }
            if hasDeviceHinge {
                return isPortrait
            }
            return horizontalSizeClass == .compact
        #else
            false
        #endif
    }

    private var ignoresTopSafeAreaForPlayer: Bool {
        hasDeviceHinge && !usesBlackStatusBar
    }

    private var uploaderRelationship: UserRelationship? {
        guard let uid = viewModel.state.value?.uploaderInfo?.uid else { return nil }
        return services.relationships.relationship(for: uid)
    }

    var body: some View {
        NavigationStack {
            videoContent
                .task(id: UserProfileLoadKey(uid: videoId, sessionID: services.auth.session.snapshot.id)) {
                    await loadVideoSession()
                }
                .onDisappear {
                    playbackHistoryController?.stop()
                }
                .onChange(of: scenePhase) {
                    if scenePhase != .active {
                        playbackHistoryController?.flush()
                    }
                }
                .safeAreaInset(edge: .top, spacing: 0) {
                    if usesBlackStatusBar {
                        Color.clear
                            .frame(height: 0)
                            .background(.black, ignoresSafeAreaEdges: .top)
                    }
                }
                .toolbar {
                    VideoDetailToolbar(
                        showsClose: showsCloseButton,
                        showsDetails: verticalEdge != nil && verticalSizeClass == .compact
                            && viewModel.state.value != nil,
                        onClose: { dismiss() },
                        onShowDetails: { isShowingDetailsSheet = true }
                    )
                }
                .toolbarVisibility(showsCloseButton ? .automatic : .hidden, for: .navigationBar)
                .toolbarVisibility(.visible, for: .statusBar)
                .toolbarColorScheme(usesBlackStatusBar ? .dark : nil, for: .statusBar)
                .toolbarBackground(.black, for: .statusBar)
                .toolbarBackgroundVisibility(usesBlackStatusBar ? .visible : .hidden, for: .statusBar)
                .sheet(isPresented: $isShowingDetailsSheet) {
                    if let video = viewModel.state.value {
                        NavigationStack {
                            tabs(for: video, showsInfoTab: true)
                        }
                        .presentationDetents([.medium, .large])
                    }
                }
                .environment(
                    \.presentLogin,
                    PresentLoginAction(id: namespace) {
                        isShowingLogin = true
                    }
                )
                .sheet(isPresented: $isShowingLogin) {
                    AuthView()
                }
                .sheet(isPresented: $isShowingEditTag) {
                    EditTagView()
                }
                .alert(
                    String(localized: .errorOperationFailed),
                    isPresented: Binding(
                        get: { uploaderRelationship?.errorMessage != nil },
                        set: { if !$0 { uploaderRelationship?.clearError() } }
                    )
                ) {
                    Button(.actionOk) { uploaderRelationship?.clearError() }
                } message: {
                    Text(uploaderRelationship?.errorMessage ?? String(localized: .errorRequestFailed))
                }
        }
        .environment(\.isInsideVideoPlayer, true)
        .modifier(
            VideoDetailLayoutObserver(
                hasDeviceHinge: $hasDeviceHinge,
                isPortrait: $isPortrait,
                isCompactLandscape: $isCompactLandscape
            )
        )
    }

    private var videoContent: some View {
        Group {
            if let video = viewModel.state.value {
                layout(for: video)
                    .transition(.opacity)
            } else {
                Color.clear
            }
        }
        .overlay {
            switch viewModel.state {
            case .idle, .loading(previous: nil):
                LoadingView()
            case .error(let message):
                ErrorView(errorMessage: message)
                    .refreshable { await loadVideoSession() }
            case .empty:
                ContentUnavailableView(.userBlockedStatus, systemImage: "nosign")
            default:
                EmptyView()
            }
        }
        .animation(.easeInOut(duration: 0.25), value: viewModel.state)
    }

    private func loadVideoSession() async {
        guard !Task.isCancelled else { return }
        let sessionID = services.auth.session.snapshot.id
        // Media and its history attachment belong to the session that loaded them.
        player?.pause()
        playbackHistoryController?.stop()
        player = nil
        playbackHistoryController = VideoPlaybackHistoryController(
            historyManager: services.history, session: services.auth.session
        )
        // Keep initial requests independent of the adaptive layout.
        async let comments: Void = commentViewModel.fetch(
            of: videoId, apiService: services.apiService, session: services.auth.session)
        async let danmaku: Void = danmakuViewModel.fetch(
            of: videoId, apiService: services.apiService, session: services.auth.session)
        await historyManager.loadIfNeeded()
        guard !Task.isCancelled, services.auth.session.snapshot.id == sessionID else { return }
        await viewModel.fetchVideo(of: videoId, apiService: services.apiService, session: services.auth.session)
        _ = await (comments, danmaku)
    }

    private func layout(for video: VideoItem) -> some View {
        VideoDetailLayout(
            usesBlackStatusBar: usesBlackStatusBar,
            ignoresTopSafeAreaForPlayer: ignoresTopSafeAreaForPlayer
        ) {
            videoPlayer(video: video)
        } info: {
            info(for: video)
        } tabs: { showsInfoTab in
            tabs(for: video, showsInfoTab: showsInfoTab)
        }
    }

    private func tabs(for video: VideoItem, showsInfoTab: Bool) -> some View {
        VideoDetailTabs(
            videoId: videoId,
            showsInfoTab: showsInfoTab,
            addsTopPadding: verticalEdge != nil,
            commentViewModel: commentViewModel,
            danmakuViewModel: danmakuViewModel,
            selection: $selectedTab
        ) {
            info(for: video)
        }
    }

    private func info(for video: VideoItem) -> some View {
        VideoDetailInfoView(
            video: video,
            animationNamespace: animationNamespace,
            reactions: $reactions,
            onShowLogin: { isShowingLogin = true },
            onEditTags: { isShowingEditTag = true }
        )
    }

    @ViewBuilder
    private func videoPlayer(video: VideoItem) -> some View {
        let sessionID = services.auth.session.snapshot.id
        Group {
            if let player {
                VideoPlaybackView(player: player, isCompactLandscape: isCompactLandscape, onClose: { dismiss() })
                    .id(ObjectIdentifier(player))
            } else {
                Color.black
                    .task {
                        guard !Task.isCancelled, services.auth.session.snapshot.id == sessionID else { return }
                        if let url = video.videoPart.first?.m3u8URL {
                            let newPlayer = AVPlayer(url: url)
                            playbackHistoryController?.attach(
                                to: newPlayer,
                                videoID: videoId,
                                resumeAt: historyManager.resumePosition(for: videoId)
                            )
                            player = newPlayer
                        }
                    }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview(traits: .commonPreviewTrait) {
    @Previewable @Namespace var animationNamespace
    VideoDetailView(videoId: 1, animationNamespace: animationNamespace)
}
