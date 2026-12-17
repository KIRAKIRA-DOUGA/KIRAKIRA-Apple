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
    private struct DragState {
        let grab: CGPoint
        let miniPlayerRadius: CGFloat?
        var progress: CGFloat
    }

    private static let restoreAnimationKey = "restoreSublayerTransform"

    private(set) var videoID = 0
    private(set) var pull = VideoPullDismissal()
    var onDismiss: ((Int) -> Void)?
    private var host: UIViewController?
    private var source: VideoCardSource?
    private weak var pip: PictureInPictureCoordinator?
    private let card = UIView()
    private let cardShadow = UIView()
    private var dragState: DragState?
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
            // The card stays window-sized while its sublayers move under the finger.
            card.cornerConfiguration = .corners(radius: .containerConcentric(minimum: 0))
            view.addSubview(card)
            cardShadow.frame = card.bounds
            cardShadow.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            cardShadow.isUserInteractionEnabled = false
            cardShadow.backgroundColor = .systemBackground
            cardShadow.layer.cornerCurve = .continuous
            cardShadow.layer.shadowColor = UIColor.black.cgColor
            cardShadow.layer.shadowOffset = CGSize(width: 0, height: 8)
            cardShadow.layer.shadowRadius = 20
            cardShadow.layer.shadowOpacity = 0.22
            cardShadow.isHidden = true
            card.addSubview(cardShadow)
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
        if resizing { miniPlayer?.cancelExpansion(from: self) }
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
        miniPlayer?.cancelExpansion(from: self)
        source?.releaseCard()
        pull.transition = nil
        onDismiss?(videoID)
        onDismiss = nil
    }

    var fullScreenRadius: CGFloat {
        card.effectiveRadius(corner: .allCorners)
    }

    func cardOrigin(in target: UIView) -> CGPoint {
        card.convert(.zero, to: target)
    }

    func convertToCard(_ point: CGPoint, from source: UIView) -> CGPoint {
        card.convert(point, from: source)
    }

    /// Snapshot the newly laid-out SwiftUI page before revealing it.
    /// Mask `card` to a tiny occluded rect behind the opaque mini-player so flushing
    /// the render pass never flashes the full page over the presenting screen.
    func snapshotForExpansion(occludedPoint: CGPoint?) -> (view: UIView, snapshot: UIView)? {
        guard let hostView = host?.view, !hostView.bounds.isEmpty else { return nil }
        let mask = CAShapeLayer()
        mask.frame = card.bounds
        if let point = occludedPoint {
            mask.path = UIBezierPath(rect: CGRect(x: point.x - 1, y: point.y - 1, width: 2, height: 2)).cgPath
        }
        card.layer.mask = mask
        card.isHidden = false
        card.alpha = 1
        view.layoutIfNeeded()
        let snapshot = hostView.snapshotView(afterScreenUpdates: true)
        card.layer.mask = nil
        card.alpha = 0
        guard let snapshot else { return nil }
        card.isHidden = true
        return (hostView, snapshot)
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
        card.isHidden = false
        card.alpha = 1
        cardShadow.isHidden = true
    }

    private func draggedPageCenterVelocity() -> CGPoint {
        let velocity = pull.releaseVelocity
        guard let dragState, dragState.progress < 1 else { return velocity }
        let speed = pull.fromEdge ? (pull.edgeRightToLeft ? -velocity.x : velocity.x) : velocity.y
        let slope = 0.28 / pull.scaleDistance
        let center = CGPoint(x: card.bounds.midX, y: card.bounds.midY)
        return CGPoint(
            x: velocity.x + (dragState.grab.x - center.x) * slope * speed,
            y: velocity.y + (dragState.grab.y - center.y) * slope * speed
        )
    }

    func close() {
        guard !isBeingDismissed else { return }
        if let pip, pip.location == .mini {
            if let miniPlayer, let hostView = host?.view {
                let presentation = card.layer.presentation()?.sublayerTransform ?? card.layer.sublayerTransform
                let pageTransform = CATransform3DGetAffineTransform(presentation)
                let cornerRadius = hostView.layer.presentation()?.cornerRadius ?? hostView.layer.cornerRadius
                let dragged = pull.fromEdge || pull.distance > 0
                let centerVelocity = dragged ? draggedPageCenterVelocity() : .zero
                if miniPlayer.collapse(
                    from: self, pip: pip, pageView: hostView, pageTransform: pageTransform,
                    cornerRadius: cornerRadius * pageTransform.a, velocity: pull.releaseVelocity,
                    centerVelocity: centerVelocity, dragged: dragged
                ) {
                    dragState = nil
                    view.endEditing(true)
                    source?.releaseCard()
                    if UIAccessibility.isReduceMotionEnabled {
                        UIView.animate(
                            withDuration: 0.15, delay: 0,
                            options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut]
                        ) {
                            self.card.alpha = 0
                        } completion: { [weak self, weak pull, weak miniPlayer] _ in
                            guard let self, self.pull === pull, pull?.isLeaving == true, !self.isBeingDismissed else {
                                return
                            }
                            self.dismiss(animated: false) { miniPlayer?.didDismissPage() }
                        }
                    } else {
                        card.isHidden = true
                        dismiss(animated: false) { miniPlayer.didDismissPage() }
                    }
                    return
                }
            }
            // Never leave invisible audio running if the source view has gone away.
            pip.close()
        }
        cardShadow.isHidden = true
        if pip?.location == .system || source?.zoomView(in: view.window) == nil {
            source?.releaseCard()
            preferredTransition = .crossDissolve
        }
        dismiss(animated: true)
    }

    private var miniPlayerRadius: CGFloat? {
        guard let pip, pip.phase == .inline, pip.canCollapse, let playback = pip.playback,
            let page = host?.view
        else { return nil }
        return miniPlayer?.collapseRadius(for: playback.layer, in: page)
    }

    func move(from grab: CGPoint, by offset: CGPoint, progress: CGFloat) {
        guard !view.bounds.isEmpty else { return }
        if UIAccessibility.isReduceMotionEnabled {
            card.alpha = 1 - 0.16 * progress
            return
        }
        let point = view.convert(grab, from: view.window)
        if dragState == nil {
            dragState = DragState(grab: point, miniPlayerRadius: miniPlayerRadius, progress: progress)
        }
        dragState?.progress = progress
        // Transform only the rendering, not the safe areas of the SwiftUI host.
        let shrink = progress * 0.28
        let transform = CGAffineTransform(
            translationX: offset.x + point.x * shrink, y: offset.y + point.y * shrink
        ).scaledBy(x: 1 - shrink, y: 1 - shrink)
        card.layer.removeAnimation(forKey: Self.restoreAnimationKey)
        card.layer.sublayerTransform = CATransform3DMakeAffineTransform(transform)
        let rounding = min(1, progress * 2.5)
        let startRadius = fullScreenRadius
        // The page is scaled, but the floating panel's radius is in window points.
        let targetRadius = dragState?.miniPlayerRadius.map { $0 / transform.a } ?? 28
        setPageRadius(startRadius + (targetRadius - startRadius) * rounding)
        cardShadow.isHidden = rounding <= 0
        cardShadow.alpha = rounding
    }

    private func setPageRadius(_ radius: CGFloat) {
        host?.view.layer.cornerRadius = radius
        cardShadow.layer.cornerRadius = radius
    }

    func restore(animated: Bool) {
        let targetRadius = animated && dragState != nil ? fullScreenRadius : 0
        dragState = nil
        if !animated {
            miniPlayer?.cancelExpansion(from: self)
            finishExpansion()
        }
        let reset = {
            self.setPageRadius(targetRadius)
            self.cardShadow.alpha = 0
            self.card.alpha = 1
        }
        let finish = { [weak self] (finished: Bool) in
            guard let self, finished, self.dragState == nil else { return }
            // Once the page is back in place, the window clips its corners again.
            self.setPageRadius(0)
            self.cardShadow.isHidden = true
        }
        if animated && UIAccessibility.isReduceMotionEnabled {
            card.layer.removeAnimation(forKey: Self.restoreAnimationKey)
            card.layer.sublayerTransform = CATransform3DIdentity
            UIView.animate(withDuration: 0.15, animations: reset, completion: finish)
        } else if animated {
            let from = card.layer.presentation()?.sublayerTransform ?? card.layer.sublayerTransform
            card.layer.removeAnimation(forKey: Self.restoreAnimationKey)
            card.layer.sublayerTransform = CATransform3DIdentity
            if !CATransform3DIsIdentity(from) {
                let spring = CASpringAnimation(keyPath: "sublayerTransform")
                spring.fromValue = NSValue(caTransform3D: from)
                spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
                spring.mass = 1
                spring.stiffness = 300
                spring.damping = 30
                spring.duration = spring.settlingDuration
                card.layer.add(spring, forKey: Self.restoreAnimationKey)
            }
            UIView.animate(
                springDuration: 0.32, options: [.beginFromCurrentState, .allowUserInteraction],
                animations: reset, completion: finish
            )
        } else {
            card.layer.removeAnimation(forKey: Self.restoreAnimationKey)
            card.layer.sublayerTransform = CATransform3DIdentity
            UIView.performWithoutAnimation {
                reset()
                self.cardShadow.isHidden = true
            }
        }
    }
}
