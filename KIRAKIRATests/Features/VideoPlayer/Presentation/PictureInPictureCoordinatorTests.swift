import AVFoundation
import QuartzCore
import Testing
import UIKit

@testable import KIRAKIRA

@MainActor
struct PictureInPictureCoordinatorTests {
    private let session = AuthSession(credentials: PrivacyTestSupport.credentials())
    private let controller = MockPictureInPictureController()
    private let api = AuthTestAPIService()

    private func makePlayback(id: Int = 42, player: AVPlayer? = nil)
        -> PictureInPictureCoordinator.Playback
    {
        let player = player ?? MockPictureInPicturePlayer()
        let manager = BrowsingHistoryManager(apiService: api, session: session)
        let history = VideoPlaybackHistoryController(historyManager: manager, session: session)
        history.attach(to: player, videoID: id, resumeAt: nil)
        return .init(
            videoID: id, session: session, player: player, history: history,
            video: VideoViewModel(), comments: CommentViewModel(), danmaku: DanmakuViewModel(),
            pageState: VideoDetailPageState())
    }

    private func makeCoordinator(_ value: PictureInPictureCoordinator.Playback) -> PictureInPictureCoordinator {
        let pip = PictureInPictureCoordinator { [controller] _ in controller }
        pip.configure(inApp: true, automatic: true)
        pip.attach(value)
        return pip
    }

    @Test(arguments: [true, false], [true, false])
    func independentTriggers(inApp: Bool, automatic: Bool) {
        let player = MockPictureInPicturePlayer()
        let value = makePlayback(player: player)
        let pip = makeCoordinator(value)
        pip.configure(inApp: inApp, automatic: automatic)
        #expect(controller.automatic == automatic)
        #expect(pip.canCollapse == inApp)
        var dismissed = false
        pip.leave(value) { dismissed = true }
        #expect(dismissed && pip.detached == inApp)
        #expect((pip.playback === value) == inApp)
        #expect(pip.phase == .inline)
        pip.backgrounded()
        #expect(player.pauses == (inApp && automatic ? 0 : 1))
    }

    @Test func miniExitStopsAudioOnceAndCannotCloseAReplacement() {
        let player = MockPictureInPicturePlayer()
        let value = makePlayback(player: player)
        let pip = makeCoordinator(value)
        let host = CALayer()
        host.addSublayer(value.layer)
        pip.leave(value) {}
        pip.closeMiniPlayer(value)
        #expect(pip.playback == nil && value.layer.player === player)
        #expect(player.pauses == 1 && player.removedObservers == 1)
        let next = makePlayback(id: 99)
        pip.attach(next)
        pip.leave(next) {}
        pip.closeMiniPlayer(value)
        #expect(pip.playback === next && pip.location == .mini)
    }

    @Test(arguments: [AVPlayer.TimeControlStatus.paused, .waitingToPlayAtSpecifiedRate, .playing])
    func minimizingAndExpandingPreservePlaybackStatus(_ status: AVPlayer.TimeControlStatus) {
        let player = MockPictureInPicturePlayer(status: status)
        let value = makePlayback(player: player)
        let pip = makeCoordinator(value)
        value.model.start()
        let item = player.currentItem
        let observerCount = player.addedObservers
        #expect(pip.canCollapse && pip.showsCollapseButton)
        var dismissed = false
        pip.leave(value) { dismissed = true }
        #expect(dismissed && pip.location == .mini && pip.playback === value)
        #expect(player.timeControlStatus == status && player.currentItem === item)
        #expect(value.model.isPlaying == (status != .paused))
        let restored = pip.resume(videoID: value.videoID, sessionID: session.sessionID)
        #expect(restored === value)
        restored?.model.start()
        #expect(pip.location == .detail && pip.canCollapse)
        #expect(player.plays == 0 && player.pauses == 0)
        #expect(player.addedObservers == observerCount && player.removedObservers == 0)
        pip.close()
        #expect(player.removedObservers == observerCount)
    }

    @Test func finishedVideoClosesUnlessReplayed() {
        let player = MockPictureInPicturePlayer()
        let value = makePlayback(player: player)
        let pip = makeCoordinator(value)
        player.playbackStatus = .paused
        pip.playbackEnded()
        #expect(!pip.canCollapse && !pip.showsCollapseButton)
        value.model.isPlaying = true
        #expect(pip.canCollapse && player.plays == 1)
        pip.playbackEnded()
        pip.leave(value) {}
        #expect(pip.playback == nil && !pip.detached)
    }

    @Test func playerWithoutAnItemClosesNormally() {
        let value = makePlayback(player: AVPlayer())
        let pip = makeCoordinator(value)
        #expect(!pip.canCollapse)
        var dismissed = false
        pip.leave(value) { dismissed = true }
        #expect(dismissed && pip.playback == nil)
    }

    @Test func systemUnavailabilityDoesNotPreventLocalMinimize() {
        let value = makePlayback()
        controller.possible = false
        let pip = makeCoordinator(value)
        #expect(pip.canCollapse)
        pip.leave(value) {}
        #expect(pip.location == .mini && pip.phase == .inline)
        pip.configure(inApp: false, automatic: false)
        #expect(pip.playback === value && pip.location == .mini)
        let resumed = pip.resume(videoID: value.videoID, sessionID: session.sessionID)
        #expect(resumed === value && pip.location == .detail && !pip.canCollapse)
    }

    @Test(arguments: [true, false])
    func automaticPiPFromMiniRestoresTheMiniOrClosesOnce(restore: Bool) {
        let player = MockPictureInPicturePlayer()
        let value = makePlayback(player: player)
        let pip = makeCoordinator(value)
        pip.leave(value) {}
        controller.send(.willStart)
        controller.send(.started)
        #expect(pip.location == .mini && pip.phase == .active)
        var results: [Bool] = []
        if restore {
            controller.send(.restore { results.append($0) })
            #expect(pip.restoreVideoID == nil && pip.phase == .restoring)
            pip.surfaceReady(value.layer)
            pip.surfaceReady(value.layer)
        }
        controller.send(.willStop)
        controller.send(.stopped)
        controller.send(.stopped)
        #expect(results == (restore ? [true] : []))
        #expect((pip.location == .mini) == restore)
        #expect((pip.playback === value) == restore)
        #expect(player.removedObservers == (restore ? 0 : 1))
    }

    @Test func failedAutomaticStartKeepsMiniAvailable() {
        let player = MockPictureInPicturePlayer()
        let value = makePlayback(player: player)
        let pip = makeCoordinator(value)
        pip.leave(value) {}
        controller.send(.willStart)
        controller.send(.failed)
        controller.send(.started)
        #expect(pip.phase == .inline && pip.location == .mini && pip.playback === value)
        #expect(player.pauses == 1 && player.removedObservers == 0)
    }

    @Test func committedPullMinimizesOnceWithoutWaitingForAVKit() throws {
        let player = MockPictureInPicturePlayer()
        let value = makePlayback(player: player)
        let pip = makeCoordinator(value)
        let pull = VideoPullDismissal()
        var dismissals = 0
        pull.begin(height: 874)
        pull.move(210)
        #expect(pull.end(translation: 210, velocity: 800, velocityX: -140))
        #expect(pull.releaseVelocity == CGPoint(x: -140, y: 800))
        let token = try #require(pull.requestClose())
        for _ in 0..<2 {
            pip.leave(value) { pull.dismiss(token) { dismissals += 1 } }
        }
        pull.cancel()
        #expect(dismissals == 1 && pull.distance == 200 && pip.location == .mini)
        #expect(pip.phase == .inline && player.removedObservers == 0)
        pip.close()
        #expect(player.removedObservers == 1 && player.pauses == 1)
    }

    @Test func collapsingAndReplacingFloatingPlaybackTransfersOnlyOneLayer() throws {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 384, height: 820)
        let value = makePlayback()
        let pip = makeCoordinator(value)
        let controller = VideoTransitionController()
        controller.view.frame = window.bounds
        let host = UIViewController()
        let mini = MiniPlayerStage()
        controller.miniPlayer = mini
        controller.install(host, videoID: value.videoID, source: nil, pull: VideoPullDismissal(), pip: pip)
        window.addSubview(controller.view)
        let inline = VideoPlayerUIView(frame: CGRect(x: 0, y: 60, width: 384, height: 216))
        host.view.addSubview(inline)
        inline.bind(value.layer, pip: pip)

        // Dragging transforms the whole page together without detaching the live video early.
        controller.move(from: CGPoint(x: 192, y: 168), by: CGPoint(x: 0, y: 80), progress: 0.5)
        #expect(value.layer.superlayer === inline.layer && value.miniPlayer == nil)
        controller.restore(animated: false)
        #expect(value.layer.superlayer === inline.layer && value.miniPlayer == nil)

        var collapsed = false
        pip.leave(value) {
            collapsed = mini.collapse(from: controller, pip: pip, pageView: host.view)
        }
        #expect(collapsed && value.miniPlayer === mini)
        let floatingLayer = try #require(value.layer.superlayer)
        #expect(floatingLayer !== inline.layer)
        inline.unbind()
        #expect(value.layer.superlayer === floatingLayer && pip.location == .mini)

        pip.attach(makePlayback(id: 99))
        #expect(value.layer.superlayer == nil && value.layer.player == nil)
        #expect(mini.superview == nil && pip.location == .detail)
    }

    @Test func firstCollapseWithFreshAvailableAreaStartsCollapsingAnimation() throws {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 384, height: 820)
        window.isHidden = false
        let value = makePlayback()
        let pip = makeCoordinator(value)
        let controller = VideoTransitionController()
        controller.view.frame = window.bounds
        let host = UIViewController()
        let mini = MiniPlayerStage()
        controller.miniPlayer = mini
        controller.install(host, videoID: value.videoID, source: nil, pull: VideoPullDismissal(), pip: pip)
        window.addSubview(controller.view)
        defer {
            pip.close()
            controller.view.removeFromSuperview()
            window.isHidden = true
        }
        let inline = VideoPlayerUIView(frame: CGRect(x: 0, y: 60, width: 384, height: 216))
        host.view.addSubview(inline)
        inline.bind(value.layer, pip: pip)
        window.layoutIfNeeded()

        var collapsed = false
        pip.leave(value) {
            collapsed = mini.collapse(from: controller, pip: pip, pageView: host.view)
        }
        #expect(collapsed && mini.isCollapsing)
    }

    @Test func leavingWithoutPiPKeepsOnlyTheDisplayedFrameUntilDismissal() {
        let player = MockPictureInPicturePlayer()
        let value = makePlayback(player: player)
        let host = CALayer()
        host.addSublayer(value.layer)
        let pip = makeCoordinator(value)
        pip.configure(inApp: false, automatic: true)
        var dismissals = 0
        pip.leave(value) { dismissals += 1 }
        pip.leave(value) { dismissals += 1 }
        pip.close()
        #expect(dismissals == 1)
        #expect(pip.playback == nil && value.layer.player === player)
        #expect(player.pauses == 1 && player.removedObservers == 1)
    }

    @Test(arguments: [true, false])
    func restoringOrReopeningReusesTheSource(system: Bool) async {
        let player = MockPictureInPicturePlayer()
        let value = makePlayback(player: player)
        let pip = makeCoordinator(value)
        let pages = value.pageState
        pages.select(.comments, showsInfoTab: true)
        pages.commentDraft = "Not sent"
        PageScrollState<String>.Viewport().record("comment", in: pages.commentsScroll)
        if system {
            controller.send(.willStart)
            controller.send(.started)
        }
        pip.leave(value) {}
        var results: [Bool] = []
        if system {
            controller.send(.willStop)
            controller.send(.restore { results.append($0) })
            #expect(pip.restoreVideoID == 42)
        }
        #expect(pip.resume(videoID: 99, sessionID: session.sessionID) == nil)
        let resumed = pip.resume(videoID: 42, sessionID: session.sessionID)
        #expect(resumed === value && resumed?.history === value.history && resumed?.player === player)
        #expect(resumed?.pageState === pages)
        #expect(resumed?.pageState.selection == .comments && resumed?.pageState.commentDraft == "Not sent")
        #expect(resumed?.pageState.commentsScroll.bookmark == "comment")
        #expect(resumed?.comments === value.comments && resumed?.danmaku === value.danmaku)
        pip.surfaceReady(AVPlayerLayer())
        #expect(results.isEmpty && controller.stops == 0)
        pip.surfaceReady(value.layer)
        pip.surfaceReady(value.layer)
        controller.send(.stopped)
        #expect(results == (system ? [true] : []))
        #expect(controller.stops == 0)
        #expect(player.pauses == 0 && pip.phase == .inline && !pip.detached)
        #expect(player.addedObservers == 1 && player.removedObservers == 0)
        pip.close()
        pip.close()
        #expect(player.removedObservers == 1)
        #expect(await api.requestCount == 0)
    }

    @Test(arguments: [true, false])
    func backgroundPlaybackKeepsDetailAndOnlyPausesOnClose(restore: Bool) {
        let player = MockPictureInPicturePlayer()
        let value = makePlayback(player: player)
        let pip = makeCoordinator(value)
        controller.send(.willStart)
        controller.send(.started)
        #expect(!pip.detached)
        var results: [Bool] = []
        if restore {
            controller.send(.restore { results.append($0) })
            #expect(pip.restoreVideoID == nil && results.isEmpty)
            pip.surfaceReady(value.layer)
        }
        controller.send(.willStop)
        controller.send(.stopped)
        #expect(results == (restore ? [true] : []))
        #expect(player.pauses == (restore ? 0 : 1))
        #expect(pip.playback === value)
    }

    @Test(arguments: [true, false])
    func invalidatedSessionRejectsPendingAndLateRestoration(logout: Bool) {
        let value = makePlayback()
        let pip = makeCoordinator(value)
        let late = controller.onEvent
        pip.leave(value) {}
        controller.send(.willStart)
        controller.send(.started)
        var results: [Bool] = []
        controller.send(.restore { results.append($0) })
        session.activate(logout ? nil : PrivacyTestSupport.credentials())
        #expect(pip.resume(videoID: 42, sessionID: session.sessionID) == nil)
        pip.close()
        let next = makePlayback(id: 99)
        pip.attach(next)
        late?(.restore { results.append($0) })
        late?(.stopped)
        pip.surfaceReady(value.layer)
        #expect(results == [false, false])
        #expect(pip.playback === next && controller.stops == 1)
    }

    @Test func replacementStopsOldVideoAndIgnoresDelayedStart() {
        let value = makePlayback()
        let pip = makeCoordinator(value)
        let late = controller.onEvent
        var dismissed = false
        pip.leave(value) { dismissed = true }
        controller.send(.willStart)
        let next = makePlayback(id: 99)
        pip.attach(next)
        late?(.started)
        #expect(dismissed && pip.playback === next && controller.stops == 1)
        #expect(value.layer.player == nil)
    }

    @Test(arguments: [true, false])
    func replacementNeverInheritsPages(changeAccount: Bool) {
        let first = makePlayback()
        let pip = makeCoordinator(first)
        first.pageState.commentDraft = "Private draft"
        first.pageState.select(.danmakus, showsInfoTab: true)
        first.pageState.reactions.dislike.toggle()
        if changeAccount { session.activate(PrivacyTestSupport.credentials()) }
        let nextID = changeAccount ? first.videoID : 99
        #expect(pip.resume(videoID: nextID, sessionID: session.sessionID) == nil)
        let next = makePlayback(id: nextID)
        pip.attach(next)
        #expect(pip.playback?.pageState !== first.pageState)
        #expect(next.pageState.commentDraft.isEmpty && next.pageState.selection == .info)
        #expect(!next.pageState.reactions.dislike.isSelected)
    }

    @Test func closeReleasesTheDraftEvenWhenReopeningTheSameVideo() {
        let pip = makeCoordinator(makePlayback())
        let released = { [weak pages = pip.playback?.pageState] in pages == nil }
        pip.playback?.pageState.commentDraft = "Not sent"
        #expect(!released())
        pip.close()
        #expect(released())
        pip.attach(makePlayback())
        #expect(pip.playback?.pageState.commentDraft == "")
    }

    @Test func cancelledRestorationCompletesOnlyOnce() {
        let value = makePlayback()
        let pip = makeCoordinator(value)
        pip.leave(value) {}
        controller.send(.willStart)
        controller.send(.started)
        var results: [Bool] = []
        controller.send(.restore { results.append($0) })
        pip.cancelRestore()
        pip.surfaceReady(value.layer)
        controller.send(.stopped)
        #expect(results == [false] && pip.restoreVideoID == nil && pip.playback == nil)
    }

    @Test func unsupportedDeviceUsesLocalMiniAndPausesInBackground() {
        let player = MockPictureInPicturePlayer()
        let value = makePlayback(player: player)
        let pip = PictureInPictureCoordinator { _ in nil }
        pip.configure(inApp: true, automatic: true)
        pip.attach(value)
        #expect(pip.canCollapse)
        var dismissed = false
        pip.leave(value) { dismissed = true }
        #expect(dismissed && pip.playback === value && pip.location == .mini)
        pip.backgrounded()
        #expect(player.pauses == 1)
    }

    @Test func reopeningAnActiveSystemPlayerStopsItOnlyOnce() {
        let value = makePlayback()
        let pip = makeCoordinator(value)
        pip.leave(value) {}
        controller.send(.willStart)
        controller.send(.started)
        #expect(pip.resume(videoID: 42, sessionID: session.sessionID) === value)
        pip.surfaceReady(value.layer)
        pip.surfaceReady(value.layer)
        controller.send(.stopped)
        #expect(controller.stops == 1 && pip.location == .detail && pip.playback === value)
    }

    @Test(arguments: [true, false])
    func endOfPlaybackReleasesDetachedPlayer(system: Bool) {
        let value = makePlayback()
        let pip = makeCoordinator(value)
        pip.leave(value) {}
        if system {
            controller.send(.willStart)
            controller.send(.started)
        }
        pip.playbackEnded()
        #expect(!pip.canCollapse && pip.playback == nil)
        #expect(controller.stops == (system ? 1 : 0))
    }
}
