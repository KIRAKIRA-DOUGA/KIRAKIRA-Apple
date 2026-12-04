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
    private var historyManager: BrowsingHistoryManager { services.history }
    @State private var playbackHistoryController: VideoPlaybackHistoryController?
    @State private var showingView: VideoPlayerTab = .info
    @Namespace private var namespace
    @State private var countLike = 0
    @State private var countDislike = 0
    @State private var countCollected = 0
    @State private var liked = false
    @State private var disliked = false
    @State private var collected = false
    @State private var isCompactLandscape = false
    @State private var isPortrait = true
    @State private var hasDeviceHinge = false
    @State private var player: AVPlayer?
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
        guard let uid = viewModel.state.value?.video.uploaderInfo?.uid else { return nil }
        return services.relationships.relationship(for: uid)
    }

    private func like() {
        liked = !liked
        if liked {
            countLike += 1
        } else {
            countLike -= 1
        }
    }

    private func dislike() {
        disliked = !disliked
        if disliked {
            countDislike += 1
        } else {
            countDislike -= 1
        }
    }

    private func collect() {
        collected = !collected
        if collected {
            countCollected += 1
        } else {
            countCollected -= 1
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let videoDto = viewModel.state.value {
                    content(video: videoDto.video)
                        .transition(.opacity)
                } else {
                    Color.clear
                }
            }
            .overlay {
                switch viewModel.state {
                case .idle, .loading(previous: nil):
                    LoadingView()
                case .error(let msg):
                    ErrorView(errorMessage: msg)
                default:
                    EmptyView()
                }
            }
            .animation(.easeInOut(duration: 0.25), value: viewModel.state)
            .task(id: UserProfileLoadKey(uid: videoId, sessionID: services.auth.session.snapshot.id)) {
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
                if verticalEdge != nil || player == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close, action: { dismiss() })
                    }
                }
                if verticalEdge != nil && verticalSizeClass == .compact && viewModel.state.value != nil {
                    ToolbarItem(placement: .primaryAction) {
                        Button(.videoTabInfo, systemImage: "sidebar.trailing") {
                            isShowingDetailsSheet = true
                        }
                    }
                }
            }
            .toolbarVisibility(verticalEdge == nil && player != nil ? .hidden : .automatic, for: .navigationBar)
            .toolbarVisibility(.visible, for: .statusBar)
            .toolbarColorScheme(usesBlackStatusBar ? .dark : nil, for: .statusBar)
            .toolbarBackground(.black, for: .statusBar)
            .toolbarBackgroundVisibility(usesBlackStatusBar ? .visible : .hidden, for: .statusBar)
            .sheet(isPresented: $isShowingDetailsSheet) {
                if let video = viewModel.state.value?.video {
                    NavigationStack {
                        secondaryContent(video: video, showsInfoTab: true)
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
        .onHingeChange { _, newContext in
            hasDeviceHinge = newContext.hinge != nil
        }
        .onGeometryChange(for: Bool?.self) { geometry in
            guard geometry.size.width > 0, geometry.size.height > 0 else { return nil }
            let width = geometry.size.width + geometry.safeAreaInsets.leading + geometry.safeAreaInsets.trailing
            let height = geometry.size.height + geometry.safeAreaInsets.top + geometry.safeAreaInsets.bottom
            return height >= width
        } action: { newValue in
            guard let newValue else { return }
            isPortrait = newValue
        }
        .modifier(VideoPlaybackGeometryObserver { isCompactLandscape = $0 })
    }

    @ViewBuilder
    func content(video: VideoItem) -> some View {
        GeometryReader { geometry in
            let idealHorizontalRatio: CGFloat = geometry.size.width >= 1000 ? 2 / 3 : 3 / 5
            let verticalPlayerHeight = min(geometry.size.width * 9 / 16, geometry.size.height * 0.42)
            let horizontalMaxPlayerHeight = geometry.size.height > 0 ? geometry.size.height * 0.65 : nil

            ArrangementView {
                VideoDetailPrimaryPane(
                    horizontalMaxPlayerHeight: horizontalMaxPlayerHeight,
                    extendsBackgroundIntoSafeArea: usesBlackStatusBar,
                    ignoresTopSafeArea: ignoresTopSafeAreaForPlayer
                ) {
                    videoPlayer(video: video)
                } info: {
                    info(video: video)
                }
                .layoutPriority(1)
                .splitArrangementLayoutRatio(minHorizontal: 0.5, idealHorizontal: idealHorizontalRatio)
                .splitArrangementLayoutSize(minWidth: 320, idealHeight: verticalPlayerHeight)
            } secondary: {
                VideoDetailSecondaryPane { showsInfoTab in
                    secondaryContent(video: video, showsInfoTab: showsInfoTab)
                }
            }
            .arrangementViewStyle(.split)
        }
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

    @ViewBuilder
    private func secondaryContent(video: VideoItem, showsInfoTab: Bool) -> some View {
        let activeTab: VideoPlayerTab =
            if !showsInfoTab && showingView == .info {
                .comments
            } else {
                showingView
            }
        let tabSelection = Binding<VideoPlayerTab>(
            get: { activeTab },
            set: { showingView = $0 }
        )

        VStack {
            switch activeTab {
            case .info:
                info(video: video)
            case .comments:
                comments
            case .danmakus:
                danmaku
            }
        }
        .safeAreaBar(edge: .top) {
            VStack {
                Picker(.videoTabPicker, selection: tabSelection) {
                    if showsInfoTab {
                        Text(.videoTabInfo).tag(VideoPlayerTab.info)
                    }
                    Text(.videoTabComment).tag(VideoPlayerTab.comments)
                    Text(.videoTabDanmaku).tag(VideoPlayerTab.danmakus)
                }
                .pickerStyle(.segmented)
                .padding(.top, verticalEdge != nil ? 8 : nil)
                .padding(.horizontal)

                if activeTab == .comments {
                    HStack {
                        Spacer()

                        Button {

                        } label: {
                            Text(verbatim: "1 / 6")
                        }

                        Button {

                        } label: {
                            Label {
                                Text(.videoSortByTime)
                            } icon: {
                                Image(systemName: "arrow.down")
                            }

                        }
                    }
                    .font(.caption)
                    .padding(.horizontal)
                    .buttonStyle(.glass)
                }
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
    }

    @ViewBuilder
    func info(video: VideoItem) -> some View {
        ScrollView {
            infoContent(video: video)
        }
    }

    @ViewBuilder
    private func infoContent(video: VideoItem) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                if let uploader = video.uploaderInfo {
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

                if let uploader = video.uploaderInfo {
                    let relationship = services.relationships.relationship(for: uploader.uid)
                    if !relationship.isSelf {
                        Button {
                            if services.auth.isAuthenticated {
                                Task { await services.relationships.toggleFollow(uid: uploader.uid) }
                            } else {
                                isShowingLogin = true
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
            .task(id: UserProfileLoadKey(uid: video.uploaderInfo?.uid, sessionID: services.auth.session.snapshot.id)) {
                guard let uploader = video.uploaderInfo else { return }
                services.relationships.seedUploader(
                    uid: uploader.uid,
                    isFollowing: uploader.isFollowing,
                    isSelf: uploader.isSelf,
                    session: services.auth.session.snapshot
                )
            }

            VStack(alignment: .leading, spacing: 16) {
                Text(video.title)
                    .font(.title2)
                    .bold()
                    .textSelection(.enabled)

                HStack(spacing: 20) {
                    if let watchedCount = video.watchedCount {
                        Label {
                            Text(watchedCount, format: .number)
                        } icon: {
                            Image(systemName: "play")
                        }
                    }

                    if let uploadDate = video.uploadDate {
                        Label {
                            Text(uploadDate, format: .smart)
                        } icon: {
                            Image(systemName: "calendar")
                        }

                    }

                    Label(video.videoCategory, systemImage: "square.grid.2x2")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .contentTransition(.numericText())

                Text(video.description)
                    .textSelection(.enabled)
            }

            // 操作
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    Button(action: {}) {  // 使用我认为最扯淡但是居然真的可行的方式实现连体按钮
                        HStack(spacing: 24) {
                            Button(action: { like() }) {
                                Image(systemName: "hand.thumbsup")
                                    .symbolVariant(liked ? .fill : .none)
                                    .frame(width: 20, height: 20)

                                Text(countLike, format: .number)
                                    .contentTransition(.numericText(value: Double(countLike)))
                            }
                            .foregroundStyle(liked ? .accent : .primary)
                            .sensoryFeedback(.success, trigger: liked) { oldValue, newValue in
                                return newValue
                            }

                            Button(action: { dislike() }) {
                                Image(systemName: "hand.thumbsdown")
                                    .symbolVariant(disliked ? .fill : .none)
                                    .frame(width: 20, height: 20)

                                Text(countDislike, format: .number)
                                    .contentTransition(.numericText(value: Double(-countDislike)))
                            }
                            .foregroundStyle(disliked ? .accent : .primary)
                        }.buttonStyle(.plain)
                    }

                    Button(action: { collect() }) {
                        Image(systemName: "star")
                            .symbolVariant(collected ? .fill : .none)
                            .frame(width: 20, height: 20)

                        Text(countCollected, format: .number)
                            .contentTransition(.numericText(value: Double(countCollected)))
                    }
                    .foregroundStyle(collected ? .accent : .primary)
                    .sensoryFeedback(.success, trigger: collected) { oldValue, newValue in
                        return newValue
                    }

                    Group {
                        Button(action: {}) {
                            Label(.download, systemImage: "arrow.down")
                                .frame(width: 20, height: 20)
                        }

                        Button(action: {}) {
                            Label(.share, systemImage: "square.and.arrow.up")
                                .frame(width: 20, height: 20)
                        }

                        Menu {
                            Button(.report, systemImage: "exclamationmark.bubble", action: {})
                            Button(.checkThumbnail, systemImage: "photo", action: {})
                        } label: {
                            Label(.menuMore, systemImage: "ellipsis")
                                .frame(width: 20, height: 20)
                        }
                    }
                    .labelStyle(.iconOnly)
                    .buttonBorderShape(.circle)
                }
                .monospacedDigit()
                .contentTransition(.symbolEffect(.replace.offUp.byLayer))
                .buttonStyle(.bordered)
                .foregroundStyle(.primary)
            }
            .scrollClipDisabled()

            ScrollView(.horizontal, showsIndicators: false) {
                Button {
                    isShowingEditTag = true
                } label: {
                    Text(.videoOpenTagEditor)
                }
            }
            .scrollClipDisabled()
        }
        .padding()
    }

    var comments: some View {
        CommentsView(videoId: videoId, commentViewModel: commentViewModel)
    }

    var danmaku: some View {
        DanmakuView(videoId: videoId, danmakuViewModel: danmakuViewModel)
            .padding(.horizontal)
    }
}

private enum VideoPlayerTab: Hashable, CaseIterable {
    case info
    case comments
    case danmakus
}

private struct VideoDetailPrimaryPane<Player: View, Info: View>: View {
    @Environment(\.splitArrangementAxis) private var splitAxis
    let horizontalMaxPlayerHeight: CGFloat?
    let extendsBackgroundIntoSafeArea: Bool
    let ignoresTopSafeArea: Bool
    @ViewBuilder let player: () -> Player
    @ViewBuilder let info: () -> Info

    private var playerBackgroundSafeAreaEdges: Edge.Set {
        guard extendsBackgroundIntoSafeArea else { return [] }
        return splitAxis == .horizontal ? [.top, .leading] : [.top, .horizontal]
    }

    var body: some View {
        VStack(spacing: 0) {
            playerContainer
            if splitAxis == .horizontal {
                info()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private var playerContainer: some View {
        if splitAxis == .horizontal {
            Color.clear
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .frame(maxHeight: horizontalMaxPlayerHeight)
                .overlay {
                    player()
                }
                .background(.black, ignoresSafeAreaEdges: playerBackgroundSafeAreaEdges)
                .ignoresSafeArea(edges: ignoresTopSafeArea ? .top : [])
                .layoutPriority(1)
        } else {
            player()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .background(.black, ignoresSafeAreaEdges: playerBackgroundSafeAreaEdges)
                .ignoresSafeArea(edges: ignoresTopSafeArea ? .top : [])
                .layoutPriority(1)
        }
    }
}

private struct VideoDetailSecondaryPane<Content: View>: View {
    @Environment(\.splitArrangementAxis) private var splitAxis
    @ViewBuilder let content: (_ showsInfoTab: Bool) -> Content

    var body: some View {
        content(splitAxis != .horizontal)
    }
}

#Preview(traits: .commonPreviewTrait) {
    @Previewable @Namespace var animationNamespace
    VideoDetailView(videoId: 1, animationNamespace: animationNamespace)
}
