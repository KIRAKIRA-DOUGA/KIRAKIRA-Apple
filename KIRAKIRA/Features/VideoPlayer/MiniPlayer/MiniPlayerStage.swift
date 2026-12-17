import AVFoundation
import UIKit

/// A pass-through overlay in the *presenting* window. It outlives the detail
/// controller, so dismissing that controller never interrupts a docking spring.
final class MiniPlayerStage: UIView, UIGestureRecognizerDelegate {
    private enum Mode { case idle, floating, expanding, closing }
    private var mode = Mode.idle
    private weak var pip: PictureInPictureCoordinator?
    private weak var playback: PictureInPictureCoordinator.Playback?
    private weak var inlineHost: VideoPlayerUIView?
    private weak var detail: VideoTransitionController?
    private let panel = MiniPlayerPanel()
    private let handle = MiniPlayerEdgeHandle(frame: .zero)
    private let usableRegion = UILayoutGuide()
    private var motion: UIViewPropertyAnimator?
    private var resizing: UIViewPropertyAnimator?
    private var exitAnimator: UIViewPropertyAnimator?
    private var exitingLayer: AVPlayerLayer?
    private var secondTap = false
    private var tappedPicture = false
    private let contact = UILongPressGestureRecognizer(target: nil, action: nil)
    private var placement = MiniPlayerPlacement()
    private var aspect: CGFloat = 16 / 9
    private var available: CGRect = .zero
    private var initialRadius: CGFloat = 0
    private var gestureFrame: CGRect = .zero
    private var handleDrag: MiniPlayerHandleDrag?
    private var pinchAnchor: CGPoint?
    private weak var activeGesture: UIGestureRecognizer?
    private var pageDismissed = false
    weak var dockingHost: UIView?
    var onExpand: ((Int) -> Void)?
    var isCollapsing: Bool { panel.isCollapsing }

    override init(frame: CGRect) {
        super.init(frame: frame)
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        handle.addAction(UIAction { [weak self] _ in self?.reveal() }, for: .primaryActionTriggered)
        let handlePan = UIPanGestureRecognizer(target: self, action: #selector(pannedHandle))
        handlePan.maximumNumberOfTouches = 1
        handle.addGestureRecognizer(handlePan)
        addSubview(handle)
        addSubview(panel)
        panel.expand = { [weak self] in self?.expand() }
        panel.close = { [weak self] in self?.closePanel() }
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        contact.minimumPressDuration = 0
        contact.cancelsTouchesInView = false
        contact.addTarget(self, action: #selector(touched))
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched))
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned))
        pan.maximumNumberOfTouches = 1
        for gesture in [tap, contact, pinch, pan] as [UIGestureRecognizer] {
            gesture.delegate = self
            panel.addGestureRecognizer(gesture)
        }

        // The keyboard guide drives layout in this scene only, including interactive dismissals.
        addLayoutGuide(usableRegion)
        NSLayoutConstraint.activate([
            usableRegion.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
            usableRegion.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor),
            usableRegion.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor),
            usableRegion.bottomAnchor.constraint(equalTo: keyboardLayoutGuide.topAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard mode == .floating, !isHidden, isUserInteractionEnabled else { return nil }
        // UIKit normally hit-tests at the spring's destination. Accept a new
        // grab where the user actually sees the video, not at that destination.
        if motion != nil {
            let visible = panel.isCollapsing ? panel.visibleVideoFrame() : panel.layer.presentation()?.frame
            if let visible, visible.contains(point) { return panel }
        }
        if placement.tucked {
            let visible = handle.layer.presentation()?.frame ?? handle.frame
            return !handle.isHidden && visible.contains(point) ? handle : nil
        }
        if motion != nil { return nil }
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // A drag on the timeline belongs to the slider for its entire duration.
        if let view = touch.view, panel.isTimelineTouch(view) {
            tappedPicture = false
            return gestureRecognizer is UIPinchGestureRecognizer
        }
        // Panning can start on a button. UIKit cancels its action once the pan wins.
        guard gestureRecognizer is UITapGestureRecognizer else { return true }
        secondTap = tappedPicture && touch.tapCount == 2
        tappedPicture = false
        if secondTap { return true }
        var view = touch.view
        while let current = view, current !== panel {
            if current is UIControl { return false }
            view = current.superview
        }
        return true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        gestureRecognizer === contact || otherGestureRecognizer === contact
    }

    @objc private func touched(_ gesture: UILongPressGestureRecognizer) {
        guard mode == .floating, motion != nil else { return }
        for animator in [motion, resizing].compactMap({ $0 }) where animator.state == .active {
            switch gesture.state {
            case .began:
                animator.pauseAnimation()
            case .ended, .cancelled, .failed:
                if !animator.isRunning { animator.startAnimation() }
            default: break
            }
        }
    }

    private func tabBar(in controller: UIViewController?, window: UIWindow?) -> UITabBar? {
        guard let controller, controller.viewIfLoaded?.window === window else { return nil }
        if let tabs = controller as? UITabBarController { return tabs.tabBar }
        for child in controller.children {
            if let bar = tabBar(in: child, window: window) { return bar }
        }
        return nil
    }

    private func availableArea(in container: UIView, keyboardTop: CGFloat?) -> CGRect {
        let window = container.window
        var area = container.safeAreaLayoutGuide.layoutFrame
        var bottom = area.maxY
        if let bar = tabBar(in: window?.rootViewController, window: window), bar.window === window, !bar.isHidden,
           !bar.bounds.isEmpty, bar.alpha > 0.01 {
            let frame = bar.convert(bar.bounds, to: container)
            if frame.minY > area.midY { bottom = min(bottom, frame.minY) }
            else if frame.height < 120 { area.origin.y = max(area.minY, frame.maxY) }
        } else if container.traitCollection.horizontalSizeClass == .compact {
            bottom -= 64
        }
        if let keyboardTop { bottom = min(bottom, keyboardTop) }
        area.size.height = max(0, bottom - area.minY)
        return area.insetBy(dx: 10, dy: 12)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let region = usableRegion.layoutFrame
        let area = availableArea(in: self, keyboardTop: region.isEmpty ? nil : region.maxY)
        guard area.width >= 80, area.height >= 64, area != available else { return }
        available = area
        // A rotated window or changed keyboard inset invalidates the finger's
        // starting coordinates. Keep the last committed dock in the new area.
        if handleDrag != nil {
            activeGesture = nil
            handleDrag = nil
        }
        if mode == .floating && activeGesture == nil && !panel.isCollapsing { settle() }
    }

    private func videoGeometry(for layer: AVPlayerLayer, in page: UIView) -> (video: CGRect, host: VideoPlayerUIView)? {
        guard let host = layer.superlayer?.delegate as? VideoPlayerUIView,
            host.window === page.window, !host.bounds.isEmpty
        else { return nil }
        let video = layer.videoRect
        let content = video.isEmpty || !video.width.isFinite || !video.height.isFinite ? host.bounds : video
        let rect = host.convert(content, to: page)
        guard !rect.isEmpty else { return nil }
        return (rect, host)
    }

    func collapseRadius(for layer: AVPlayerLayer, in page: UIView) -> CGFloat? {
        guard let window = page.window, let geometry = videoGeometry(for: layer, in: page) else { return nil }
        // The stage isn't attached until release. Measure the same docking area in its window.
        let keyboard = window.keyboardLayoutGuide.layoutFrame
        let area = availableArea(in: window, keyboardTop: keyboard.isEmpty ? nil : keyboard.minY)
        let size = placement.size(in: area, aspect: geometry.video.width / geometry.video.height)
        return MiniPlayerPlacement.cornerRadius(for: size)
    }

    /// Collapse the entire detail page (video plus content below) into the floating
    /// panel while keeping the live AVPlayerLayer aligned with its slot.
    func collapse(
        from detail: VideoTransitionController,
        pip: PictureInPictureCoordinator,
        pageView: UIView,
        pageTransform: CGAffineTransform = .identity,
        cornerRadius: CGFloat = 0,
        velocity: CGPoint = .zero,
        centerVelocity: CGPoint = .zero,
        dragged: Bool = false
    ) -> Bool {
        guard let playback = pip.playback, playback.current, playback.videoID == detail.videoID,
              let window = detail.view.window else { return false }
        if mode == .closing { removePlayer(returningToDetail: false) }
        guard mode == .idle, let geometry = videoGeometry(for: playback.layer, in: pageView) else { return false }
        let pageBounds = pageView.bounds
        let (videoRectInPage, host) = geometry
        let hostRectInPage = host.convert(host.bounds, to: pageView)
        guard !pageBounds.isEmpty else { return false }

        let reduced = UIAccessibility.isReduceMotionEnabled
        let snapshot = reduced ? nil
            : (pageView.snapshotView(afterScreenUpdates: false) ?? pageView.snapshotView(afterScreenUpdates: true))

        // Update layout and `available` before entering `.floating`, so `layoutSubviews()`
        // does not trigger a premature `settle()` that `animate()` would immediately interrupt.
        isHidden = false
        isUserInteractionEnabled = true
        frame = window.bounds
        window.addSubview(self)
        setNeedsLayout()
        layoutIfNeeded()
        if available.isEmpty { available = bounds.insetBy(dx: 12, dy: 12) }

        let cardOrigin = detail.cardOrigin(in: self)
        let startPageRect = pageBounds.applying(pageTransform).offsetBy(dx: cardOrigin.x, dy: cardOrigin.y)
        let startVideoRect = videoRectInPage.applying(pageTransform).offsetBy(dx: cardOrigin.x, dy: cardOrigin.y)
        guard !startVideoRect.isEmpty, !startPageRect.isEmpty else {
            removeFromSuperview()
            return false
        }

        self.pip = pip
        self.playback = playback
        self.detail = nil
        inlineHost = nil
        mode = .floating
        aspect = videoRectInPage.width / videoRectInPage.height
        playback.miniPlayer = self
        panel.isUserInteractionEnabled = true
        placement.tucked = false
        if dragged {
            let previous = placement
            placement.settle(startVideoRect, velocity: velocity, in: available, allowTuck: false)
            // A short down-swipe should travel away from the inline player.
            if placement.vertical == .top && startVideoRect.midY < available.midY { placement.vertical = .bottom }
            if abs(startVideoRect.midX - available.midX) < 32 && abs(velocity.x) < 180 {
                placement.right = previous.right
            }
        }

        UIView.performWithoutAnimation {
            panel.mount(playback.layer, size: videoRectInPage.size)
            if let snapshot {
                panel.beginCollapse(
                    pageBounds: pageBounds, videoRect: videoRectInPage, hostRect: hostRectInPage,
                    snapshot: snapshot, startFrame: startPageRect, radius: cornerRadius
                )
            } else {
                panel.place(startVideoRect, radius: cornerRadius)
            }
            panel.layoutIfNeeded()
        }
        if reduced {
            detail.excludePlayer(host)
            panel.activateControls(for: playback)
            settle(velocity: .zero)
        } else if snapshot != nil {
            settle(velocity: centerVelocity)
        } else {
            panel.activateControls(for: playback)
            settle(velocity: velocity)
        }
        return true
    }

    func didDismissPage() {
        guard mode == .floating else { return }
        pageDismissed = true
        attachToHostIfSettled()
    }

    func dismantle() {
        onExpand = nil
        if let playback, let pip, pip.playback === playback, pip.location == .mini {
            pip.close()
        } else {
            removePlayer(returningToDetail: true)
        }
    }

    // Reparent only at rest: removing an animating view from its superview
    // can end a spring or cancel an in-progress grab. Keep future sheets above us.
    private func attachToHostIfSettled() {
        guard mode == .floating, pageDismissed, activeGesture == nil, motion == nil,
              let window, let dockingHost, dockingHost.window === window, superview !== dockingHost else { return }
        dockingHost.addSubview(self)
        frame = dockingHost.bounds
    }

    func cancelExpansion(from controller: VideoTransitionController) {
        guard detail === controller, mode == .expanding else { return }
        removePlayer(returningToDetail: true)
    }

    func prepareExpansion(into controller: VideoTransitionController) {
        guard mode == .floating else { return }
        interrupt()
        mode = .expanding
        activeGesture = nil
        handleDrag = nil
        detail = controller
        panel.isUserInteractionEnabled = false
        panel.deactivateControls(animated: false)
        controller.prepareExpansion()
    }

    /// Called by the new SwiftUI host once real layout is available, not after
    /// an estimated presentation delay. A later layout must not steal the layer.
    func inlineHostReady(_ host: VideoPlayerUIView) {
        guard let detail, host.window === window, !host.bounds.isEmpty else { return }
        // A compact landscape layout can immediately present the full-screen
        // host. Its own transition takes priority over expanding into inline.
        if !host.isDescendant(of: detail.view) {
            guard detail.presentedViewController != nil else { return }
            inlineHost = host
            removePlayer(returningToDetail: true)
            return
        }
        guard mode == .expanding, inlineHost !== host else { return }
        inlineHost = host
        Task { @MainActor [weak self, weak host] in
            guard let self, let host, let detail = self.detail, self.mode == .expanding,
                  self.inlineHost === host, let window = self.window, host.window === window else { return }
            window.addSubview(self)
            frame = window.bounds
            if !UIAccessibility.isReduceMotionEnabled {
                let visiblePanel = panel.frame.intersection(bounds)
                let occluded = visiblePanel.isEmpty ? nil
                    : detail.convertToCard(CGPoint(x: visiblePanel.midX, y: visiblePanel.midY), from: self)
                if let (pageView, snapshot) = detail.snapshotForExpansion(occludedPoint: occluded) {
                    expandToPage(host, pageView: pageView, snapshot: snapshot, detail: detail)
                    return
                }
            }
            detail.excludePlayer(host)
            detail.revealDetail()
            returnToHost(host, velocity: .zero)
        }
    }

    private func expandToPage(
        _ host: VideoPlayerUIView, pageView: UIView, snapshot: UIView, detail: VideoTransitionController
    ) {
        handle.setVisible(false, animated: true)
        panel.isTucked = false
        let pageBounds = pageView.bounds
        let hostRectInPage = host.convert(host.bounds, to: pageView)
        let videoRectInPage = AVMakeRect(aspectRatio: CGSize(width: aspect, height: 1), insideRect: hostRectInPage)
        let cardOrigin = detail.cardOrigin(in: self)
        let targetPageFrame = pageBounds.offsetBy(dx: cardOrigin.x, dy: cardOrigin.y)
        guard !pageBounds.isEmpty, !videoRectInPage.isEmpty, !targetPageFrame.isEmpty, !panel.bounds.isEmpty else {
            detail.excludePlayer(host)
            detail.revealDetail()
            returnToHost(host, velocity: .zero)
            return
        }
        interrupt()
        UIView.performWithoutAnimation {
            panel.beginExpand(
                pageBounds: pageBounds, videoRect: videoRectInPage, hostRect: hostRectInPage, snapshot: snapshot
            )
        }
        let timing = UISpringTimingParameters(mass: 1, stiffness: 255, damping: 30, initialVelocity: .zero)
        let animator = UIViewPropertyAnimator(duration: 0.44, timingParameters: timing)
        animator.isUserInteractionEnabled = true
        let radius = detail.fullScreenRadius
        animator.addAnimations { [weak self] in
            self?.panel.expandToPage(targetPageFrame, radius: radius)
        }
        animator.addCompletion { [weak self, weak animator] _ in
            guard let self, let animator, self.motion === animator else { return }
            self.motion = nil
            self.resizing = nil
            self.removePlayer(returningToDetail: true)
        }
        motion = animator
        animator.startAnimation()
    }

    private func returnToHost(_ host: VideoPlayerUIView, velocity: CGPoint) {
        handle.setVisible(false, animated: true)
        panel.isTucked = false
        let target = AVMakeRect(
            aspectRatio: CGSize(width: aspect, height: 1), insideRect: host.convert(host.bounds, to: self))
        animate(to: target, radius: 0, velocity: velocity) { [weak self] in
            self?.removePlayer(returningToDetail: true)
        }
    }

    private func closePanel() {
        guard mode == .floating, let playback, let pip, pip.playback === playback,
              pip.location == .mini, pip.phase == .inline else { return }
        mode = .closing
        interrupt()
        exitingLayer = playback.layer
        panel.deactivateControls(animated: true)
        pip.closeMiniPlayer(playback)
        let reduced = UIAccessibility.isReduceMotionEnabled
        let exit = UIViewPropertyAnimator(duration: reduced ? 0.15 : 0.22, curve: .easeIn) { [weak self] in
            self?.panel.alpha = 0
            if !reduced { self?.panel.transform = CGAffineTransform(scaleX: 0.78, y: 0.78) }
        }
        exitAnimator = exit
        exit.addCompletion { [weak self, weak exit] _ in
            guard let self, let exit, self.exitAnimator === exit else { return }
            self.removePlayer(returningToDetail: false)
        }
        exit.startAnimation()
    }

    func removePlayer(returningToDetail: Bool) {
        guard mode != .idle else { return }
        mode = .idle
        if let exitingLayer {
            if exitAnimator?.state == .active { exitAnimator?.stopAnimation(true) }
            exitAnimator = nil
            panel.unmount(exitingLayer)
            exitingLayer.player = nil
            self.exitingLayer = nil
            panel.transform = .identity
            panel.alpha = 1
        }
        tappedPicture = false
        secondTap = false
        interrupt()
        pageDismissed = false
        activeGesture = nil
        handleDrag = nil
        if let playback, playback.miniPlayer === self {
            playback.miniPlayer = nil
            if returningToDetail { inlineHost?.takeBack(playback.layer) }
            panel.unmount(playback.layer)
        }
        panel.finishCollapse()
        detail?.finishExpansion()
        detail = nil
        inlineHost = nil
        playback = nil
        pip = nil
        handle.setVisible(false, animated: false)
        panel.isTucked = false
        panel.deactivateControls(animated: false)
        removeFromSuperview()
    }

    func updateSystemPlayback(phase: PictureInPictureCoordinator.Phase) {
        guard mode == .floating else { return }
        if phase == .starting { panel.hideControls(animated: false) }
        if phase == .active {
            isHidden = true
        } else if phase == .restoring || phase == .inline {
            isHidden = false
        }
        isUserInteractionEnabled = phase == .inline
        guard phase == .restoring, let playback, pip?.location == .mini else { return }
        if placement.tucked { reveal(animated: false) }
        Task { @MainActor [weak self, weak playback] in
            guard let self, let playback, self.playback === playback, self.mode == .floating,
                  self.pip?.location == .mini, self.pip?.phase == .restoring, self.window != nil, !self.isHidden,
                  playback.layer.superlayer != nil else { return }
            layoutIfNeeded()
            pip?.surfaceReady(playback.layer)
        }
    }

    @objc private func expand() {
        guard mode == .floating, let playback, playback.current, pip?.phase == .inline else { return }
        onExpand?(playback.videoID)
    }

    @objc private func tapped() {
        if placement.tucked {
            reveal()
        } else if secondTap {
            expand()
        } else {
            tappedPicture = true
            panel.toggleControls()
        }
    }

    private func reveal(animated: Bool = true) {
        guard mode == .floating, placement.tucked else { return }
        handleDrag = nil
        activeGesture = nil
        placement.tucked = false
        settle(animated: animated)
    }

    @objc private func pannedHandle(_ gesture: UIPanGestureRecognizer) {
        guard mode == .floating, placement.tucked else { return }
        let delta = gesture.translation(in: self)
        switch gesture.state {
        case .began:
            guard activeGesture == nil else { return }
            activeGesture = gesture
            let direction = delta == .zero ? gesture.velocity(in: self) : delta
            handleDrag = MiniPlayerHandleDrag(
                start: handle.beginDrag(),
                right: placement.right,
                initialDirection: direction,
                pictureHeight: placement.size(in: available, aspect: aspect).height
            )
            fallthrough
        case .changed, .ended:
            guard activeGesture === gesture, let drag = handleDrag else { return }
            let centerY = drag.handleCenter(translation: delta, in: available)
            let pull = drag.pullDistance(delta)
            handle.drag(centerY: centerY, progress: min(1, pull / 48))
            // Pure vertical movement leaves the player offscreen. A deliberate
            // pull takes over the picture from its current presentation frame.
            if pull > 0 || !panel.isTucked {
                if panel.isTucked {
                    interrupt()
                    gestureFrame = panel.frame
                    panel.isTucked = false
                }
                let rect = drag.pictureFrame(
                    from: gestureFrame, pull: pull, centerY: centerY, in: available, bounds: bounds)
                panel.place(rect, radius: MiniPlayerPlacement.cornerRadius(for: rect.size))
            }
            guard gesture.state == .ended else { return }
            let velocity = gesture.velocity(in: self)
            activeGesture = nil
            handleDrag = nil
            if drag.shouldReveal(pull: pull, velocity: velocity) {
                placement.settle(panel.frame, velocity: velocity, in: available, allowTuck: false)
                settle(velocity: velocity)
            } else {
                placement.settleVertically(handle.frame, velocity: velocity.y, in: available, span: drag.span)
                settle(velocity: CGPoint(x: 0, y: velocity.y))
            }
        case .cancelled, .failed:
            guard activeGesture === gesture else { return }
            activeGesture = nil
            handleDrag = nil
            settle()
        default: break
        }
    }

    @objc private func panned(_ gesture: UIPanGestureRecognizer) {
        guard mode == .floating else { return }
        switch gesture.state {
        case .began:
            guard activeGesture == nil else { return }
            interrupt()
            activeGesture = gesture
            gestureFrame = panel.frame
            initialRadius = panel.layer.cornerRadius
            panel.hideControls()
            if placement.tucked {
                handle.setVisible(false, animated: true)
                panel.isTucked = false
            }
        case .changed:
            guard activeGesture === gesture else { return }
            let delta = gesture.translation(in: self)
            var rect = gestureFrame.offsetBy(dx: delta.x, dy: delta.y)
            let margin: CGFloat = 8
            rect.origin.x = min(max(rect.minX, bounds.minX - rect.width + margin), bounds.maxX - margin)
            rect.origin.y = MiniPlayerPlacement.resisted(
                rect.minY, lower: available.minY, upper: available.maxY - rect.height, limit: 44)
            let rounding = min(1, hypot(delta.x, delta.y) / 70)
            let radius = MiniPlayerPlacement.cornerRadius(for: rect.size)
            panel.place(rect, radius: initialRadius + (radius - initialRadius) * rounding)
        case .ended, .cancelled, .failed:
            guard activeGesture === gesture else { return }
            activeGesture = nil
            let velocity = gesture.state == .ended ? gesture.velocity(in: self) : .zero
            if gesture.state == .ended {
                placement.settle(panel.frame, velocity: velocity, in: available, allowTuck: true)
            }
            settle(velocity: velocity)
        default: break
        }
    }

    @objc private func pinched(_ gesture: UIPinchGestureRecognizer) {
        guard mode == .floating, !placement.tucked else { return }
        switch gesture.state {
        case .began:
            guard gesture.numberOfTouches == 2 else { return }
            interrupt()
            activeGesture = gesture
            gestureFrame = panel.frame
            pinchAnchor = gesture.location(in: self)
            gesture.scale = 1
            panel.hideControls(animated: false)
        case .changed:
            // Lifting one finger changes the recognizer's centroid abruptly.
            guard activeGesture === gesture else { return }
            guard gesture.numberOfTouches == 2 else {
                pinchAnchor = nil
                return
            }
            let fingers = gesture.location(in: self)
            guard let pinchAnchor, gesture.scale.isFinite, gesture.scale > 0 else {
                gestureFrame = panel.frame
                self.pinchAnchor = fingers
                gesture.scale = 1
                return
            }
            let stretched = placement.pinchWidth(from: gestureFrame.width, scale: gesture.scale,
                                                 in: available, aspect: aspect)
            let offset = CGPoint(x: fingers.x - pinchAnchor.x, y: fingers.y - pinchAnchor.y)
            let rect = MiniPlayerPlacement.dragged(
                gestureFrame, grab: pinchAnchor, offset: offset, scale: stretched / gestureFrame.width)
            panel.place(rect, radius: MiniPlayerPlacement.cornerRadius(for: rect.size))
        case .ended, .cancelled, .failed:
            guard activeGesture === gesture else { return }
            activeGesture = nil
            pinchAnchor = nil
            if gesture.state == .ended {
                placement.resize(to: panel.bounds.width, in: available, aspect: aspect)
            }
            settle()
        default: break
        }
    }

    private func settle(velocity: CGPoint = .zero, animated: Bool = true) {
        var target = placement.frame(in: available, aspect: aspect)
        if placement.tucked {
            target = placement.tuckedFrame(in: available, bounds: bounds, size: target.size)
            handle.place(
                placement.handleFrame(in: available, bounds: bounds, pictureHeight: target.height),
                right: placement.right, velocityY: velocity.y, animated: animated
            )
        }
        handle.setVisible(placement.tucked, animated: animated)
        panel.isTucked = placement.tucked
        if UIAccessibility.isVoiceOverRunning && !placement.tucked { playback?.model.showControls() }
        let radius = MiniPlayerPlacement.cornerRadius(for: target.size)
        let wasCollapsing = panel.isCollapsing
        let finishSettle = { [weak self] in
            guard let self else { return }
            if wasCollapsing {
                self.panel.finishCollapse()
                if let playback = self.playback { self.panel.activateControls(for: playback) }
                if self.mode == .floating, self.activeGesture == nil,
                   self.panel.frame != self.placement.frame(in: self.available, aspect: self.aspect) {
                    self.settle()
                    return
                }
            }
            self.attachToHostIfSettled()
        }
        if animated {
            if !wasCollapsing && panel.frame == target && panel.layer.cornerRadius == radius {
                finishSettle()
                return
            }
            animate(to: target, radius: radius, velocity: velocity, completion: finishSettle)
        } else {
            interrupt()
            panel.finishCollapse()
            panel.place(target, radius: radius)
            finishSettle()
        }
    }

    private func interrupt() {
        guard let motion else { return }
        self.motion = nil
        if motion.state == .active || resizing?.state == .active {
            let collapsing = panel.isCollapsing
            let visible = panel.layer.presentation()
            let rect = collapsing ? panel.visibleVideoFrame() : (visible?.frame ?? panel.frame)
            let radius = collapsing
                ? MiniPlayerPlacement.cornerRadius(for: rect.size)
                : (visible?.cornerRadius ?? panel.layer.cornerRadius)
            if motion.state == .active { motion.stopAnimation(true) }
            if resizing?.state == .active { resizing?.stopAnimation(true) }
            resizing = nil
            UIView.performWithoutAnimation {
                if collapsing {
                    self.panel.finishCollapse()
                    if let playback = self.playback { self.panel.activateControls(for: playback) }
                }
                if !rect.isEmpty { self.panel.place(rect, radius: radius) }
            }
        }
    }

    private func animate(to target: CGRect, radius: CGFloat, velocity: CGPoint, completion: (() -> Void)? = nil) {
        interrupt()
        if UIAccessibility.isReduceMotionEnabled {
            UIView.performWithoutAnimation {
                self.panel.finishCollapse()
                self.panel.place(target, radius: radius)
            }
            completion?()
            return
        }
        let speed = MiniPlayerPlacement.relativeVelocity(velocity, from: panel.frame, to: target)
        // Only the center inherits the fling. Applying that same two-axis
        // velocity to bounds and the canvas transform distorts the picture.
        let hiding = mode == .floating && placement.tucked
        let traveling = UISpringTimingParameters(
            mass: 1, stiffness: hiding ? 400 : 255, damping: hiding ? 40 : 30, initialVelocity: speed)
        let scaling = UISpringTimingParameters(mass: 1, stiffness: 340, damping: 36, initialVelocity: .zero)
        let animator = UIViewPropertyAnimator(duration: 0.44, timingParameters: traveling)
        // A pinch or layout change has a single spring for the whole rect.
        // Separate size from position only when inheriting a directional fling.
        let separateScale = speed != .zero
        let resize = separateScale ? UIViewPropertyAnimator(duration: 0.36, timingParameters: scaling) : nil
        animator.isUserInteractionEnabled = true
        resize?.isUserInteractionEnabled = true
        animator.addAnimations { [weak self] in
            if separateScale {
                self?.panel.center = CGPoint(x: target.midX, y: target.midY)
            } else {
                self?.panel.place(target, radius: radius)
            }
        }
        resize?.addAnimations { [weak self] in
            self?.panel.resize(to: target.size, radius: radius)
        }
        var completed = 0
        let finish: (UIViewAnimatingPosition) -> Void = { [weak self, weak animator] _ in
            guard let self, let animator, self.motion === animator else { return }
            completed += 1
            guard completed == (separateScale ? 2 : 1) else { return }
            self.motion = nil
            self.resizing = nil
            completion?()
        }
        animator.addCompletion(finish)
        resize?.addCompletion(finish)
        motion = animator
        resizing = resize
        resize?.startAnimation()
        animator.startAnimation()
    }
}
