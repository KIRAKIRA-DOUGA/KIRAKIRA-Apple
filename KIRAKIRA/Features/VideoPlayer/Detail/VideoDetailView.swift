import AVFoundation
import SwiftUI

struct VideoDetailView: View {
    let videoId: Int
    let pip: PictureInPictureCoordinator
    @AppSetting(\.autoplay) private var autoplay
    let animationNamespace: Namespace.ID
    @State var poster: UIImage?
    let pull: VideoPullDismissal
    let onDismiss: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.toolbarVerticalEdge) private var verticalEdge
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(AppServices.self) private var services
    @State private var isShowingLogin = false
    @State private var isShowingDetailsSheet = false
    @State private var destination: InfoDestination?
    @State private var sheetDestination: InfoDestination?
    @State private var viewModel = VideoViewModel()
    @State private var commentViewModel = CommentViewModel()
    @State private var danmakuViewModel = DanmakuViewModel()
    @State private var pageState = VideoDetailPageState()
    @Namespace private var namespace
    @State private var isCompactLandscape = false
    @State private var isPortrait = true
    @State private var hasDeviceHinge = false
    @State private var playback: PictureInPictureCoordinator.Playback?

    private var historyManager: BrowsingHistoryManager { services.history }

    private var loadKey: UserProfileLoadKey? {
        pull.isLeaving ? nil : UserProfileLoadKey(uid: videoId, sessionID: services.auth.session.snapshot.id)
    }

    private var showsCloseButton: Bool {
        if verticalEdge != nil { return true }
        switch viewModel.state {
        case .error, .empty: return true
        default: return false
        }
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

    private var canSwipeBack: Bool {
        destination == nil && !isShowingLogin && !isShowingDetailsSheet
            && uploaderRelationship?.errorMessage == nil && !pip.transitioning
            && playback?.model.isScrubbing != true && !pull.isLeaving
    }

    var body: some View {
        NavigationStack {
            videoContent
                .gesture(
                    VideoEdgeBackGesture(
                        pull: pull,
                        enabled: canSwipeBack,
                        onCommit: closePlayer
                    )
                )
                .navigationDestination(item: $destination, destination: infoDestination)
                .task(id: loadKey) { await loadVideoSession() }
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
                        canCollapse: playback != nil && pip.showsCollapseButton,
                        transitioning: playback != nil && pip.transitioning,
                        showsDetails: verticalEdge != nil && verticalSizeClass == .compact
                            && viewModel.state.value != nil,
                        onClose: closePlayer,
                        onShowDetails: { isShowingDetailsSheet = true }
                    )
                }
                .toolbarVisibility(showsCloseButton ? .automatic : .hidden, for: .navigationBar)
                .toolbarVisibility(.visible, for: .statusBar)
                .toolbarColorScheme(usesBlackStatusBar ? .dark : nil, for: .statusBar)
                .toolbarBackground(.black, for: .statusBar)
                .toolbarBackgroundVisibility(usesBlackStatusBar ? .visible : .hidden, for: .statusBar)
                .sheet(isPresented: $isShowingDetailsSheet) { [services] in
                    if let video = viewModel.state.value {
                        NavigationStack {
                            tabs(for: video, showsInfoTab: true, inSheet: true)
                                .navigationDestination(item: $sheetDestination, destination: infoDestination)
                        }
                        .environment(services)
                        .presentationDetents([.medium, .large])
                    }
                }
                .environment(
                    \.presentLogin,
                    PresentLoginAction(id: namespace) {
                        isShowingLogin = true
                    }
                )
                .sheet(isPresented: $isShowingLogin) { [services] in
                    AuthView().environment(services)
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
        .environment(pull)
        .allowsHitTesting(!pull.isLeaving)
        .onChange(of: isShowingLogin || isShowingDetailsSheet || destination != nil || uploaderRelationship?.errorMessage != nil) {
            pull.cancel()
        }
        .onChange(of: services.auth.session.snapshot.id) {
            pull.reset()
            poster = nil
        }
        .environment(pip)
        .environment(\.isInsideVideoPlayer, true)
        .modifier(
            VideoDetailLayoutObserver(
                hasDeviceHinge: $hasDeviceHinge,
                isPortrait: $isPortrait,
                isCompactLandscape: $isCompactLandscape
            )
        )
    }

    @ViewBuilder
    private var videoContent: some View {
        switch viewModel.state {
        case .error(let message):
            ErrorView(errorMessage: message)
                .refreshable { await loadVideoSession() }
        case .empty:
            ContentUnavailableView(.userBlockedStatus, systemImage: "nosign")
        case .idle, .loading(previous: nil):
            // Reserve the final player bounds before either history or video metadata arrives.
            layout(for: nil, player: pendingPlayer)
        case .success(let video), .loading(previous: .some(let video)):
            layout(for: video)
        }
    }

    private var pendingPlayer: some View {
        Color.black
            .overlay {
                if let poster { VideoPoster(image: poster) }
            }
            .gesture(VideoPullGesture(pull: pull, reduceMotion: reduceMotion, enabled: true, onCommit: closePlayer))
            .onDisappear { pull.cancel() }
            .overlay(alignment: .topLeading) {
                if verticalEdge == nil {
                    VideoCloseButton(onClose: closePlayer)
                        .padding(12)
                        .containerCornerOffset(.leading)
                        .environment(\.colorScheme, .dark)
                }
            }
    }

    private func closePlayer() {
        guard let token = pull.requestClose() else { return }
        guard let playback, pip.playback === playback else {
            // Cancel pending reads before the return animation can start playback.
            pull.dismiss(token, action: onDismiss)
            return
        }
        guard playback.current, !pip.transitioning, !pip.detached else {
            pull.reset()
            return
        }
        pip.leave(playback) {
            pull.dismiss(token, action: onDismiss)
        }
    }

    private func loadVideoSession() async {
        guard !pull.isLeaving, !Task.isCancelled else { return }
        let sessionID = services.auth.session.snapshot.id
        if let existing = pip.resume(videoID: videoId, sessionID: sessionID) {
            poster = nil
            viewModel = existing.video
            commentViewModel = existing.comments
            danmakuViewModel = existing.danmaku
            pageState = existing.pageState
            playback = existing
            if case .idle = existing.danmaku.state {
                await existing.danmaku.fetch(of: videoId, apiService: services.apiService, session: services.auth.session)
            }
            guard !Task.isCancelled, existing.current else { return }
            if case .idle = existing.comments.state {
                await existing.comments.fetch(of: videoId, apiService: services.apiService, session: services.auth.session)
            }
            return
        }
        if playback != nil || viewModel.state.value == nil {
            pageState = VideoDetailPageState()
        }
        playback = nil
        // Keep initial requests independent of the adaptive layout.
        async let comments: Void = commentViewModel.fetch(
            of: videoId, apiService: services.apiService, session: services.auth.session)
        async let danmaku: Void = danmakuViewModel.fetch(
            of: videoId, apiService: services.apiService, session: services.auth.session)
        await historyManager.loadIfNeeded()
        guard !pull.isLeaving, !Task.isCancelled, services.auth.session.snapshot.id == sessionID else { return }
        await viewModel.fetchVideo(of: videoId, apiService: services.apiService, session: services.auth.session)
        guard !pull.isLeaving, !Task.isCancelled, services.auth.session.snapshot.id == sessionID else { return }
        if let url = viewModel.state.value?.videoPart.first?.m3u8URL {
            await Self.configureAudioSession()
            guard !pull.isLeaving, !Task.isCancelled, services.auth.session.snapshot.id == sessionID else { return }
            preparePlayback(url: url)
        }
        _ = await (comments, danmaku)
    }

    @concurrent
    private static func configureAudioSession() async {
        let session = AVAudioSession.sharedInstance()
        guard session.category != .playback || session.mode != .moviePlayback || !session.categoryOptions.isEmpty else {
            return
        }
        try? session.setCategory(.playback, mode: .moviePlayback)
    }

    private func preparePlayback(url: URL) {
        let player = AVPlayer(url: url)
        let history = VideoPlaybackHistoryController(historyManager: historyManager, session: services.auth.session)
        history.attach(to: player, videoID: videoId, resumeAt: historyManager.resumePosition(for: videoId))
        let value = PictureInPictureCoordinator.Playback(
            videoID: videoId, session: services.auth.session, player: player, history: history,
            video: viewModel, comments: commentViewModel, danmaku: danmakuViewModel,
            pageState: pageState)
        pip.attach(value)
        playback = value
        if autoplay { player.play() }
    }

    @ViewBuilder
    private func layout(for video: VideoItem) -> some View {
        if let playback, playback.current {
            VideoPlaybackView(
                playback: playback, poster: $poster, danmaku: danmakuViewModel.state.value ?? [],
                isLandscape: !isPortrait, isCompactLandscape: isCompactLandscape, onClose: closePlayer
            ) { player in
                layout(for: video, player: player)
            }
            .id(ObjectIdentifier(playback.player))
        } else {
            layout(for: video, player: pendingPlayer)
        }
    }

    private func layout(for video: VideoItem?, player: some View) -> some View {
        VideoDetailLayout(
            usesBlackStatusBar: usesBlackStatusBar,
            ignoresTopSafeAreaForPlayer: ignoresTopSafeAreaForPlayer
        ) {
            player.frame(maxWidth: .infinity, maxHeight: .infinity)
        } info: {
            if let video {
                info(for: video, isActive: !isShowingDetailsSheet, route: $destination)
            } else {
                Color.clear
            }
        } tabs: { showsInfoTab in
            if let video {
                tabs(for: video, showsInfoTab: showsInfoTab)
            } else {
                LoadingView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func tabs(for video: VideoItem, showsInfoTab: Bool, inSheet: Bool = false) -> some View {
        let infoRoute = inSheet ? $sheetDestination : $destination
        return VideoDetailTabs(
            videoId: videoId,
            showsInfoTab: showsInfoTab,
            addsTopPadding: verticalEdge != nil,
            commentViewModel: commentViewModel,
            danmakuViewModel: danmakuViewModel,
            pageState: pageState,
            isPresented: inSheet || !isShowingDetailsSheet,
            pull: inSheet ? nil : pull,
            canSwipeBack: !inSheet && canSwipeBack,
            onSwipeBack: inSheet ? nil : { closePlayer() },
            onOpenUser: { infoRoute.wrappedValue = .user($0) },
            info: { isActive in
                info(for: video, isActive: isActive, route: infoRoute)
            }
        )
    }

    // A page's UIHostingController isn't inside the enclosing SwiftUI navigation stack.
    // Keep pushes with the detail (or sheet) rather than nesting another stack in each page.
    private enum InfoDestination: Hashable {
        case user(Int)
        case tag(Int)
    }

    @ViewBuilder
    private func infoDestination(_ destination: InfoDestination) -> some View {
        switch destination {
        case .user(let uid):
            UserView(uid: uid, animationNamespace: animationNamespace)
        case .tag(let id):
            if let tag = viewModel.state.value?.tags.first(where: { $0.id == id }) {
                TagView(tag: tag)
            }
        }
    }

    private func info(for video: VideoItem, isActive: Bool, route: Binding<InfoDestination?>) -> some View {
        VideoDetailInfoView(
            video: video,
            pageState: pageState,
            isActive: isActive,
            onOpenUser: { route.wrappedValue = .user($0) },
            onOpenTag: { route.wrappedValue = .tag($0) },
            onShowLogin: { isShowingLogin = true }
        )
    }
}

#Preview(traits: .commonPreviewTrait) {
    @Previewable @Namespace var animationNamespace
    VideoDetailView(
        videoId: 1, pip: PictureInPictureCoordinator(), animationNamespace: animationNamespace,
        pull: VideoPullDismissal(), onDismiss: {}
    )
}
