import Testing
import UIKit

@testable import KIRAKIRA

@MainActor
struct PagerLeadingBackTests {
    @Test(arguments: [
        (CGPoint.zero, false, PagerLeadingBackDirection.undecided),
        (CGPoint(x: 3, y: 2), false, PagerLeadingBackDirection.undecided),
        (CGPoint(x: 10, y: 0), false, PagerLeadingBackDirection.back),
        (CGPoint(x: 10, y: 9), false, PagerLeadingBackDirection.back),
        (CGPoint(x: 10, y: 10), false, PagerLeadingBackDirection.other),
        (CGPoint(x: -10, y: 0), false, PagerLeadingBackDirection.other),
        (CGPoint(x: 0, y: 12), false, PagerLeadingBackDirection.other),
        (CGPoint(x: -10, y: 0), true, PagerLeadingBackDirection.back),
        (CGPoint(x: -10, y: 9), true, PagerLeadingBackDirection.back),
        (CGPoint(x: -10, y: 10), true, PagerLeadingBackDirection.other),
        (CGPoint(x: 10, y: 0), true, PagerLeadingBackDirection.other),
    ])
    func classifiesLeadingBackDirection(
        translation: CGPoint,
        isRightToLeft: Bool,
        expected: PagerLeadingBackDirection
    ) {
        let result = PagerLeadingBackGateRecognizer.classifyLeadingBackPan(
            translation: translation,
            isRightToLeft: isRightToLeft
        )
        #expect(result == expected)
    }

    @Test func navigationPopYieldsOnlyWhenPushedAndAtLeadingTab() throws {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        let rootVC = UIViewController()
        let pageVC = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal)
        let tab0 = UIViewController()
        let tab1 = UIViewController()
        pageVC.setViewControllers([tab0], direction: .forward, animated: false)

        let nav = UINavigationController(rootViewController: pageVC)
        window.rootViewController = nav
        window.makeKeyAndVisible()
        nav.view.layoutIfNeeded()

        var atLeading = true
        let coordinator = PagerLeadingBackCoordinator()
        coordinator.attachNavigationPop(
            to: pageVC,
            isAtLeadingEdge: { atLeading },
            isRightToLeft: { false }
        )
        defer { coordinator.detach() }

        let gate = try #require(coordinator.installedGateRecognizer)
        let pagerScroll = try #require(coordinator.pagerScrollView(in: pageVC))
        let unrelatedScroll = UIScrollView()

        // At root of navigation stack, leading bounce must remain active.
        #expect(!coordinator.gestureRecognizer(gate, shouldBeRequiredToFailBy: pagerScroll.panGestureRecognizer))

        // Replace root and push pageVC so navigation stack has depth > 1.
        nav.setViewControllers([rootVC, pageVC], animated: false)
        nav.view.layoutIfNeeded()
        coordinator.syncNavigationEdgePop(for: pageVC)

        #expect(nav.interactiveContentPopGestureRecognizer?.isEnabled == true)
        #expect(coordinator.gestureRecognizer(gate, shouldBeRequiredToFailBy: pagerScroll.panGestureRecognizer))
        #expect(!coordinator.gestureRecognizer(gate, shouldBeRequiredToFailBy: unrelatedScroll.panGestureRecognizer))
        #expect(!coordinator.gestureRecognizer(gate, shouldRecognizeSimultaneouslyWith: pagerScroll.panGestureRecognizer))
        #expect(coordinator.gestureRecognizer(gate, shouldRecognizeSimultaneouslyWith: unrelatedScroll.panGestureRecognizer))

        // On non-leading tab (or while transitioning), trailing bounce and swiping back to Tab 0 must remain active.
        pageVC.setViewControllers([tab1], direction: .forward, animated: false)
        atLeading = false
        #expect(!coordinator.gestureRecognizer(gate, shouldBeRequiredToFailBy: pagerScroll.panGestureRecognizer))
    }

    @Test func customBackHandlerGatesScrollViewsEdgePopAndTextControls() throws {
        let pageVC = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal)
        let tab0 = UIViewController()
        pageVC.setViewControllers([tab0], direction: .forward, animated: false)
        pageVC.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        pageVC.view.layoutIfNeeded()

        var atLeading = true
        var enabled = true
        let handler = PagerLeadingBackHandler(
            isEnabled: enabled,
            shouldBegin: { _, _ in true },
            shouldRecognizeSimultaneously: { _, _ in false },
            handleAction: { _, _ in }
        )

        let coordinator = PagerLeadingBackCoordinator()
        coordinator.attachCustom(
            to: pageVC,
            handler: handler,
            isAtLeadingEdge: { atLeading },
            isRightToLeft: { false }
        )
        defer { coordinator.detach() }

        let pan = try #require(coordinator.installedCustomPanRecognizer)
        let pagerScroll = try #require(coordinator.pagerScrollView(in: pageVC))
        let verticalScroll = UIScrollView()
        let edgePan = UIScreenEdgePanGestureRecognizer()

        #expect(coordinator.gestureRecognizer(pan, shouldRequireFailureOf: edgePan))
        #expect(coordinator.gestureRecognizer(pan, shouldBeRequiredToFailBy: pagerScroll.panGestureRecognizer))
        #expect(coordinator.gestureRecognizer(pan, shouldBeRequiredToFailBy: verticalScroll.panGestureRecognizer))

        atLeading = false
        #expect(!coordinator.gestureRecognizer(pan, shouldBeRequiredToFailBy: pagerScroll.panGestureRecognizer))
        #expect(!coordinator.gestureRecognizer(pan, shouldBeRequiredToFailBy: verticalScroll.panGestureRecognizer))

        atLeading = true
        enabled = false
        coordinator.updateCustom(
            handler: PagerLeadingBackHandler(
                isEnabled: enabled,
                shouldBegin: handler.shouldBegin,
                shouldRecognizeSimultaneously: handler.shouldRecognizeSimultaneously,
                handleAction: handler.handleAction
            )
        )
        #expect(!pan.isEnabled)
        #expect(!coordinator.gestureRecognizer(pan, shouldBeRequiredToFailBy: pagerScroll.panGestureRecognizer))
    }
}
