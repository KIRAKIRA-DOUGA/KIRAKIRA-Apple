import SwiftUI
import UIKit

/// A pull belongs to one presentation, never to the longer-lived PiP session.
@MainActor @Observable
final class VideoPullDismissal {
    enum Phase: Equatable { case idle, dragging, committed, waiting(UUID), finishing(UUID) }

    private(set) var phase: Phase = .idle
    private(set) var distance: CGFloat = 0
    @ObservationIgnored private var peak: CGFloat = 0
    @ObservationIgnored weak var transition: VideoTransitionController?
    @ObservationIgnored private var grab: CGPoint = .zero
    @ObservationIgnored private(set) var releaseVelocity: CGPoint = .zero
    @ObservationIgnored private(set) var fromEdge = false
    @ObservationIgnored private(set) var edgeRightToLeft = false
    @ObservationIgnored private weak var zoomTouch: UITouch?
    @ObservationIgnored weak var zoomEdge: UIPanGestureRecognizer?
    @ObservationIgnored private var threshold: CGFloat = 100
    @ObservationIgnored private(set) var scaleDistance: CGFloat = 1

    var isLeaving: Bool { phase != .idle && phase != .dragging }
    var progress: CGFloat { min(distance / threshold, 1) }

    static func isDownward(_ translation: CGPoint) -> Bool {
        translation.y > abs(translation.x) * 1.25
    }

    static func isBackDirection(
        velocity: CGPoint,
        translation: CGPoint,
        isRightToLeft: Bool,
        fromScreenEdge: Bool
    ) -> Bool {
        let primaryX: CGFloat
        let primaryY: CGFloat
        if hypot(velocity.x, velocity.y) >= 20 {
            primaryX = isRightToLeft ? -velocity.x : velocity.x
            primaryY = abs(velocity.y)
        } else {
            primaryX = isRightToLeft ? -translation.x : translation.x
            primaryY = abs(translation.y)
        }
        guard primaryX > 0 else { return false }
        return fromScreenEdge ? primaryX > primaryY * 0.55 : primaryX > primaryY
    }

    private static func isFlick(distance: CGFloat, velocity: CGFloat) -> Bool {
        distance >= 24 && velocity > 900
    }

    func begin(height: CGFloat, origin: CGPoint = .zero) {
        begin(fromEdge: false, rightToLeft: false, extent: height, origin: origin)
    }

    func beginEdge(width: CGFloat, origin: CGPoint = .zero, rightToLeft: Bool = false) {
        begin(fromEdge: true, rightToLeft: rightToLeft, extent: width, origin: origin)
    }

    private func begin(fromEdge: Bool, rightToLeft: Bool, extent: CGFloat, origin: CGPoint) {
        guard phase == .idle, extent > 0 else { return }
        zoomTouch = nil
        zoomEdge = nil
        self.fromEdge = fromEdge
        edgeRightToLeft = fromEdge && rightToLeft
        grab = origin
        releaseVelocity = .zero
        threshold = fromEdge ? min(extent / 3, 240) : min(max(extent * 0.18, 100), 160)
        scaleDistance = max(1, extent * 0.4)
        peak = 0
        phase = .dragging
    }

    func move(_ translation: CGFloat, x: CGFloat = 0) {
        guard phase == .dragging, !fromEdge else { return }
        distance = max(0, translation - 10)
        update(translation: translation, offset: CGPoint(x: x, y: distance))
    }

    func moveEdge(_ translation: CGFloat, y: CGFloat = 0) {
        guard phase == .dragging, fromEdge else { return }
        let travel = max(0, translation)
        update(translation: translation, offset: CGPoint(x: edgeRightToLeft ? -travel : travel, y: y))
    }

    private func update(translation: CGFloat, offset: CGPoint) {
        peak = max(peak, translation)
        let travel = fromEdge ? abs(offset.x) : offset.y
        transition?.move(from: grab, by: offset, progress: min(1, travel / scaleDistance))
    }

    func end(translation: CGFloat, velocity: CGFloat, x: CGFloat = 0, velocityX: CGFloat = 0) -> Bool {
        guard phase == .dragging, !fromEdge else { return false }
        move(translation, x: x)
        releaseVelocity = CGPoint(x: velocityX, y: velocity)
        return commit(translation: translation, velocity: velocity)
    }

    func endEdge(translation: CGFloat, velocity: CGFloat, y: CGFloat = 0, velocityY: CGFloat = 0) -> Bool {
        guard phase == .dragging, fromEdge else { return false }
        moveEdge(translation, y: y)
        releaseVelocity = CGPoint(x: velocity, y: velocityY)
        return commit(translation: translation, velocity: velocity)
    }

    private func commit(translation: CGFloat, velocity: CGFloat) -> Bool {
        let reversed = peak - translation >= 24 || velocity < -300
        guard !reversed, translation >= threshold || Self.isFlick(distance: translation, velocity: velocity) else {
            cancel()
            return false
        }
        phase = .committed
        return true
    }

    /// The button and the pan must not close the same presentation twice.
    func requestClose() -> UUID? {
        guard phase == .idle || phase == .committed, transition?.isBeingDismissed != true else { return nil }
        let token = UUID()
        phase = .waiting(token)
        return token
    }

    func dismiss(_ token: UUID, action: () -> Void) {
        guard phase == .waiting(token) else { return }
        phase = .finishing(token)
        action()
    }

    // Only route ordinary dismissals to UIKit. A minimize moves the live video instead.
    func routeToZoom(_ touch: UITouch) -> Bool {
        guard phase == .idle, transition?.canUseNativePan == true else { return false }
        zoomTouch = touch
        return true
    }

    func acceptsZoom(velocity: CGVector, in view: UIView, at location: CGPoint) -> Bool {
        guard phase == .idle else { return false }
        if let edge = zoomEdge, edge.view?.window === view.window {
            let backVelocity = view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? -velocity.dx : velocity.dx
            let threshold = edge is UIScreenEdgePanGestureRecognizer ? abs(velocity.dy) * 0.55 : abs(velocity.dy)
            guard backVelocity > 0, backVelocity > threshold else { return false }
            let point = edge.location(in: view)
            guard hypot(point.x - location.x, point.y - location.y) < 2 else { return false }
            zoomEdge = nil
            zoomTouch = nil
            return true
        }
        guard let touch = zoomTouch, touch.window === view.window,
              touch.phase == .began || touch.phase == .moved || touch.phase == .stationary else { return false }
        let point = touch.location(in: view)
        guard hypot(point.x - location.x, point.y - location.y) < 2 else { return false }
        zoomTouch = nil // UIKit now owns the decision, including a possible cancellation.
        return Self.isDownward(CGPoint(x: velocity.dx, y: velocity.dy))
    }

    func finishUnclaimedFlick(offset: CGPoint, velocity: CGFloat) -> Bool {
        defer { zoomTouch = nil }
        guard zoomTouch != nil, phase == .idle, transition?.isBeingDismissed == false else { return false }
        return Self.isDownward(offset) && Self.isFlick(distance: offset.y, velocity: velocity)
    }

    func commitNativeDismissal() {
        guard phase == .idle else { return }
        phase = .finishing(UUID())
    }

    func finishFullscreenZoom() {
        guard phase == .committed else { return }
        phase = .finishing(UUID())
        // Remove the extra translation while the system zoom is shrinking the cover.
        withAnimation(.easeInOut(duration: 0.24)) { distance = 0 }
    }

    func cancel() {
        zoomTouch = nil
        zoomEdge = nil
        guard phase == .dragging else { return }
        transition?.restore(animated: true)
        fromEdge = false
        edgeRightToLeft = false
        releaseVelocity = .zero
        phase = .idle
        distance = 0
    }

    func reset() {
        transition?.restore(animated: false)
        fromEdge = false
        edgeRightToLeft = false
        releaseVelocity = .zero
        zoomTouch = nil
        zoomEdge = nil
        phase = .idle
        distance = 0
    }
}

/// Shared horizontal back-drag driver used by both the leading screen edge and
/// the first page of `VideoDetailTabs`.
@MainActor
final class VideoHorizontalBackDriver {
    weak var pull: VideoPullDismissal?
    var routesToZoom = false
    var onCommit: () -> Void = {}

    func shouldBegin(_ pan: UIPanGestureRecognizer, isRightToLeft: Bool, fromScreenEdge: Bool = false) -> Bool {
        guard let pull, pull.phase == .idle, let transition = pull.transition,
            transition.canBeginEdgeBack else { return false }
        let window = pan.view?.window
        let velocity = pan.velocity(in: window)
        let translation = pan.translation(in: window)
        guard VideoPullDismissal.isBackDirection(
            velocity: velocity,
            translation: translation,
            isRightToLeft: isRightToLeft,
            fromScreenEdge: fromScreenEdge
        ) else { return false }
        routesToZoom = transition.canUseNativePan
        pull.zoomEdge = routesToZoom ? pan : nil
        return true
    }

    func shouldRecognizeSimultaneously(_ pan: UIPanGestureRecognizer, with other: UIGestureRecognizer) -> Bool {
        routesToZoom && other is UIPanGestureRecognizer && !(other.view is UIScrollView)
    }

    func handleAction(_ pan: UIPanGestureRecognizer, isRightToLeft: Bool) {
        guard let pull else { return }
        guard let window = pan.view?.window else {
            routesToZoom = false
            pull.cancel()
            return
        }
        let translation = pan.translation(in: window)
        // Let UIKit claim this touch during recognition. If it declines, take
        // the original translation into the same interactive pull as the video.
        if pan.state == .cancelled || pan.state == .failed {
            routesToZoom = false
            if pull.fromEdge || pull.zoomEdge === pan { pull.cancel() }
            return
        }
        if routesToZoom {
            guard pull.zoomEdge === pan, pan.state != .began else { return }
        }
        if pan.state == .began || routesToZoom {
            routesToZoom = false
            let point = pan.location(in: window)
            let origin = CGPoint(x: point.x - translation.x, y: point.y - translation.y)
            pull.beginEdge(width: window.bounds.width, origin: origin, rightToLeft: isRightToLeft)
        }
        let backTranslation = isRightToLeft ? -translation.x : translation.x
        switch pan.state {
        case .began, .changed:
            pull.moveEdge(backTranslation, y: translation.y)
        case .ended:
            let velocity = pan.velocity(in: window)
            let backVelocity = isRightToLeft ? -velocity.x : velocity.x
            if pull.endEdge(translation: backTranslation, velocity: backVelocity,
                            y: translation.y, velocityY: velocity.y) { onCommit() }
        default: break
        }
    }
}

/// Only a swipe starting at the screen edge takes precedence over the pager.
struct VideoEdgeBackGesture: UIGestureRecognizerRepresentable {
    let pull: VideoPullDismissal
    let enabled: Bool
    let onCommit: () -> Void
    @Environment(\.layoutDirection) private var layoutDirection

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let driver = VideoHorizontalBackDriver()
        var isRightToLeft = false

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIScreenEdgePanGestureRecognizer else { return false }
            return driver.shouldBegin(pan, isRightToLeft: isRightToLeft, fromScreenEdge: true)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool {
            // The pager and descendant pans (e.g. VideoPullGesture) must wait for the edge,
            // while UIKit's ancestor zoom pan must not.
            if other === (other.view as? UIScrollView)?.panGestureRecognizer {
                return true
            }
            if other is UIPanGestureRecognizer,
                let edgeView = gestureRecognizer.view,
                let otherView = other.view,
                otherView !== edgeView,
                otherView.isDescendant(of: edgeView)
            {
                return true
            }
            return false
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            return driver.shouldRecognizeSimultaneously(pan, with: other)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIScreenEdgePanGestureRecognizer {
        let pan = UIScreenEdgePanGestureRecognizer()
        pan.delegate = context.coordinator
        updateUIGestureRecognizer(pan, context: context)
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIScreenEdgePanGestureRecognizer, context: Context) {
        let isRightToLeft = layoutDirection == .rightToLeft
        context.coordinator.isRightToLeft = isRightToLeft
        context.coordinator.driver.pull = pull
        context.coordinator.driver.onCommit = onCommit
        pan.edges = isRightToLeft ? .right : .left
        pan.isEnabled = enabled
    }

    func handleUIGestureRecognizerAction(_ pan: UIScreenEdgePanGestureRecognizer, context: Context) {
        context.coordinator.driver.handleAction(pan, isRightToLeft: context.coordinator.isRightToLeft)
    }
}

/// Inline-to-full-screen zoom has a separate gesture and rotation lifecycle.
struct FullscreenPullPresentation: ViewModifier {
    let pull: VideoPullDismissal
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let sessionID: UUID

    func body(content: Content) -> some View {
        let progress = reduceMotion ? 0 : pull.progress
        content
            .environment(pull)
            .background(Color(uiColor: .systemBackground))
            .mask { RoundedRectangle(cornerRadius: 28 * progress, style: .continuous).ignoresSafeArea() }
            .scaleEffect(1 - 0.08 * progress, anchor: .top)
            .offset(y: reduceMotion ? 0 : pull.distance)
            .opacity(reduceMotion ? (1 - 0.12 * pull.progress) : 1)
            .allowsHitTesting(!pull.isLeaving)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in pull.cancel() }
            .onChange(of: scenePhase) { if scenePhase != .active { pull.cancel() } }
            .onChange(of: sessionID) { pull.reset() }
            .onDisappear { pull.reset() }
            .presentationBackground(.clear)
            .interactiveDismissDisabled()
    }
}

/// Attach only to the video tap target, below transport buttons and the timeline.
struct VideoPullGesture: UIGestureRecognizerRepresentable {
    let pull: VideoPullDismissal
    let reduceMotion: Bool
    let enabled: Bool
    let onCommit: () -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private(set) var origin: CGPoint = .zero
        weak var pull: VideoPullDismissal?
        private(set) var routesToZoom = false

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard gestureRecognizer.numberOfTouches == 0 else { return false }
            routesToZoom = pull?.routeToZoom(touch) == true
            origin = touch.location(in: touch.window)
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            routesToZoom
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let window = pan.view?.window else { return false }
            return VideoPullDismissal.isDownward(offset(pan, in: window))
        }

        func offset(_ pan: UIPanGestureRecognizer, in window: UIWindow) -> CGPoint {
            let point = pan.location(in: window)
            return CGPoint(x: point.x - origin.x, y: point.y - origin.y)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        context.coordinator.pull = pull
        pan.isEnabled = enabled
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
        context.coordinator.pull = pull
        pan.isEnabled = enabled
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        // The video itself moves under the finger. Measure in the stationary window.
        guard let window = pan.view?.window else { pull.cancel(); return }
        let offset = context.coordinator.offset(pan, in: window)
        if context.coordinator.routesToZoom {
            // A very short flick can end before UIKit starts its interactive zoom.
            // Never drive the view here or override an accepted system gesture.
            if pan.state == .ended, pull.finishUnclaimedFlick(offset: offset, velocity: pan.velocity(in: window).y) {
                onCommit()
            }
            return
        }
        let rebound: Animation = reduceMotion ? .linear(duration: 0.12) : .spring(duration: 0.32)
        switch pan.state {
        case .began:
            pull.begin(height: window.bounds.height, origin: context.coordinator.origin)
            pull.move(offset.y, x: offset.x)
        case .changed:
            pull.move(offset.y, x: offset.x)
        case .ended:
            let velocity = pan.velocity(in: window)
            let committed = withAnimation(rebound) {
                pull.end(translation: offset.y, velocity: velocity.y, x: offset.x, velocityX: velocity.x)
            }
            if committed { onCommit() }
        case .cancelled, .failed:
            if !pull.fromEdge { withAnimation(rebound) { pull.cancel() } }
        default: break
        }
    }
}
