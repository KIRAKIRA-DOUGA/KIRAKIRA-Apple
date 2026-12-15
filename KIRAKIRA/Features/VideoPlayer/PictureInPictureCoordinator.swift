import AVKit
import Combine
import Observation

enum PictureInPictureEvent {
    case willStart, started, failed, willStop, stopped
    case restore((Bool) -> Void)
}

@MainActor
protocol PictureInPictureControlling: AnyObject {
    var possible: Bool { get }
    var automatic: Bool { get set }
    var onEvent: ((PictureInPictureEvent) -> Void)? { get set }
    func stop()
}

@MainActor
private final class SystemPictureInPicture: NSObject, PictureInPictureControlling, AVPictureInPictureControllerDelegate
{
    private let controller: AVPictureInPictureController
    var onEvent: ((PictureInPictureEvent) -> Void)?
    var possible: Bool { controller.isPictureInPicturePossible }
    var automatic: Bool {
        get { controller.canStartPictureInPictureAutomaticallyFromInline }
        set { controller.canStartPictureInPictureAutomaticallyFromInline = newValue }
    }

    init?(layer: AVPlayerLayer) {
        guard AVPictureInPictureController.isPictureInPictureSupported(),
            let controller = AVPictureInPictureController(playerLayer: layer)
        else { return nil }
        self.controller = controller
        super.init()
        controller.delegate = self
    }

    func stop() { controller.stopPictureInPicture() }

    func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
        onEvent?(.willStart)
    }
    func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        onEvent?(.started)
    }
    func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        onEvent?(.failed)
    }
    func pictureInPictureControllerWillStopPictureInPicture(_ controller: AVPictureInPictureController) {
        onEvent?(.willStop)
    }
    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        onEvent?(.stopped)
    }
    func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        guard let onEvent else {
            completionHandler(false)
            return
        }
        onEvent(.restore(completionHandler))
    }
}

/// One scene owns the player, its source layer and the history attachment across every presentation.
@MainActor @Observable
final class PictureInPictureCoordinator {
    final class Playback {
        let videoID: Int
        let session: AuthSession
        let sessionID: UUID
        let player: AVPlayer
        let layer: AVPlayerLayer
        let model: VideoPlaybackModel
        weak var miniPlayer: MiniPlayerStage?
        let history: VideoPlaybackHistoryController
        let video: VideoViewModel
        let comments: CommentViewModel
        let danmaku: DanmakuViewModel
        let pageState: VideoDetailPageState

        init(
            videoID: Int, session: AuthSession, player: AVPlayer, history: VideoPlaybackHistoryController,
            video: VideoViewModel, comments: CommentViewModel, danmaku: DanmakuViewModel,
            pageState: VideoDetailPageState
        ) {
            self.videoID = videoID
            self.session = session
            sessionID = session.snapshot.id
            self.player = player
            model = VideoPlaybackModel(player: player)
            self.history = history
            self.video = video
            self.comments = comments
            self.danmaku = danmaku
            self.pageState = pageState
            layer = AVPlayerLayer(player: player)
            layer.videoGravity = .resizeAspect
        }

        var current: Bool { session.snapshot.id == sessionID }
    }

    enum Phase { case inline, starting, active, restoring, stopping }

    // AVKit can take over either app surface. Only .system has no app surface
    // to restore to (the user closed the detail while already in system PiP).
    enum Location { case detail, mini, system }
    private(set) var location: Location = .detail
    var detached: Bool { location != .detail }

    private(set) var playback: Playback?
    private(set) var phase: Phase = .inline {
        didSet { playback?.miniPlayer?.updateSystemPlayback(phase: phase) }
    }
    private(set) var restoreVideoID: Int?
    private var returnedToPlayer = false
    private var inApp = false
    private var automatic = false
    @ObservationIgnored private var controller: (any PictureInPictureControlling)?
    @ObservationIgnored private let makeController: @MainActor (AVPlayerLayer) -> (any PictureInPictureControlling)?
    @ObservationIgnored private var endObserver: AnyCancellable?
    @ObservationIgnored private var restoration: ((Bool) -> Void)?
    @ObservationIgnored private var restoreTimeout: Task<Void, Never>?

    init(
        makeController: @escaping @MainActor (AVPlayerLayer) -> (any PictureInPictureControlling)? = {
            SystemPictureInPicture(layer: $0)
        }
    ) {
        self.makeController = makeController
    }

    isolated deinit { close() }

    var canCollapse: Bool {
        guard let playback, playback.current, !detached else { return false }
        if phase == .active { return true }
        // The local panel can host the same item even while paused or waiting for data.
        return inApp && phase == .inline && playback.model.canPlay && !playback.model.hasEnded
    }

    var transitioning: Bool { phase == .starting || phase == .restoring || phase == .stopping }

    var showsCollapseButton: Bool { canCollapse || detached }

    func configure(inApp: Bool, automatic: Bool) {
        self.inApp = inApp
        self.automatic = automatic
        controller?.automatic = automatic
    }

    func attach(_ value: Playback) {
        guard value.current, playback !== value else { return }
        close()
        playback = value
        controller = makeController(value.layer)
        controller?.automatic = automatic
        controller?.onEvent = { [weak self, weak value] event in
            guard let self, let value, self.playback === value, value.current else {
                if case .restore(let completion) = event { completion(false) }
                return
            }
            self.handle(event)
        }
        if let item = value.player.currentItem {
            endObserver = NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: item)
                .receive(on: DispatchQueue.main)
                .sink { [weak self, weak value] _ in
                    guard let self, let value, self.playback === value else { return }
                    self.playbackEnded()
                }
        }
    }

    /// A local minimize is synchronous and never asks AVKit to start PiP.
    func leave(_ value: Playback, dismiss: () -> Void) {
        guard playback === value, value.current, !detached, !transitioning else { return }
        if phase == .active {
            location = .system
        } else if canCollapse {
            location = .mini
        } else {
            close(keepingDisplayedFrame: true)
        }
        dismiss()
    }

    func backgrounded() {
        playback?.history.flush()
        if phase == .inline && (!automatic || controller?.possible != true) { playback?.player.pause() }
    }

    func resume(videoID: Int, sessionID: UUID) -> Playback? {
        guard let playback, playback.videoID == videoID, playback.sessionID == sessionID, playback.current else {
            return nil
        }
        if detached {
            if location == .mini { location = .detail }
            if phase != .inline { phase = .restoring }
        }
        return playback
    }

    /// Wait for the actual source layer to be back in a window, not a network request or an animation delay.
    func surfaceReady(_ layer: AVPlayerLayer) {
        guard phase == .restoring, playback?.layer === layer, playback?.current == true else { return }
        if location == .system { location = .detail }
        returnedToPlayer = true
        phase = .stopping
        if restoration != nil { finishRestore(true) } else { controller?.stop() }
    }

    private func handle(_ event: PictureInPictureEvent) {
        switch event {
        case .willStart:
            if phase == .inline { phase = .starting }
        case .started:
            guard phase == .starting else { return }
            phase = .active
        case .failed:
            guard phase == .starting else { return }
            phase = .inline
            playback?.player.pause()
        case .restore(let completion):
            guard restoration == nil, let playback, phase == .active || phase == .stopping || phase == .restoring else {
                completion(false)
                return
            }
            if returnedToPlayer {
                completion(true)
                return
            }
            restoration = completion
            if location == .system {
                restoreVideoID = playback.videoID
            } else {
                phase = .restoring
            }
            // A scene may be unable to present (for example while another modal is being dismissed).
            restoreTimeout = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                self?.cancelRestore()
            }
        case .willStop:
            if phase == .active { phase = .stopping }
        case .stopped:
            guard phase != .inline else { return }
            let restored = returnedToPlayer
            returnedToPlayer = false
            phase = .inline
            finishRestore(false)
            if detached && !restored {
                close()
            } else if !restored {
                playback?.player.pause()
                playback?.history.flush()
            }
        }
    }

    func cancelRestore() {
        guard restoration != nil else { return }
        phase = .active
        finishRestore(false)
    }

    private func finishRestore(_ success: Bool) {
        let completion = restoration
        restoration = nil
        restoreVideoID = nil
        restoreTimeout?.cancel()
        restoreTimeout = nil
        completion?(success)
    }

    func playbackEnded() {
        playback?.model.markEnded()
        playback?.history.flush()
        if detached {
            close()
        } else if phase != .inline {
            phase = .stopping
            controller?.stop()
        }
    }

    /// End playback and history immediately. The outgoing panel owns the
    /// paused layer until its exit finishes, even if another video opens.
    func closeMiniPlayer(_ value: Playback) {
        guard playback === value, location == .mini, phase == .inline else { return }
        value.miniPlayer = nil
        close(keepingDisplayedFrame: true)
    }

    func close() { close(keepingDisplayedFrame: false) }

    private func close(keepingDisplayedFrame: Bool) {
        let old = controller
        let shouldStop = phase != .inline
        old?.onEvent = nil
        controller = nil
        endObserver = nil
        phase = .inline
        location = .detail
        returnedToPlayer = false
        playback?.player.pause()
        playback?.model.stop()
        playback?.history.stop()
        playback?.miniPlayer?.removePlayer(returningToDetail: keepingDisplayedFrame)
        // Keep the last paused frame through the return animation. The outgoing detail
        // owns the layer until it disappears; it is no longer a resumable session.
        if !keepingDisplayedFrame || playback?.layer.superlayer == nil {
            playback?.layer.player = nil
            playback?.player.replaceCurrentItem(with: nil)
        }
        playback = nil
        finishRestore(false)
        if shouldStop { old?.stop() }
    }
}
