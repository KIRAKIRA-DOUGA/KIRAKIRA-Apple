import SwiftUI
import UIKit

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
        return controller
    }

    func updateUIViewController(_ controller: UIPageViewController, context: Context) {
        let coordinator = context.coordinator
        coordinator.selection = $selection
        coordinator.onSettled = onSettled
        coordinator.animate = !reduceMotion && !context.transaction.disablesAnimations
        coordinator.rightToLeft = layoutDirection == .rightToLeft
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
        private var transitioning = false

        init(tabs: [Tab], selection: Binding<Tab>) {
            self.tabs = tabs
            self.selection = selection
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
