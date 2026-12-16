import SwiftUI
import UIKit

enum PagerLeadingBackDirection: Equatable {
    case undecided
    case back
    case other
}

/// Custom horizontal back-swipe handler when a pager is not inside a `UINavigationController`
/// (e.g., full-screen video player dismissal/minimization).
struct PagerLeadingBackHandler {
    let isEnabled: Bool
    let shouldBegin: (_ pan: UIPanGestureRecognizer, _ isRightToLeft: Bool) -> Bool
    let shouldRecognizeSimultaneously: (_ pan: UIPanGestureRecognizer, _ other: UIGestureRecognizer) -> Bool
    let handleAction: (_ pan: UIPanGestureRecognizer, _ isRightToLeft: Bool) -> Void
}

/// Passively inspects touches on a `UIPageViewController` so a back-direction drag at the leading
/// edge cancels the pager's internal pan gesture and lets `UINavigationController`'s
/// `interactiveContentPopGestureRecognizer` handle the swipe, while preserving bounce elsewhere.
@MainActor
final class PagerLeadingBackGateRecognizer: UIGestureRecognizer {
    var canIntercept: () -> Bool = { false }
    var isRightToLeft: () -> Bool = { false }
    var onBackDetected: () -> Void = {}

    private var startLocation: CGPoint?

    static func classifyLeadingBackPan(
        translation: CGPoint,
        isRightToLeft: Bool,
        slop: CGFloat = 4
    ) -> PagerLeadingBackDirection {
        if hypot(translation.x, translation.y) < slop {
            return .undecided
        }
        let backDelta = isRightToLeft ? -translation.x : translation.x
        return backDelta > abs(translation.y) ? .back : .other
    }

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        guard (event.allTouches?.count ?? touches.count) == 1,
            let touch = touches.first,
            canIntercept()
        else {
            state = .failed
            return
        }
        startLocation = touch.location(in: view?.window)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard state == .possible else { return }
        guard canIntercept(), let startLocation, let touch = touches.first else {
            state = .failed
            return
        }
        let current = touch.location(in: view?.window)
        let translation = CGPoint(x: current.x - startLocation.x, y: current.y - startLocation.y)
        switch Self.classifyLeadingBackPan(translation: translation, isRightToLeft: isRightToLeft()) {
        case .undecided:
            return
        case .back:
            onBackDetected()
            // Fail immediately so UIKit's interactiveContentPopGestureRecognizer never blocks on this gate.
            state = .failed
        case .other:
            state = .failed
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        if state == .possible {
            state = .failed
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        if state == .possible {
            state = .failed
        }
    }

    override func reset() {
        super.reset()
        startLocation = nil
    }
}

/// Coordinates leading-edge back swipes on a `UIPageViewController` without replacing UIKit's
/// internal scroll-view or navigation-controller delegates.
@MainActor
final class PagerLeadingBackCoordinator: NSObject, UIGestureRecognizerDelegate {
    private enum Mode {
        case none
        case navigationPop
        case custom
    }

    private var mode: Mode = .none
    private weak var pageViewController: UIPageViewController?
    private var isAtLeadingEdge: () -> Bool = { false }
    private var isRightToLeft: () -> Bool = { false }

    private var gateRecognizer: PagerLeadingBackGateRecognizer?
    private var customPanRecognizer: UIPanGestureRecognizer?
    private var customHandler: PagerLeadingBackHandler?
    private weak var wiredEdgePop: UIGestureRecognizer?

    var installedGateRecognizer: PagerLeadingBackGateRecognizer? { gateRecognizer }
    var installedCustomPanRecognizer: UIPanGestureRecognizer? { customPanRecognizer }

    func attachNavigationPop(
        to pageViewController: UIPageViewController,
        isAtLeadingEdge: @escaping () -> Bool,
        isRightToLeft: @escaping () -> Bool
    ) {
        detach()
        mode = .navigationPop
        self.pageViewController = pageViewController
        self.isAtLeadingEdge = isAtLeadingEdge
        self.isRightToLeft = isRightToLeft

        let gate = PagerLeadingBackGateRecognizer()
        gate.delegate = self
        gate.canIntercept = { [weak self] in
            self?.canInterceptNavigationPop() ?? false
        }
        gate.isRightToLeft = { [weak self] in
            self?.isRightToLeft() ?? false
        }
        gate.onBackDetected = { [weak self] in
            self?.cancelCurrentPagerPan()
        }
        pageViewController.view.addGestureRecognizer(gate)
        gateRecognizer = gate
        syncNavigationEdgePop(for: pageViewController)
    }

    func attachCustom(
        to pageViewController: UIPageViewController,
        handler: PagerLeadingBackHandler,
        isAtLeadingEdge: @escaping () -> Bool,
        isRightToLeft: @escaping () -> Bool
    ) {
        if mode == .custom, self.pageViewController === pageViewController, let customPanRecognizer {
            self.customHandler = handler
            self.isAtLeadingEdge = isAtLeadingEdge
            self.isRightToLeft = isRightToLeft
            customPanRecognizer.isEnabled = handler.isEnabled
            return
        }

        detach()
        mode = .custom
        self.pageViewController = pageViewController
        self.customHandler = handler
        self.isAtLeadingEdge = isAtLeadingEdge
        self.isRightToLeft = isRightToLeft

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleCustomPan(_:)))
        pan.maximumNumberOfTouches = 1
        pan.isEnabled = handler.isEnabled
        pan.delegate = self
        pageViewController.view.addGestureRecognizer(pan)
        customPanRecognizer = pan
    }

    func updateCustom(handler: PagerLeadingBackHandler) {
        guard mode == .custom else { return }
        customHandler = handler
        customPanRecognizer?.isEnabled = handler.isEnabled
    }

    func syncNavigationEdgePop(for pageViewController: UIPageViewController) {
        guard mode == .navigationPop,
            let edgePop = pageViewController.navigationController?.interactivePopGestureRecognizer,
            let pagerPan = pagerScrollView(in: pageViewController)?.panGestureRecognizer,
            wiredEdgePop !== edgePop
        else { return }
        pagerPan.require(toFail: edgePop)
        wiredEdgePop = edgePop
    }

    func detach() {
        if let gateRecognizer {
            gateRecognizer.view?.removeGestureRecognizer(gateRecognizer)
        }
        if let customPanRecognizer {
            customPanRecognizer.view?.removeGestureRecognizer(customPanRecognizer)
        }
        gateRecognizer = nil
        customPanRecognizer = nil
        customHandler = nil
        wiredEdgePop = nil
        pageViewController = nil
        isAtLeadingEdge = { false }
        isRightToLeft = { false }
        mode = .none
    }

    func pagerScrollView(in pageViewController: UIPageViewController) -> UIScrollView? {
        pageViewController.view.subviews.first { $0 is UIScrollView } as? UIScrollView
    }

    private func canInterceptNavigationPop() -> Bool {
        guard let pageViewController,
            isAtLeadingEdge(),
            let scrollView = pagerScrollView(in: pageViewController),
            !scrollView.isDragging,
            !scrollView.isDecelerating,
            let navigationController = pageViewController.navigationController,
            navigationController.viewControllers.count > 1,
            navigationController.interactiveContentPopGestureRecognizer?.isEnabled == true
        else { return false }
        return true
    }

    private func canInterceptCustomBack() -> Bool {
        guard let pageViewController,
            let customHandler,
            customHandler.isEnabled,
            isAtLeadingEdge(),
            let scrollView = pagerScrollView(in: pageViewController),
            !scrollView.isDragging,
            !scrollView.isDecelerating
        else { return false }
        return true
    }

    private func cancelCurrentPagerPan() {
        guard let pageViewController,
            let pan = pagerScrollView(in: pageViewController)?.panGestureRecognizer,
            pan.isEnabled
        else { return }
        pan.isEnabled = false
        pan.isEnabled = true
    }

    @objc private func handleCustomPan(_ pan: UIPanGestureRecognizer) {
        customHandler?.handleAction(pan, isRightToLeft())
    }

    private static func isInteractiveControlView(_ view: UIView?) -> Bool {
        var current = view
        while let node = current {
            if node is UITextView || node is UITextField || node is UISlider {
                return true
            }
            current = node.superview
        }
        return false
    }

    // MARK: - UIGestureRecognizerDelegate

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if gestureRecognizer === customPanRecognizer {
            guard canInterceptCustomBack() else { return false }
            return !Self.isInteractiveControlView(touch.view)
        }
        return true
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === customPanRecognizer, let pan = gestureRecognizer as? UIPanGestureRecognizer {
            guard canInterceptCustomBack(), let customHandler else { return false }
            return customHandler.shouldBegin(pan, isRightToLeft())
        }
        return true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
        guard let pageViewController else { return false }
        if gestureRecognizer === gateRecognizer {
            return other === pagerScrollView(in: pageViewController)?.panGestureRecognizer
                && canInterceptNavigationPop()
        }
        if gestureRecognizer === customPanRecognizer {
            return canInterceptCustomBack() && other === (other.view as? UIScrollView)?.panGestureRecognizer
        }
        return false
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRequireFailureOf other: UIGestureRecognizer
    ) -> Bool {
        if gestureRecognizer === customPanRecognizer {
            return other is UIScreenEdgePanGestureRecognizer
        }
        return false
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        guard let pageViewController else { return false }
        if gestureRecognizer === gateRecognizer {
            return other !== pagerScrollView(in: pageViewController)?.panGestureRecognizer
        }
        if gestureRecognizer === customPanRecognizer, let pan = gestureRecognizer as? UIPanGestureRecognizer {
            return customHandler?.shouldRecognizeSimultaneously(pan, other) ?? false
        }
        return false
    }
}

/// Keep the segmented control and UIKit's page order in sync.
struct PagePicker<Tab: Hashable>: View {
    let title: LocalizedStringResource
    let tabs: [Tab]
    @Binding var selection: Tab
    let label: (Tab) -> LocalizedStringResource

    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(tabs, id: \.self) { tab in
                Text(label(tab)).tag(tab)
            }
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: .infinity)
    }
}

/// A stable set of SwiftUI pages with native, interactive horizontal transitions.
/// Scope the controller's identity to the tab set so UIKit discards stale neighbors.
struct PageViewController<Tab: Hashable, Layout: Equatable, Page: View>: UIViewControllerRepresentable {
    let tabs: [Tab]
    @Binding var selection: Tab
    /// Rebuild the hosted content only when its layout or captured inputs change.
    /// Changes to observed models are already handled inside each persistent host.
    let layout: Layout
    var pickerEdge: UIScrollEdgeElementContainerInteraction? = nil
    var leadingBackHandler: PagerLeadingBackHandler? = nil
    /// Called after a committed transition, when changing the outer layout is safe.
    var onSettled: ((Tab) -> Void)? = nil
    @ViewBuilder let page: (Tab, Bool) -> Page

    // Observe selection in each host. Replacing its root while UIKit detaches
    // a page can invalidate the scroll view's cached position.
    struct HostedPage: View {
        let tab: Tab
        @Binding var selection: Tab
        let content: (Tab, Bool) -> Page

        var body: some View {
            content(tab, selection == tab)
        }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection

    func makeCoordinator() -> Coordinator {
        Coordinator(tabs: tabs, selection: $selection)
    }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let controller = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal)
        controller.dataSource = context.coordinator
        controller.delegate = context.coordinator
        context.coordinator.configureLeadingBack(on: controller, handler: leadingBackHandler)
        return controller
    }

    func updateUIViewController(_ controller: UIPageViewController, context: Context) {
        let coordinator = context.coordinator
        coordinator.selection = $selection
        coordinator.onSettled = onSettled
        coordinator.animate = !reduceMotion && !context.transaction.disablesAnimations
        coordinator.rightToLeft = layoutDirection == .rightToLeft
        coordinator.configureLeadingBack(on: controller, handler: leadingBackHandler)
        coordinator.leadingBackCoordinator.syncNavigationEdgePop(for: controller)
        if coordinator.layout != layout {
            coordinator.layout = layout
            for tab in tabs {
                let content = HostedPage(tab: tab, selection: $selection, content: page)
                if let host = coordinator.hosts[tab] {
                    host.rootView = content
                } else {
                    let host = PageController(rootView: content)
                    host.pickerEdge = pickerEdge
                    // The parent SwiftUI layout already resizes the pager for the keyboard.
                    host.safeAreaRegions = .container
                    host.view.backgroundColor = .clear
                    coordinator.hosts[tab] = host
                }
            }
        }
        coordinator.show(selection, in: controller)
        coordinator.hosts[selection]?.connectPicker()
    }

    static func dismantleUIViewController(_ controller: UIPageViewController, coordinator: Coordinator) {
        coordinator.leadingBackCoordinator.detach()
        controller.delegate = nil
        controller.dataSource = nil
        coordinator.onSettled = nil
        coordinator.hosts.removeAll()
    }

    final class PageController: UIHostingController<HostedPage> {
        weak var pickerEdge: UIScrollEdgeElementContainerInteraction?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            connectPicker()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            connectPicker()
        }

        func connectPicker() {
            guard let pickerEdge, let view = viewIfLoaded, view.window != nil,
                rootView.selection == rootView.tab,
                pickerEdge.scrollView?.isDescendant(of: view) != true else { return }
            // SwiftUI doesn't always register its List as the controller's content scroll view.
            guard let scrollView = contentScrollView(for: .top) ?? firstScrollView(in: view) else { return }
            pickerEdge.scrollView = scrollView
        }

        private func firstScrollView(in view: UIView) -> UIScrollView? {
            if view is UITextView { return nil }
            if let scroll = view as? UIScrollView { return scroll }
            for child in view.subviews {
                if let scroll = firstScrollView(in: child) { return scroll }
            }
            return nil
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        let tabs: [Tab]
        var selection: Binding<Tab>
        var onSettled: ((Tab) -> Void)?
        var layout: Layout?
        var hosts: [Tab: PageController] = [:]
        var animate = false
        var rightToLeft = false
        let leadingBackCoordinator = PagerLeadingBackCoordinator()
        private var hasConfiguredLeadingBack = false
        private var usesCustomLeadingBack = false
        private var transitioning = false

        init(tabs: [Tab], selection: Binding<Tab>) {
            self.tabs = tabs
            self.selection = selection
        }

        func configureLeadingBack(on controller: UIPageViewController, handler: PagerLeadingBackHandler?) {
            let usesCustom = handler != nil
            if !hasConfiguredLeadingBack || usesCustom != usesCustomLeadingBack {
                hasConfiguredLeadingBack = true
                usesCustomLeadingBack = usesCustom
                if let handler {
                    leadingBackCoordinator.attachCustom(
                        to: controller,
                        handler: handler,
                        isAtLeadingEdge: { [weak self, weak controller] in
                            guard let self, let controller else { return false }
                            return self.isAtLeadingEdge(in: controller)
                        },
                        isRightToLeft: { [weak self] in self?.rightToLeft ?? false }
                    )
                } else {
                    leadingBackCoordinator.attachNavigationPop(
                        to: controller,
                        isAtLeadingEdge: { [weak self, weak controller] in
                            guard let self, let controller else { return false }
                            return self.isAtLeadingEdge(in: controller)
                        },
                        isRightToLeft: { [weak self] in self?.rightToLeft ?? false }
                    )
                }
            } else if let handler {
                leadingBackCoordinator.updateCustom(handler: handler)
            }
        }

        private func isAtLeadingEdge(in controller: UIPageViewController) -> Bool {
            !transitioning && tabs.first.flatMap { hosts[$0] } === controller.viewControllers?.first
        }

        // Serialize transitions. A newer picker tap wins over an unfinished swipe or animation.
        func show(_ target: Tab, in controller: UIPageViewController) {
            guard !transitioning, let host = hosts[target], let index = tabs.firstIndex(of: target) else { return }
            let current = tabs.firstIndex { hosts[$0] === controller.viewControllers?.first }
            guard current != index else { return }
            controller.viewControllers?.first?.viewIfLoaded?.endEditing(true)
            let forward = (index > (current ?? -1)) != rightToLeft
            let animated = current != nil && animate && controller.view.window != nil
            transitioning = current != nil
            controller.setViewControllers([host], direction: forward ? .forward : .reverse, animated: animated) {
                [weak self, weak controller] _ in
                // UIKit can complete synchronously inside updateUIViewController.
                guard current != nil else { return }
                Task { @MainActor [weak self, weak controller] in
                    guard let self, let controller, !self.hosts.isEmpty else { return }
                    self.transitioning = false
                    if self.selection.wrappedValue == target, self.hosts[target] === controller.viewControllers?.first {
                        self.onSettled?(target)
                    }
                    self.show(self.selection.wrappedValue, in: controller)
                }
            }
        }

        func pageViewController(
            _ pageViewController: UIPageViewController, viewControllerBefore viewController: UIViewController
        ) -> UIViewController? {
            neighbor(of: viewController, step: rightToLeft ? 1 : -1)
        }

        func pageViewController(
            _ pageViewController: UIPageViewController, viewControllerAfter viewController: UIViewController
        ) -> UIViewController? {
            neighbor(of: viewController, step: rightToLeft ? -1 : 1)
        }

        private func neighbor(of controller: UIViewController, step: Int) -> UIViewController? {
            guard let index = tabs.firstIndex(where: { hosts[$0] === controller }),
                tabs.indices.contains(index + step) else { return nil }
            return hosts[tabs[index + step]]
        }

        func pageViewController(_ pageViewController: UIPageViewController, willTransitionTo pending: [UIViewController]) {
            transitioning = true
        }

        func pageViewController(
            _ pageViewController: UIPageViewController, didFinishAnimating finished: Bool,
            previousViewControllers previous: [UIViewController], transitionCompleted completed: Bool
        ) {
            transitioning = false
            guard completed, let tab = tabs.first(where: { hosts[$0] === pageViewController.viewControllers?.first }),
                hosts[selection.wrappedValue] === previous.first || selection.wrappedValue == tab else {
                show(selection.wrappedValue, in: pageViewController)
                return
            }
            previous.first?.viewIfLoaded?.endEditing(true)
            if selection.wrappedValue != tab { selection.wrappedValue = tab }
            onSettled?(tab)
        }
    }
}
