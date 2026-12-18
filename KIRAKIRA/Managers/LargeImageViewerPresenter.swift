import SwiftUI
import UIKit

@MainActor
@Observable
final class LargeImageViewerContext {
    var loadedImage: UIImage?
    var didImageLoadFail = false
    var areControlsVisible = true
    private(set) var isDismissing = false

    private weak var scrollView: UIScrollView?
    private weak var imageView: UIImageView?
    private var isImageHidden = false
    private var onRequestDismiss: (() -> Void)?

    init(initialImage: UIImage? = nil) {
        loadedImage = initialImage
    }

    var isAtMinimumZoom: Bool {
        guard let scrollView else { return true }
        return scrollView.zoomScale <= scrollView.minimumZoomScale + 0.01
    }

    var currentImage: UIImage? {
        imageView?.image ?? loadedImage
    }

    func connect(dismissHandler: @escaping () -> Void) {
        onRequestDismiss = dismissHandler
    }

    func connect(scrollView: UIScrollView, imageView: UIImageView) {
        self.scrollView = scrollView
        self.imageView = imageView
        imageView.isHidden = isImageHidden
    }

    func imageFrame(in targetView: UIView) -> CGRect? {
        guard let imageView,
            imageView.image != nil,
            !imageView.bounds.isEmpty
        else { return nil }
        return imageView.convert(imageView.bounds, to: targetView)
    }

    func setImageHidden(_ hidden: Bool) {
        isImageHidden = hidden
        imageView?.isHidden = hidden
    }

    func dismiss() {
        guard !isDismissing, let onRequestDismiss else { return }
        isDismissing = true
        areControlsVisible = false

        guard let scrollView,
            scrollView.zoomScale > scrollView.minimumZoomScale + 0.01
        else {
            onRequestDismiss()
            return
        }

        UIView.animate(
            withDuration: 0.2,
            delay: 0,
            options: [.curveEaseOut, .beginFromCurrentState]
        ) {
            scrollView.setZoomScale(scrollView.minimumZoomScale, animated: false)
            scrollView.layoutIfNeeded()
        } completion: { _ in
            onRequestDismiss()
        }
    }
}

@MainActor
enum LargeImageViewerPresenter {
    static func present(
        imageURL: URL,
        title: String?,
        source: ZoomTransitionSource
    ) {
        guard let sourceView = source.imageView else { return }
        guard let presentingController = sourceView.nearestViewController
            ?? sourceView.window?.rootViewController?.topmostViewController
        else { return }

        let context = LargeImageViewerContext(initialImage: sourceView.image)
        let viewer = LargeImageViewerView(
            imageURL: imageURL,
            title: title,
            context: context
        )
        let controller = LargeImageViewerController(
            viewer: viewer,
            context: context,
            source: source
        )
        context.connect { [weak controller] in
            controller?.dismissAnimated()
        }

        presentingController.present(controller, animated: false)
    }
}

private final class LargeImageViewerController: UIViewController, UIGestureRecognizerDelegate {
    private let backdropView = UIView()
    private let hostingController: UIHostingController<LargeImageViewerView>
    private let context: LargeImageViewerContext
    private weak var source: ZoomTransitionSource?

    private let dismissPanGesture = UIPanGestureRecognizer()
    private var transitionImageView: UIImageView?
    private var activeAnimator: UIViewPropertyAnimator?
    private var dragStartCenter = CGPoint.zero
    private var hasPresented = false
    private var isTransitioning = false

    init(
        viewer: LargeImageViewerView,
        context: LargeImageViewerContext,
        source: ZoomTransitionSource
    ) {
        self.hostingController = UIHostingController(rootView: viewer)
        self.context = context
        self.source = source
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalPresentationCapturesStatusBarAppearance = true
        overrideUserInterfaceStyle = .dark
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var childForStatusBarHidden: UIViewController? { hostingController }
    override var childForStatusBarStyle: UIViewController? { hostingController }
    override var childForHomeIndicatorAutoHidden: UIViewController? { hostingController }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        backdropView.backgroundColor = .black
        backdropView.alpha = 0
        backdropView.frame = view.bounds
        backdropView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(backdropView)

        addChild(hostingController)
        hostingController.view.backgroundColor = .clear
        hostingController.view.alpha = 0
        hostingController.view.frame = view.bounds
        hostingController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(hostingController.view)
        hostingController.didMove(toParent: self)

        dismissPanGesture.addTarget(self, action: #selector(handleDismissPan(_:)))
        dismissPanGesture.maximumNumberOfTouches = 1
        dismissPanGesture.delegate = self
        view.addGestureRecognizer(dismissPanGesture)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !hasPresented else { return }
        hasPresented = true
        animatePresent()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        source?.imageView?.isHidden = false
        activeAnimator?.stopAnimation(true)
        activeAnimator = nil
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === dismissPanGesture,
            !isTransitioning,
            !context.isDismissing,
            presentedViewController == nil,
            context.isAtMinimumZoom
        else { return false }

        let velocity = dismissPanGesture.velocity(in: view)
        return velocity.y > 0 && abs(velocity.y) > abs(velocity.x)
    }

    func dismissAnimated() {
        animateDismiss(initialVelocity: .zero)
    }

    @objc private func handleDismissPan(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began:
            guard let image = context.currentImage else { return }
            let startFrame = context.imageFrame(in: view) ?? fittedImageFrame(for: image, in: view.bounds)
            let floatingImageView = makeTransitionImageView(image: image, frame: startFrame, cornerRadius: 0)
            view.addSubview(floatingImageView)
            transitionImageView = floatingImageView
            dragStartCenter = floatingImageView.center

            source?.imageView?.isHidden = true
            context.setImageHidden(true)

            UIView.animate(
                withDuration: 0.15,
                delay: 0,
                options: [.curveEaseOut, .beginFromCurrentState]
            ) {
                self.hostingController.view.alpha = 0
            }

        case .changed:
            guard let floatingImageView = transitionImageView else { return }
            let translation = pan.translation(in: view)
            let progress = min(max(translation.y / 260, 0), 1)
            let scale = 1 - progress * 0.35
            floatingImageView.center = CGPoint(
                x: dragStartCenter.x + translation.x,
                y: dragStartCenter.y + translation.y
            )
            floatingImageView.transform = CGAffineTransform(scaleX: scale, y: scale)
            backdropView.alpha = max(0, 1 - progress * 1.15)

        case .ended, .cancelled, .failed:
            guard let floatingImageView = transitionImageView else { return }
            let translation = pan.translation(in: view)
            let velocity = pan.velocity(in: view)
            let shouldDismiss = pan.state == .ended
                && velocity.y >= -100
                && (translation.y > 100 || velocity.y > 700)

            if shouldDismiss {
                animateDismiss(initialVelocity: velocity)
                return
            }

            isTransitioning = true
            let timing = UISpringTimingParameters(
                dampingRatio: 0.86,
                initialVelocity: springVelocity(
                    from: velocity,
                    current: floatingImageView.center,
                    target: dragStartCenter
                )
            )
            let animator = UIViewPropertyAnimator(duration: 0.36, timingParameters: timing)
            animator.addAnimations {
                floatingImageView.transform = .identity
                floatingImageView.center = self.dragStartCenter
                self.backdropView.alpha = 1
                self.hostingController.view.alpha = 1
            }
            animator.addCompletion { _ in
                self.context.setImageHidden(false)
                self.source?.imageView?.isHidden = false
                floatingImageView.removeFromSuperview()
                self.transitionImageView = nil
                self.activeAnimator = nil
                self.isTransitioning = false
            }
            activeAnimator = animator
            animator.startAnimation()

        default:
            break
        }
    }

    private func animatePresent() {
        guard !UIAccessibility.isReduceMotionEnabled,
            let sourceView = source?.imageView,
            sourceView.window != nil,
            let image = context.currentImage
        else {
            UIView.animate(
                withDuration: 0.22,
                delay: 0,
                options: [.curveEaseOut, .beginFromCurrentState]
            ) {
                self.backdropView.alpha = 1
                self.hostingController.view.alpha = 1
            }
            return
        }

        isTransitioning = true
        let sourceFrame = sourceView.convert(sourceView.bounds, to: view)
        let destinationFrame = fittedImageFrame(for: image, in: view.bounds)
        let floatingImageView = makeTransitionImageView(
            image: image,
            frame: sourceFrame,
            cornerRadius: sourceView.layer.cornerRadius
        )
        view.addSubview(floatingImageView)
        transitionImageView = floatingImageView

        sourceView.isHidden = true
        context.setImageHidden(true)

        let timing = UISpringTimingParameters(dampingRatio: 0.84, initialVelocity: .zero)
        let animator = UIViewPropertyAnimator(duration: 0.42, timingParameters: timing)
        animator.addAnimations {
            floatingImageView.frame = destinationFrame
            floatingImageView.layer.cornerRadius = 0
            self.backdropView.alpha = 1
            self.hostingController.view.alpha = 1
        }
        animator.addCompletion { _ in
            self.context.setImageHidden(false)
            sourceView.isHidden = false
            floatingImageView.removeFromSuperview()
            self.transitionImageView = nil
            self.activeAnimator = nil
            self.isTransitioning = false
        }
        activeAnimator = animator
        animator.startAnimation()
    }

    private func animateDismiss(initialVelocity: CGPoint) {
        guard !isTransitioning else { return }
        isTransitioning = true

        if transitionImageView == nil, let image = context.currentImage {
            let startFrame = context.imageFrame(in: view) ?? fittedImageFrame(for: image, in: view.bounds)
            let floatingImageView = makeTransitionImageView(image: image, frame: startFrame, cornerRadius: 0)
            view.addSubview(floatingImageView)
            transitionImageView = floatingImageView
            context.setImageHidden(true)
            source?.imageView?.isHidden = true
            UIView.animate(
                withDuration: 0.12,
                delay: 0,
                options: [.curveEaseOut, .beginFromCurrentState]
            ) {
                self.hostingController.view.alpha = 0
            }
        }

        if let floatingImageView = transitionImageView {
            let visualFrame = floatingImageView.frame
            floatingImageView.transform = .identity
            floatingImageView.frame = visualFrame
        }

        let sourceView = source?.imageView
        let targetFrame = sourceView.flatMap { sourceView -> CGRect? in
            guard sourceView.window != nil else { return nil }
            let frame = sourceView.convert(sourceView.bounds, to: view)
            guard !frame.isEmpty, view.bounds.intersects(frame) else { return nil }
            return frame
        }

        guard !UIAccessibility.isReduceMotionEnabled,
            let sourceView,
            let targetFrame,
            let floatingImageView = transitionImageView
        else {
            UIView.animate(
                withDuration: 0.2,
                delay: 0,
                options: [.curveEaseOut, .beginFromCurrentState]
            ) {
                self.backdropView.alpha = 0
                self.hostingController.view.alpha = 0
                self.transitionImageView?.alpha = 0
            } completion: { _ in
                self.source?.imageView?.isHidden = false
                self.transitionImageView?.removeFromSuperview()
                self.transitionImageView = nil
                self.activeAnimator = nil
                self.dismiss(animated: false)
            }
            return
        }

        let targetCenter = CGPoint(x: targetFrame.midX, y: targetFrame.midY)
        let timing = UISpringTimingParameters(
            dampingRatio: 0.82,
            initialVelocity: springVelocity(
                from: initialVelocity,
                current: floatingImageView.center,
                target: targetCenter
            )
        )
        let animator = UIViewPropertyAnimator(duration: 0.44, timingParameters: timing)
        animator.addAnimations {
            floatingImageView.frame = targetFrame
            floatingImageView.layer.cornerRadius = sourceView.layer.cornerRadius
            self.backdropView.alpha = 0
            self.hostingController.view.alpha = 0
        }
        animator.addCompletion { _ in
            sourceView.isHidden = false
            floatingImageView.removeFromSuperview()
            self.transitionImageView = nil
            self.activeAnimator = nil
            self.dismiss(animated: false)
        }
        activeAnimator = animator
        animator.startAnimation()
    }

    private func makeTransitionImageView(
        image: UIImage,
        frame: CGRect,
        cornerRadius: CGFloat
    ) -> UIImageView {
        let imageView = UIImageView(frame: frame)
        imageView.image = image
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.layer.cornerCurve = .continuous
        imageView.layer.cornerRadius = cornerRadius
        return imageView
    }

    private func fittedImageFrame(for image: UIImage, in bounds: CGRect) -> CGRect {
        guard image.size.width > 0,
            image.size.height > 0,
            bounds.width > 0,
            bounds.height > 0
        else { return bounds }

        let fitScale = min(bounds.width / image.size.width, bounds.height / image.size.height)
        let size = CGSize(
            width: image.size.width * fitScale,
            height: image.size.height * fitScale
        )
        return CGRect(
            x: bounds.midX - size.width / 2,
            y: bounds.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
    }

    private func springVelocity(
        from gestureVelocity: CGPoint,
        current: CGPoint,
        target: CGPoint
    ) -> CGVector {
        let dx = target.x - current.x
        let dy = target.y - current.y
        let vx = abs(dx) > 1 ? gestureVelocity.x / dx : 0
        let vy = abs(dy) > 1 ? gestureVelocity.y / dy : 0
        return CGVector(
            dx: min(max(vx, -12), 12),
            dy: min(max(vy, -12), 12)
        )
    }
}

private extension UIView {
    var nearestViewController: UIViewController? {
        var responder: UIResponder? = self
        while let current = responder {
            if let viewController = current as? UIViewController {
                return viewController
            }
            responder = current.next
        }
        return nil
    }
}

private extension UIViewController {
    var topmostViewController: UIViewController {
        if let presentedViewController {
            return presentedViewController.topmostViewController
        }
        if let navigationController = self as? UINavigationController,
            let visibleViewController = navigationController.visibleViewController
        {
            return visibleViewController.topmostViewController
        }
        if let tabBarController = self as? UITabBarController,
            let selectedViewController = tabBarController.selectedViewController
        {
            return selectedViewController.topmostViewController
        }
        return self
    }
}
