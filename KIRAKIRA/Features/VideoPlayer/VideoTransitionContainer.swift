import SwiftUI
import UIKit

/// Present from this scene, not the application's key window. UIKit's zoom options
/// let the player opt in to the system pan without giving the pager a second gesture.
struct VideoTransitionContainer: UIViewControllerRepresentable {
    let presentation: VideoPresentation?
    let pip: PictureInPictureCoordinator
    let namespace: Namespace.ID
    let onDismiss: (Int) -> Void
    @Environment(AppServices.self) private var services
    @Environment(\.openVideo) private var openVideo
    @Environment(\.selectTab) private var selectTab
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale

    func makeUIViewController(context: Context) -> Presenter { Presenter() }

    func updateUIViewController(_ presenter: Presenter, context: Context) {
        presenter.scene.phase = scenePhase
        let mini = presenter.miniPlayer
        mini.onExpand = { [weak presenter, openVideo] id in
            guard let presenter, presenter.detail == nil else { return }
            openVideo(videoId: id)
        }
        guard let presentation else { return }
        if let current = presenter.detail, current.videoID == presentation.videoId {
            if scenePhase != .active { current.pull.cancel() }
            return
        }
        guard let window = presenter.viewIfLoaded?.window else { return }
        let controller = presenter.detail ?? VideoTransitionController()
        let resuming = pip.playback?.videoID == presentation.videoId
        if resuming, pip.location == .mini, pip.transitioning { return }
        let source = resuming || reduceMotion || presentation.source?.zoomView(in: window) == nil
            ? nil : presentation.source
        let pull = VideoPullDismissal()
        let detail = VideoDetailView(
            videoId: presentation.videoId, pip: pip, animationNamespace: namespace,
            poster: resuming ? nil : CFImageView.cachedImage(for: presentation.posterImageID),
            pull: pull, onDismiss: { [weak controller, weak pull] in
                guard let controller, controller.pull === pull else { return }
                controller.close()
            }
        )
        let host = UIHostingController(rootView: VideoSceneContent(scene: presenter.scene, content: detail)
            .environment(services)
            .environment(\.openVideo, openVideo)
            .environment(\.selectTab, selectTab)
            .environment(\.locale, locale))
        controller.install(host, videoID: presentation.videoId, source: source, pull: pull, pip: pip)
        controller.miniPlayer = mini
        if resuming, pip.location == .mini {
            if pip.phase == .inline {
                mini.prepareExpansion(into: controller)
            } else {
                // The system window owns the picture. Restore directly into the detail.
                mini.removePlayer(returningToDetail: false)
            }
        }
        controller.onDismiss = { [weak presenter, weak controller, onDismiss] id in
            guard let presenter, presenter.detail === controller else { return }
            presenter.detail = nil
            onDismiss(id)
        }
        if presenter.detail == nil {
            presenter.detail = controller
            presenter.present(controller, animated: !resuming)
        }
    }

    static func dismantleUIViewController(_ presenter: Presenter, coordinator: ()) {
        presenter.miniPlayer.dismantle()
    }

    final class Presenter: UIViewController {
        let scene = VideoSceneState()
        let miniPlayer = MiniPlayerStage()
        weak var detail: VideoTransitionController?

        override func loadView() {
            let overlay = PlayerOverlay()
            view = overlay
            miniPlayer.dockingHost = overlay
        }

        private final class PlayerOverlay: UIView {
            override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
                let hit = super.hitTest(point, with: event)
                return hit === self ? nil : hit
            }
        }
    }
}

// A separately presented UIHostingController can report .background while its
// window is active. Forward the presenting scene's changes without rebuilding the player.
@MainActor @Observable
final class VideoSceneState {
    var phase: ScenePhase = .background
}

private struct VideoSceneContent<Content: View>: View {
    let scene: VideoSceneState
    let content: Content

    var body: some View {
        content.environment(\.scenePhase, scene.phase)
    }
}

final class VideoTransitionController: UIViewController {
    private(set) var videoID = 0
    private(set) var pull = VideoPullDismissal()
    var onDismiss: ((Int) -> Void)?
    private var host: UIViewController?
    private var source: VideoCardSource?
    private weak var pip: PictureInPictureCoordinator?
    private let card = UIView()
    weak var miniPlayer: MiniPlayerStage?
    private var size: CGSize = .zero

    var canUseNativePan: Bool {
        guard let pip, !pip.transitioning, !pip.canCollapse, presentedViewController == nil else { return false }
        return source?.zoomView(in: view.window) != nil
    }

    var canBeginEdgeBack: Bool {
        !isBeingDismissed && !isBeingPresented && presentedViewController == nil
            && card.isUserInteractionEnabled && pip?.transitioning == false
    }

    isolated deinit { source?.releaseCard() }

    override var childForStatusBarStyle: UIViewController? { host }
    override var childForStatusBarHidden: UIViewController? { host }

    func install(
        _ host: UIViewController, videoID: Int, source: VideoCardSource?,
        pull: VideoPullDismissal, pip: PictureInPictureCoordinator
    ) {
        if let old = self.host {
            self.pull.reset()
            self.pull.transition = nil
            self.source?.releaseCard()
            old.willMove(toParent: nil)
            old.view.removeFromSuperview()
            old.removeFromParent()
        } else {
            modalPresentationStyle = .overFullScreen
            view.backgroundColor = .clear
            card.layer.anchorPoint = .zero
            card.frame = view.bounds
            card.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(card)
        }
        self.pip = pip
        self.videoID = videoID
        self.pull = pull
        self.source = source
        pull.transition = self
        self.host = host
        addChild(host)
        host.view.frame = card.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.view.backgroundColor = .systemBackground
        host.view.layer.cornerCurve = .continuous
        host.view.clipsToBounds = true
        card.addSubview(host.view)
        host.didMove(toParent: self)

        guard let source else {
            preferredTransition = .crossDissolve
            return
        }
        let options = UIViewController.Transition.ZoomOptions()
        options.interactiveDismissShouldBegin = { [weak self] context in
            guard let self, context.willBegin, canUseNativePan else { return false }
            return pull.acceptsZoom(velocity: context.velocity, in: view, at: context.location)
        }
        // A change in playback state can turn a custom pull into an ordinary dismissal.
        options.alignmentRectProvider = { [weak self] _ in
            guard let self, !CATransform3DIsIdentity(card.layer.sublayerTransform) else { return nil }
            return card.bounds.applying(CATransform3DGetAffineTransform(card.layer.sublayerTransform))
        }
        preferredTransition = .zoom(options: options) { [weak source] context in
            source?.zoomView(in: context.sourceViewController.view.window)
        }
        source.prepareCard()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard view.bounds.size != size else { return }
        let resizing = size != .zero
        size = view.bounds.size
        pull.cancel()
        if resizing { miniPlayer?.cancelLift(from: self, animated: false) }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        guard isBeingDismissed, let coordinator = transitionCoordinator, coordinator.isInteractive else { return }
        coordinator.notifyWhenInteractionChanges { [weak self, weak pull] context in
            guard let self, self.pull === pull, !context.isCancelled else { return }
            pull?.commitNativeDismissal()
            if let pip, let playback = pip.playback, playback.videoID == videoID, !pip.canCollapse {
                pip.leave(playback) {}
            }
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed || presentingViewController == nil else { return }
        miniPlayer?.cancelLift(from: self, animated: false)
        source?.releaseCard()
        pull.transition = nil
        onDismiss?(videoID)
        onDismiss = nil
    }

    // The floating panel carries the only live picture. Cut the stationary
    // player (including the controls and danmaku) out of the page underneath.
    func excludePlayer(_ player: UIView) {
        let rect = player.convert(player.bounds, to: card).intersection(card.bounds)
        guard !rect.isEmpty else { return }
        let path = UIBezierPath(rect: card.bounds)
        path.append(UIBezierPath(rect: rect))
        let mask = CAShapeLayer()
        mask.frame = card.bounds
        mask.fillRule = .evenOdd
        mask.path = path.cgPath
        card.layer.mask = mask
    }

    func prepareExpansion() {
        card.alpha = 0
        card.isUserInteractionEnabled = false
    }

    func revealDetail() {
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0.15 : 0.26) {
            self.card.alpha = 1
        }
    }

    func finishExpansion() {
        card.layer.mask = nil
        card.isUserInteractionEnabled = true
        card.alpha = 1
    }

    func close() {
        guard !isBeingDismissed else { return }
        if let pip, pip.location == .mini {
            if let miniPlayer, miniPlayer.lift(from: self, pip: pip) {
                miniPlayer.dock(velocity: pull.releaseVelocity, dragged: pull.fromEdge || pull.distance > 0)
                view.endEditing(true)
                source?.releaseCard()
                let duration = UIAccessibility.isReduceMotionEnabled ? 0.15 : 0.22 * Double(card.alpha)
                UIView.animate(withDuration: duration, delay: 0,
                               options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut]) {
                    self.card.alpha = 0
                } completion: { [weak self, weak pull, weak miniPlayer] _ in
                    guard let self, self.pull === pull, pull?.isLeaving == true, !self.isBeingDismissed else { return }
                    self.dismiss(animated: false) { miniPlayer?.didDismissPage() }
                }
                return
            } else {
                // Never leave invisible audio running if the source view has gone away.
                pip.close()
            }
        }
        if pip?.location == .system || source?.zoomView(in: view.window) == nil {
            source?.releaseCard()
            preferredTransition = .crossDissolve
        }
        dismiss(animated: true)
    }

    func move(from grab: CGPoint, by offset: CGPoint, progress: CGFloat, fade: CGFloat) {
        guard !view.bounds.isEmpty else { return }
        if let pip, pip.phase == .inline, let miniPlayer,
           (pip.canCollapse || pip.playback?.miniPlayer === miniPlayer), miniPlayer.lift(from: self, pip: pip) {
            miniPlayer.move(grab: grab, offset: offset, progress: progress)
            // Ease into the fade so a tentative pull barely changes the page.
            card.alpha = UIAccessibility.isReduceMotionEnabled
                ? 1 - 0.16 * progress : 1 - fade * fade * (3 - 2 * fade)
            return
        }
        if UIAccessibility.isReduceMotionEnabled {
            card.alpha = 1 - 0.16 * progress
            return
        }
        let point = view.convert(grab, from: view.window)
        // Transform only the rendering, not the safe areas of the SwiftUI host.
        let shrink = progress * 0.28
        let transform = CGAffineTransform(
            translationX: offset.x + point.x * shrink, y: offset.y + point.y * shrink
        ).scaledBy(x: 1 - shrink, y: 1 - shrink)
        card.layer.sublayerTransform = CATransform3DMakeAffineTransform(transform)
        host?.view.layer.cornerRadius = 24 * min(1, progress * 2.5)
    }

    func restore(animated: Bool) {
        miniPlayer?.cancelLift(from: self, animated: animated, velocity: pull.releaseVelocity)
        if !animated { finishExpansion() }
        let reset = {
            self.card.layer.sublayerTransform = CATransform3DIdentity
            self.host?.view.layer.cornerRadius = 0
            self.card.alpha = 1
        }
        if animated && UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.15, animations: reset)
        } else if animated {
            UIView.animate(springDuration: 0.32, options: [.beginFromCurrentState, .allowUserInteraction], animations: reset)
        } else {
            UIView.performWithoutAnimation(reset)
        }
    }
}
