import SwiftUI
import UIKit

enum UserViewTab: Hashable, CaseIterable {
    case videos, collections

    var title: LocalizedStringResource {
        switch self {
        case .videos: .videos
        case .collections: .userCollections
        }
    }
}

/// Pure scroll geometry and per-tab position rules for the user profile header,
/// floating tab picker, and navigation bar transitions.
struct UserProfileScrollLayout: Equatable {
    var activeTab: UserViewTab = .videos
    var headerHeight: CGFloat = 0
    var topSafeArea: CGFloat = 0
    var bottomSafeArea: CGFloat = 0
    var pickerHeight: CGFloat = 0
    var containerHeight: CGFloat = 0
    var nameBottomInHeader: CGFloat = 0
    var offset: CGFloat = 0
    private(set) var savedOffsets: [UserViewTab: CGFloat] = [:]

    var bannerHeight: CGFloat {
        max(200, topSafeArea + 96)
    }

    var collapseDistance: CGFloat {
        max(0, headerHeight - topSafeArea)
    }

    var minTabContentHeight: CGFloat {
        max(0, containerHeight - topSafeArea - pickerHeight - bottomSafeArea)
    }

    func headerY(for offset: CGFloat) -> CGFloat {
        min(0, -offset)
    }

    func bannerStretch(for offset: CGFloat) -> CGFloat {
        max(0, -offset)
    }

    func headerFrameHeight(for offset: CGFloat) -> CGFloat {
        headerHeight + bannerStretch(for: offset)
    }

    func pickerY(for offset: CGFloat) -> CGFloat {
        max(topSafeArea, headerHeight - offset)
    }

    func isPickerPinned(for offset: CGFloat) -> Bool {
        collapseDistance > 0 && offset >= collapseDistance - 0.5
    }

    func showsNavigationTitle(for offset: CGFloat) -> Bool {
        nameBottomInHeader > topSafeArea && offset >= nameBottomInHeader - topSafeArea
    }

    func headerFeatherProgress(for offset: CGFloat) -> CGFloat {
        let bannerBottom = bannerHeight - offset
        return min(1, max(0, (topSafeArea + 40 - bannerBottom) / 40))
    }

    mutating func recordOffset(_ offset: CGFloat, for tab: UserViewTab) {
        guard tab == activeTab else { return }
        self.offset = offset
        savedOffsets[tab] = max(0, offset)
        if !isPickerPinned(for: offset) {
            for other in UserViewTab.allCases where other != tab {
                savedOffsets.removeValue(forKey: other)
            }
        }
    }

    func targetOffset(for incomingTab: UserViewTab, maxOffset: CGFloat? = nil) -> CGFloat {
        let rawTarget: CGFloat
        if isPickerPinned(for: offset) {
            rawTarget = max(collapseDistance, savedOffsets[incomingTab] ?? 0)
        } else {
            rawTarget = max(0, offset)
        }
        if let maxOffset {
            return min(rawTarget, max(0, maxOffset))
        }
        return rawTarget
    }

    mutating func activate(_ tab: UserViewTab, offset: CGFloat) {
        if tab != activeTab, isPickerPinned(for: self.offset) {
            savedOffsets[activeTab] = max(0, self.offset)
        }
        activeTab = tab
        self.offset = offset
        savedOffsets[tab] = max(0, offset)
        if !isPickerPinned(for: offset) {
            for other in UserViewTab.allCases where other != tab {
                savedOffsets.removeValue(forKey: other)
            }
        }
    }
}

/// Narrow observable scroll metrics so pull-down stretching and bar updates only
/// invalidate the small views that read each property.
@MainActor @Observable
final class UserProfileScrollMetrics {
    var collapseDistance: CGFloat = 0
    var minTabContentHeight: CGFloat = 0
    var pickerHeight: CGFloat = 0
    var bannerHeight: CGFloat = 200
    var bannerStretch: CGFloat = 0
    var showsNavigationTitle = false
}

typealias UserProfileHeaderBuilder<Header: View> = (
    _ metrics: UserProfileScrollMetrics,
    _ onNameBottomChange: @escaping (CGFloat) -> Void
) -> Header

/// Coordinates a per-tab native ScrollView pager with a synchronously positioned
/// floating header and Liquid Glass pinned tab picker.
struct UserProfilePages<Header: View>: View {
    let viewModel: UserProfileViewModel
    let animationNamespace: Namespace.ID
    let onShowsNavigationTitleChange: (Bool) -> Void
    @ViewBuilder let header: UserProfileHeaderBuilder<Header>
    let refresh: () async -> Void

    @State private var selection: UserViewTab = .videos
    @State private var metrics = UserProfileScrollMetrics()

    var body: some View {
        UserProfileContainerRepresentable(
            viewModel: viewModel,
            animationNamespace: animationNamespace,
            metrics: metrics,
            selection: $selection,
            header: header,
            refresh: refresh
        )
        .ignoresSafeArea(.container, edges: [.top, .bottom])
        .onChange(of: metrics.showsNavigationTitle, initial: true) { _, shows in
            onShowsNavigationTitleChange(shows)
        }
    }
}

private struct UserProfileContainerRepresentable<Header: View>: UIViewControllerRepresentable {
    let viewModel: UserProfileViewModel
    let animationNamespace: Namespace.ID
    let metrics: UserProfileScrollMetrics
    @Binding var selection: UserViewTab
    let header: UserProfileHeaderBuilder<Header>
    let refresh: () async -> Void

    @Environment(AppServices.self) private var services
    @Environment(\.openVideo) private var openVideo
    @Environment(\.isInsideVideoPlayer) private var isInsideVideoPlayer
    @Environment(\.locale) private var locale
    @Environment(\.presentLogin) private var presentLogin
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection

    func makeUIViewController(context: Context) -> UserProfileContainerController<Header> {
        UserProfileContainerController(
            selection: $selection,
            metrics: metrics,
            environment: makeEnvironment(),
            viewModel: viewModel,
            animationNamespace: animationNamespace,
            headerBuilder: header,
            onRefresh: refresh
        )
    }

    func updateUIViewController(_ controller: UserProfileContainerController<Header>, context: Context) {
        controller.selection = $selection
        controller.onRefresh = refresh
        controller.animateTransitions = !reduceMotion && !context.transaction.disablesAnimations
        controller.rightToLeft = layoutDirection == .rightToLeft
        controller.update(
            environment: makeEnvironment(),
            viewModel: viewModel,
            animationNamespace: animationNamespace,
            headerBuilder: header
        )
        controller.showTab(selection)
    }

    static func dismantleUIViewController(
        _ controller: UserProfileContainerController<Header>,
        coordinator: ()
    ) {
        controller.tearDown()
    }

    private func makeEnvironment() -> UserProfileHostEnvironment {
        UserProfileHostEnvironment(
            services: services,
            openVideo: openVideo,
            isInsideVideoPlayer: isInsideVideoPlayer,
            locale: locale,
            presentLogin: presentLogin
        )
    }
}

private struct UserProfileHostEnvironment: Equatable {
    let services: AppServices
    let openVideo: OpenVideoAction
    let isInsideVideoPlayer: Bool
    let locale: Locale
    let presentLogin: PresentLoginAction

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.services === rhs.services
            && lhs.openVideo == rhs.openVideo
            && lhs.isInsideVideoPlayer == rhs.isInsideVideoPlayer
            && lhs.locale == rhs.locale
            && lhs.presentLogin == rhs.presentLogin
    }
}

private struct HeaderRootView<Header: View>: View {
    let content: Header
    let environment: UserProfileHostEnvironment
    let onHeightChange: (CGFloat) -> Void

    var body: some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeightChange($0) }
            .environment(environment.services)
            .environment(\.openVideo, environment.openVideo)
            .environment(\.isInsideVideoPlayer, environment.isInsideVideoPlayer)
            .environment(\.locale, environment.locale)
            .environment(\.presentLogin, environment.presentLogin)
    }
}

private struct PickerRootView: View {
    @Binding var selection: UserViewTab
    let locale: Locale
    let onHeightChange: (CGFloat) -> Void

    var body: some View {
        PagePicker(title: .userTabPicker, tabs: UserViewTab.allCases, selection: $selection) { $0.title }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeightChange($0) }
            .environment(\.locale, locale)
    }
}

private struct TabPageRootView: View {
    let tab: UserViewTab
    let viewModel: UserProfileViewModel
    let animationNamespace: Namespace.ID
    let metrics: UserProfileScrollMetrics
    let environment: UserProfileHostEnvironment
    let onRefresh: () async -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Color.clear
                    .frame(height: metrics.collapseDistance)
                    .allowsHitTesting(false)

                tabContent
                    .frame(minHeight: metrics.minTabContentHeight, alignment: .top)
            }
        }
        .scrollBounceBehavior(.always, axes: .vertical)
        .safeAreaBar(edge: .top, spacing: 0) {
            Color.clear
                .frame(height: metrics.pickerHeight)
                .allowsHitTesting(false)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .refreshable { await onRefresh() }
        .environment(environment.services)
        .environment(\.openVideo, environment.openVideo)
        .environment(\.isInsideVideoPlayer, environment.isInsideVideoPlayer)
        .environment(\.locale, environment.locale)
        .environment(\.presentLogin, environment.presentLogin)
    }

    @ViewBuilder
    private var tabContent: some View {
        switch tab {
        case .videos:
            switch viewModel.videosState {
            case .idle, .loading(previous: nil):
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 160)
            case .success(let videos), .loading(previous: .some(let videos)):
                VideoListView(
                    videos: videos.map { VideoCardItem($0, includeUploader: false) },
                    animationNamespace: animationNamespace,
                    isEmbedded: true
                )
            case .empty:
                ContentUnavailableView(.userNoVideos, systemImage: "play.rectangle.on.rectangle")
                    .frame(minHeight: 240)
            case .error(let message):
                ErrorView(errorMessage: message)
                    .frame(minHeight: 240)
            }
        case .collections:
            ContentUnavailableView(.featureNotAvailableYet, systemImage: "star")
                .frame(minHeight: 240)
        }
    }
}

/// Passes touches below the floating SwiftUI header straight through to the
/// underlying page controller and applies a top feather mask behind the navbar.
private final class PassThroughHeaderView: UIView {
    weak var headerView: UIView?
    private let maskLayer = CAGradientLayer()

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let headerView, !headerView.isHidden else { return nil }
        let localPoint = convert(point, to: headerView)
        guard headerView.bounds.contains(localPoint) else { return nil }
        return headerView.hitTest(localPoint, with: event)
    }

    func updateFeatherMask(progress: CGFloat, topSafeArea: CGFloat) {
        if progress <= 0.001 || topSafeArea <= 0 || bounds.height <= 0 {
            if layer.mask != nil {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.mask = nil
                CATransaction.commit()
            }
            return
        }

        let fadeEnd = min(1.0, Double(topSafeArea / max(1, bounds.height)))
        let clampedProgress = Double(min(1, max(0, progress)))
        let topAlpha = max(0.0, 1.0 - clampedProgress)
        let midAlpha = max(0.25, 1.0 - clampedProgress * 0.75)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        maskLayer.frame = bounds
        maskLayer.colors = [
            UIColor.black.withAlphaComponent(topAlpha).cgColor,
            UIColor.black.withAlphaComponent(midAlpha).cgColor,
            UIColor.black.cgColor,
            UIColor.black.cgColor,
        ]
        maskLayer.locations = [
            0,
            NSNumber(value: fadeEnd * 0.65),
            NSNumber(value: fadeEnd),
            1,
        ]
        if layer.mask !== maskLayer {
            layer.mask = maskLayer
        }
        CATransaction.commit()
    }
}

private final class TabHostController: UIHostingController<TabPageRootView> {
    let pageTab: UserViewTab
    var onScrollViewAvailable: ((UserViewTab, UIScrollView) -> Void)?
    private weak var reportedScrollView: UIScrollView?

    init(tab: UserViewTab, rootView: TabPageRootView) {
        self.pageTab = tab
        super.init(rootView: rootView)
        safeAreaRegions = .container
        view.backgroundColor = .clear
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        reportScrollViewIfNeeded()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        reportScrollViewIfNeeded()
    }

    func resolveScrollView() -> UIScrollView? {
        guard let view = viewIfLoaded else { return nil }
        return contentScrollView(for: .top) ?? firstScrollView(in: view)
    }

    private func reportScrollViewIfNeeded() {
        guard let scrollView = resolveScrollView() else { return }
        if reportedScrollView !== scrollView {
            reportedScrollView = scrollView
            onScrollViewAvailable?(pageTab, scrollView)
        }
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

private final class UserProfileContainerController<Header: View>: UIViewController,
    UIPageViewControllerDataSource, UIPageViewControllerDelegate
{
    var selection: Binding<UserViewTab>
    let metrics: UserProfileScrollMetrics
    var onRefresh: () async -> Void
    var animateTransitions = false
    var rightToLeft = false

    private var environment: UserProfileHostEnvironment
    private var viewModel: UserProfileViewModel
    private var animationNamespace: Namespace.ID
    private var headerBuilder: UserProfileHeaderBuilder<Header>

    private let pageViewController = UIPageViewController(
        transitionStyle: .scroll,
        navigationOrientation: .horizontal
    )
    private let leadingBackCoordinator = PagerLeadingBackCoordinator()
    private let headerContainerView = PassThroughHeaderView()
    private var headerHost: UIHostingController<HeaderRootView<Header>>!
    private var pickerHost: UIHostingController<PickerRootView>!
    private let pickerEdge = UIScrollEdgeElementContainerInteraction()
    private let refreshIndicator = UIActivityIndicatorView(style: .medium)

    private var hosts: [UserViewTab: TabHostController] = [:]
    private weak var attachedScrollView: UIScrollView?
    private var offsetObservation: NSKeyValueObservation?
    private var insetObservation: NSKeyValueObservation?
    private var restingTopInset: CGFloat = 0
    private var hasInitialRestingInset = false
    private var isSyncingOffset = false
    private var isTransitioning = false
    private var isTornDown = false
    private var layout = UserProfileScrollLayout()

    init(
        selection: Binding<UserViewTab>,
        metrics: UserProfileScrollMetrics,
        environment: UserProfileHostEnvironment,
        viewModel: UserProfileViewModel,
        animationNamespace: Namespace.ID,
        headerBuilder: @escaping UserProfileHeaderBuilder<Header>,
        onRefresh: @escaping () async -> Void
    ) {
        self.selection = selection
        self.metrics = metrics
        self.environment = environment
        self.viewModel = viewModel
        self.animationNamespace = animationNamespace
        self.headerBuilder = headerBuilder
        self.onRefresh = onRefresh
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    isolated deinit {
        detachActiveScrollView()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        pageViewController.dataSource = self
        pageViewController.delegate = self
        addChild(pageViewController)
        pageViewController.view.frame = view.bounds
        pageViewController.view.backgroundColor = .clear
        view.addSubview(pageViewController.view)
        pageViewController.didMove(toParent: self)
        leadingBackCoordinator.attachNavigationPop(
            to: pageViewController,
            isAtLeadingEdge: { [weak self] in
                guard let self else { return false }
                return !self.isTransitioning && self.currentVisibleTab() == UserViewTab.allCases.first
            },
            isRightToLeft: { [weak self] in self?.rightToLeft ?? false }
        )

        headerContainerView.frame = view.bounds
        headerContainerView.backgroundColor = .clear
        view.addSubview(headerContainerView)

        headerHost = UIHostingController(rootView: makeHeaderRootView())
        headerHost.safeAreaRegions = []
        headerHost.view.backgroundColor = .clear
        headerHost.view.clipsToBounds = false
        addChild(headerHost)
        headerContainerView.addSubview(headerHost.view)
        headerContainerView.headerView = headerHost.view
        headerHost.didMove(toParent: self)

        pickerHost = UIHostingController(rootView: makePickerRootView())
        pickerHost.safeAreaRegions = []
        pickerHost.view.backgroundColor = .clear
        pickerEdge.edge = .top
        pickerHost.view.addInteraction(pickerEdge)
        addChild(pickerHost)
        view.addSubview(pickerHost.view)
        pickerHost.didMove(toParent: self)

        refreshIndicator.hidesWhenStopped = false
        refreshIndicator.alpha = 0
        refreshIndicator.isUserInteractionEnabled = false
        refreshIndicator.sizeToFit()
        view.addSubview(refreshIndicator)

        view.accessibilityElements = [
            headerContainerView,
            pickerHost.view as Any,
            pageViewController.view as Any,
        ]

        rebuildTabHosts()
        showTab(selection.wrappedValue)
    }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        leadingBackCoordinator.syncNavigationEdgePop(for: pageViewController)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        leadingBackCoordinator.syncNavigationEdgePop(for: pageViewController)
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        syncContainerDimensions()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        pageViewController.view.frame = view.bounds
        headerContainerView.frame = view.bounds
        syncContainerDimensions()
        layoutFloatingViews()
    }

    func update(
        environment: UserProfileHostEnvironment,
        viewModel: UserProfileViewModel,
        animationNamespace: Namespace.ID,
        headerBuilder: @escaping UserProfileHeaderBuilder<Header>
    ) {
        let tabsNeedRebuild = self.environment != environment
            || self.viewModel !== viewModel
        self.environment = environment
        self.viewModel = viewModel
        self.animationNamespace = animationNamespace
        self.headerBuilder = headerBuilder

        guard isViewLoaded else { return }
        headerHost.rootView = makeHeaderRootView()
        pickerHost.rootView = makePickerRootView()
        if tabsNeedRebuild {
            rebuildTabHosts()
        }
    }

    func tearDown() {
        guard !isTornDown else { return }
        isTornDown = true
        leadingBackCoordinator.detach()
        detachActiveScrollView()
        pickerEdge.scrollView = nil
        pageViewController.dataSource = nil
        pageViewController.delegate = nil
        hosts.removeAll()
    }

    // MARK: - Child Root Builders

    private func makeHeaderRootView() -> HeaderRootView<Header> {
        let content = headerBuilder(metrics) { [weak self] bottom in
            self?.updateNameBottom(bottom)
        }
        return HeaderRootView(
            content: content,
            environment: environment
        ) { [weak self] height in
            self?.updateHeaderHeight(height)
        }
    }

    private func makePickerRootView() -> PickerRootView {
        PickerRootView(
            selection: selection,
            locale: environment.locale
        ) { [weak self] height in
            self?.updatePickerHeight(height)
        }
    }

    private func makeTabRootView(for tab: UserViewTab) -> TabPageRootView {
        TabPageRootView(
            tab: tab,
            viewModel: viewModel,
            animationNamespace: animationNamespace,
            metrics: metrics,
            environment: environment
        ) { [weak self] in
            await self?.onRefresh()
        }
    }

    private func rebuildTabHosts() {
        for tab in UserViewTab.allCases {
            let root = makeTabRootView(for: tab)
            if let existing = hosts[tab] {
                existing.rootView = root
            } else {
                let host = TabHostController(tab: tab, rootView: root)
                host.onScrollViewAvailable = { [weak self] hostTab, scrollView in
                    self?.handleScrollViewAvailable(tab: hostTab, scrollView: scrollView)
                }
                hosts[tab] = host
            }
        }
    }

    // MARK: - Geometry & Metrics Sync

    private func syncContainerDimensions() {
        let top = view.safeAreaInsets.top
        let bottom = view.safeAreaInsets.bottom
        let containerHeight = view.bounds.height
        let width = view.bounds.width
        guard width > 0 else { return }

        let measuredHeader = headerHost.sizeThatFits(
            in: CGSize(width: width, height: .greatestFiniteMagnitude)
        ).height
        let measuredPicker = pickerHost.sizeThatFits(
            in: CGSize(width: width, height: .greatestFiniteMagnitude)
        ).height

        let wasPinned = layout.isPickerPinned(for: layout.offset)
        let oldCollapse = layout.collapseDistance

        layout.topSafeArea = top
        layout.bottomSafeArea = bottom
        layout.containerHeight = containerHeight
        let restingHeader = max(0, measuredHeader - metrics.bannerStretch)
        if restingHeader > 0, metrics.bannerStretch == 0 {
            layout.headerHeight = restingHeader
        }
        if measuredPicker > 0 { layout.pickerHeight = measuredPicker }

        applyLayoutChanges(oldCollapse: oldCollapse, wasPinned: wasPinned)
    }

    private func updateHeaderHeight(_ height: CGFloat) {
        guard metrics.bannerStretch == 0, height > 0, abs(layout.headerHeight - height) > 0.5 else { return }
        let wasPinned = layout.isPickerPinned(for: layout.offset)
        let oldCollapse = layout.collapseDistance
        layout.headerHeight = height
        applyLayoutChanges(oldCollapse: oldCollapse, wasPinned: wasPinned)
        layoutFloatingViews()
    }

    private func updatePickerHeight(_ height: CGFloat) {
        guard height > 0, abs(layout.pickerHeight - height) > 0.5 else { return }
        let wasPinned = layout.isPickerPinned(for: layout.offset)
        let oldCollapse = layout.collapseDistance
        layout.pickerHeight = height
        applyLayoutChanges(oldCollapse: oldCollapse, wasPinned: wasPinned)
        layoutFloatingViews()
    }

    private func updateNameBottom(_ bottom: CGFloat) {
        guard metrics.bannerStretch == 0, abs(layout.nameBottomInHeader - bottom) > 0.5 else { return }
        layout.nameBottomInHeader = bottom
        let showsTitle = layout.showsNavigationTitle(for: layout.offset)
        if metrics.showsNavigationTitle != showsTitle {
            metrics.showsNavigationTitle = showsTitle
        }
    }

    private func applyLayoutChanges(oldCollapse: CGFloat, wasPinned: Bool) {
        if metrics.bannerHeight != layout.bannerHeight {
            metrics.bannerHeight = layout.bannerHeight
        }
        if metrics.pickerHeight != layout.pickerHeight {
            metrics.pickerHeight = layout.pickerHeight
        }
        if metrics.collapseDistance != layout.collapseDistance {
            metrics.collapseDistance = layout.collapseDistance
        }
        if metrics.minTabContentHeight != layout.minTabContentHeight {
            metrics.minTabContentHeight = layout.minTabContentHeight
        }
        let showsTitle = layout.showsNavigationTitle(for: layout.offset)
        if metrics.showsNavigationTitle != showsTitle {
            metrics.showsNavigationTitle = showsTitle
        }

        if wasPinned, let scrollView = attachedScrollView {
            let delta = layout.collapseDistance - oldCollapse
            if abs(delta) > 0.5 {
                isSyncingOffset = true
                scrollView.contentOffset.y += delta
                isSyncingOffset = false
                let newOffset = scrollView.contentOffset.y + restingTopInset
                layout.recordOffset(newOffset, for: layout.activeTab)
            }
        }
    }

    private func layoutFloatingViews() {
        let width = view.bounds.width
        guard width > 0 else { return }
        let offset = layout.offset
        let headerHeight = max(1, layout.headerFrameHeight(for: offset))
        let pickerHeight = max(1, layout.pickerHeight)

        headerHost.view.frame = CGRect(
            x: 0,
            y: layout.headerY(for: offset),
            width: width,
            height: headerHeight
        )
        let headerOffScreen = layout.headerHeight > 0 && offset >= layout.headerHeight
        headerHost.view.isHidden = headerOffScreen
        headerHost.view.accessibilityElementsHidden = headerOffScreen

        pickerHost.view.frame = CGRect(
            x: 0,
            y: layout.pickerY(for: offset),
            width: width,
            height: pickerHeight
        )

        refreshIndicator.sizeToFit()
        refreshIndicator.center = CGPoint(
            x: view.bounds.midX,
            y: layout.topSafeArea + 12 + refreshIndicator.bounds.height / 2
        )

        headerContainerView.updateFeatherMask(
            progress: layout.headerFeatherProgress(for: offset),
            topSafeArea: layout.topSafeArea
        )
    }

    // MARK: - Scroll View Attachment & Observation

    private func handleScrollViewAvailable(tab: UserViewTab, scrollView: UIScrollView) {
        scrollView.scrollsToTop = (tab == layout.activeTab)
        guard tab == layout.activeTab, attachedScrollView !== scrollView, !isTransitioning else { return }
        attachActiveScrollView(scrollView)
        applyScrollLayout(for: scrollView)
    }

    private func attachActiveScrollView(_ scrollView: UIScrollView) {
        if let previous = attachedScrollView, previous !== scrollView {
            restorePanGesture(for: previous)
            previous.scrollsToTop = false
        }
        offsetObservation?.invalidate()
        insetObservation?.invalidate()
        offsetObservation = nil
        insetObservation = nil

        attachedScrollView = scrollView
        for (tab, host) in hosts {
            host.resolveScrollView()?.scrollsToTop = (tab == layout.activeTab)
        }
        scrollView.scrollsToTop = true
        setContentScrollView(scrollView, for: .all)

        if scrollView.panGestureRecognizer.view !== view {
            view.addGestureRecognizer(scrollView.panGestureRecognizer)
        }

        if scrollView.refreshControl?.isRefreshing != true {
            let detectedInset = scrollView.adjustedContentInset.top
            if detectedInset > 0 {
                restingTopInset = detectedInset
                hasInitialRestingInset = true
            } else {
                restingTopInset = layout.topSafeArea + layout.pickerHeight
                hasInitialRestingInset = false
            }
        }

        offsetObservation = scrollView.observe(\.contentOffset, options: [.new]) { [weak self] scrollView, _ in
            MainActor.assumeIsolated {
                self?.handleContentOffsetChange(scrollView)
            }
        }
        insetObservation = scrollView.observe(\.adjustedContentInset, options: [.new]) { [weak self] scrollView, _ in
            MainActor.assumeIsolated {
                self?.handleAdjustedInsetChange(scrollView)
            }
        }
    }

    private func detachActiveScrollView() {
        offsetObservation?.invalidate()
        insetObservation?.invalidate()
        offsetObservation = nil
        insetObservation = nil
        if let scrollView = attachedScrollView {
            restorePanGesture(for: scrollView)
            scrollView.scrollsToTop = false
        }
        attachedScrollView = nil
    }

    private func restorePanGesture(for scrollView: UIScrollView) {
        if scrollView.panGestureRecognizer.view !== scrollView {
            scrollView.addGestureRecognizer(scrollView.panGestureRecognizer)
        }
    }

    private func handleContentOffsetChange(_ scrollView: UIScrollView) {
        guard scrollView === attachedScrollView, !isSyncingOffset, !isTransitioning else { return }
        applyScrollLayout(for: scrollView)
    }

    private func handleAdjustedInsetChange(_ scrollView: UIScrollView) {
        guard scrollView === attachedScrollView, !isSyncingOffset else { return }
        guard scrollView.refreshControl?.isRefreshing != true else { return }
        let newInset = scrollView.adjustedContentInset.top
        guard newInset > 0 else { return }

        if !hasInitialRestingInset {
            hasInitialRestingInset = true
            restingTopInset = newInset
            if !scrollView.isTracking && !scrollView.isDragging && !scrollView.isDecelerating,
                abs(scrollView.contentOffset.y) < 0.5
            {
                isSyncingOffset = true
                scrollView.contentOffset.y = -newInset
                isSyncingOffset = false
            }
        } else if abs(newInset - restingTopInset) > 0.5 {
            let delta = newInset - restingTopInset
            restingTopInset = newInset
            if !scrollView.isTracking && !scrollView.isDragging && !scrollView.isDecelerating {
                isSyncingOffset = true
                if layout.offset <= 0.5 {
                    scrollView.contentOffset.y = -newInset
                } else {
                    scrollView.contentOffset.y -= delta
                }
                isSyncingOffset = false
            }
        }

        if !isTransitioning {
            applyScrollLayout(for: scrollView)
        }
    }

    private func applyScrollLayout(for scrollView: UIScrollView) {
        let offset = scrollView.contentOffset.y + restingTopInset
        layout.recordOffset(offset, for: layout.activeTab)

        let stretch = layout.bannerStretch(for: offset)
        if metrics.bannerStretch != stretch {
            metrics.bannerStretch = stretch
        }
        let showsTitle = layout.showsNavigationTitle(for: offset)
        if metrics.showsNavigationTitle != showsTitle {
            metrics.showsNavigationTitle = showsTitle
        }

        layoutFloatingViews()

        let pinned = layout.isPickerPinned(for: offset)
        pickerEdge.scrollView = pinned ? scrollView : nil
        scrollView.topEdgeEffect.style = .soft
        scrollView.topEdgeEffect.isHidden = !pinned

        scrollView.refreshControl?.alpha = 0
        let isRefreshing = scrollView.refreshControl?.isRefreshing == true
        let overscroll = max(0, -offset)
        if isRefreshing {
            refreshIndicator.alpha = 1
            if !refreshIndicator.isAnimating {
                refreshIndicator.startAnimating()
            }
        } else if overscroll > 16 {
            refreshIndicator.alpha = min(1, (overscroll - 16) / 40)
            if !refreshIndicator.isAnimating {
                refreshIndicator.startAnimating()
            }
        } else {
            refreshIndicator.alpha = 0
            if refreshIndicator.isAnimating {
                refreshIndicator.stopAnimating()
            }
        }
    }

    // MARK: - Paging & Tab Switching

    func showTab(_ target: UserViewTab) {
        guard !isTornDown, !isTransitioning, let host = hosts[target],
            let targetIndex = UserViewTab.allCases.firstIndex(of: target)
        else { return }
        let currentIndex = UserViewTab.allCases.firstIndex { hosts[$0] === pageViewController.viewControllers?.first }
        guard currentIndex != targetIndex else {
            if let scrollView = host.resolveScrollView(), attachedScrollView !== scrollView {
                layout.activate(target, offset: currentOffset(in: scrollView))
                attachActiveScrollView(scrollView)
                applyScrollLayout(for: scrollView)
            }
            return
        }

        if let currentScroll = attachedScrollView {
            currentScroll.setContentOffset(currentScroll.contentOffset, animated: false)
        }
        syncTabScrollPosition(target)

        let forward = (targetIndex > (currentIndex ?? -1)) != rightToLeft
        let animated = currentIndex != nil && animateTransitions && view.window != nil
        isTransitioning = currentIndex != nil

        pageViewController.setViewControllers(
            [host],
            direction: forward ? .forward : .reverse,
            animated: animated
        ) { [weak self] _ in
            guard currentIndex != nil else { return }
            Task { @MainActor [weak self] in
                guard let self, !self.isTornDown else { return }
                self.finishTransition(expectedTab: target)
            }
        }

        if currentIndex == nil {
            finishTransition(expectedTab: target)
        }
    }

    private func finishTransition(expectedTab: UserViewTab) {
        isTransitioning = false
        guard let settledTab = currentVisibleTab() else { return }
        if let scrollView = hosts[settledTab]?.resolveScrollView() {
            let offset = currentOffset(in: scrollView)
            layout.activate(settledTab, offset: offset)
            attachActiveScrollView(scrollView)
            applyScrollLayout(for: scrollView)
        } else {
            layout.activate(settledTab, offset: layout.offset)
        }
        if selection.wrappedValue != settledTab, settledTab == expectedTab {
            selection.wrappedValue = settledTab
        }
        if selection.wrappedValue != settledTab {
            showTab(selection.wrappedValue)
        }
    }

    private func currentVisibleTab() -> UserViewTab? {
        guard let currentController = pageViewController.viewControllers?.first else { return nil }
        return UserViewTab.allCases.first { hosts[$0] === currentController }
    }

    private func syncTabScrollPosition(_ tab: UserViewTab) {
        guard let host = hosts[tab] else { return }
        let targetBounds = pageViewController.view.bounds
        if !targetBounds.isEmpty, host.view.frame.size != targetBounds.size {
            host.view.frame = targetBounds
        }
        host.view.layoutIfNeeded()
        guard let scrollView = host.resolveScrollView() else { return }

        let tabInset = resolvedRestingTopInset(for: scrollView)
        let maxOffset: CGFloat?
        if scrollView.bounds.height > 0, scrollView.contentSize.height > 0 {
            let visibleHeight = max(0, scrollView.bounds.height - tabInset - scrollView.adjustedContentInset.bottom)
            maxOffset = max(0, scrollView.contentSize.height - visibleHeight)
        } else {
            maxOffset = nil
        }

        let targetOffset = layout.targetOffset(for: tab, maxOffset: maxOffset)
        let desiredY = targetOffset - tabInset
        if abs(scrollView.contentOffset.y - desiredY) > 0.5 {
            scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: desiredY), animated: false)
        }
    }

    private func resolvedRestingTopInset(for scrollView: UIScrollView) -> CGFloat {
        if scrollView.refreshControl?.isRefreshing != true, scrollView.adjustedContentInset.top > 0 {
            return scrollView.adjustedContentInset.top
        }
        return layout.topSafeArea + layout.pickerHeight
    }

    private func currentOffset(in scrollView: UIScrollView) -> CGFloat {
        scrollView.contentOffset.y + resolvedRestingTopInset(for: scrollView)
    }

    // MARK: - UIPageViewControllerDataSource & Delegate

    func pageViewController(
        _ pageViewController: UIPageViewController,
        viewControllerBefore viewController: UIViewController
    ) -> UIViewController? {
        neighbor(of: viewController, step: rightToLeft ? 1 : -1)
    }

    func pageViewController(
        _ pageViewController: UIPageViewController,
        viewControllerAfter viewController: UIViewController
    ) -> UIViewController? {
        neighbor(of: viewController, step: rightToLeft ? -1 : 1)
    }

    private func neighbor(of controller: UIViewController, step: Int) -> UIViewController? {
        let tabs = UserViewTab.allCases
        guard let index = tabs.firstIndex(where: { hosts[$0] === controller }),
            tabs.indices.contains(index + step)
        else { return nil }
        let target = tabs[index + step]
        syncTabScrollPosition(target)
        return hosts[target]
    }

    func pageViewController(
        _ pageViewController: UIPageViewController,
        willTransitionTo pendingViewControllers: [UIViewController]
    ) {
        if let currentScroll = attachedScrollView {
            currentScroll.setContentOffset(currentScroll.contentOffset, animated: false)
        }
        isTransitioning = true
        for pending in pendingViewControllers {
            if let tab = UserViewTab.allCases.first(where: { hosts[$0] === pending }) {
                syncTabScrollPosition(tab)
            }
        }
    }

    func pageViewController(
        _ pageViewController: UIPageViewController,
        didFinishAnimating finished: Bool,
        previousViewControllers: [UIViewController],
        transitionCompleted completed: Bool
    ) {
        isTransitioning = false
        guard let settledTab = currentVisibleTab() else { return }

        if let scrollView = hosts[settledTab]?.resolveScrollView() {
            let offset = currentOffset(in: scrollView)
            if completed {
                layout.activate(settledTab, offset: offset)
            }
            attachActiveScrollView(scrollView)
            applyScrollLayout(for: scrollView)
        }

        guard completed else { return }
        if selection.wrappedValue != settledTab {
            selection.wrappedValue = settledTab
        }
    }
}
