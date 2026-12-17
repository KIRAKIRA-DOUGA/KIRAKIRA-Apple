import AVFoundation
import UIKit

/// Keep the AVPlayerLayer at a stable resolution. Only its containing view's
/// transform changes while dragging, pinching and springing between sizes.
final class MiniPlayerPanel: UIView {
    private struct PageCollapse {
        let backdrop: UIView
        let pageBounds: CGRect
        let videoRect: CGRect
    }

    private let shadow = UIView()
    private let content = UIView()
    private let canvas = UIView()
    private var pageCollapse: PageCollapse?
    var isCollapsing: Bool { pageCollapse != nil }
    private let buffering = UIActivityIndicatorView(style: .medium)
    private let controls = UIView()
    private let closeButton = MiniPlayerButton("xmark", label: .close)
    private let expandButton = MiniPlayerButton("pip.exit", label: .playbackMiniExpand)
    private let backwardIcon = SkipGlyph(forward: false)
    private let forwardIcon = SkipGlyph(forward: true)
    private let playPauseIcon = PlayPauseGlyph()
    private lazy var backward = MiniPlayerButton(glyph: backwardIcon, label: .videoPlaybackSkipBackward)
    private lazy var forward = MiniPlayerButton(glyph: forwardIcon, label: .videoPlaybackSkipForward)
    private lazy var playPause = MiniPlayerButton(glyph: playPauseIcon, label: .videoPlaybackPlay)
    private let timeline = MiniPlayerTimeline()
    private weak var playback: PictureInPictureCoordinator.Playback?
    private var model: VideoPlaybackModel? {
        guard let playback, playback.current else { return nil }
        return playback.model
    }
    private var playing = false
    var isTucked = false {
        didSet {
            guard isTucked != oldValue else { return }
            accessibilityElementsHidden = isTucked
            setNeedsUpdateProperties()
        }
    }
    var expand: (() -> Void)?
    var close: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        overrideUserInterfaceStyle = .dark
        // A solid silhouette keeps live video out of the shadow calculation.
        layer.cornerCurve = .continuous
        shadow.isUserInteractionEnabled = false
        shadow.backgroundColor = .black
        shadow.layer.cornerCurve = .continuous
        shadow.layer.shadowColor = UIColor.black.cgColor
        shadow.layer.shadowOffset = CGSize(width: 0, height: 5)
        shadow.layer.shadowRadius = 12
        shadow.layer.shadowOpacity = 0.22
        addSubview(shadow)
        content.backgroundColor = .black
        content.clipsToBounds = true
        content.layer.cornerCurve = .continuous
        content.layer.borderColor = UIColor.white.withAlphaComponent(0.16).cgColor
        addSubview(content)
        canvas.isUserInteractionEnabled = false
        content.addSubview(canvas)
        buffering.isUserInteractionEnabled = false
        content.addSubview(buffering)
        controls.alpha = 0
        controls.backgroundColor = .black.withAlphaComponent(0.35)
        controls.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        controls.frame = bounds
        content.addSubview(controls)
        // Mac-style sliders reject thumbless tracks and custom track colors.
        timeline.preferredBehavioralStyle = .pad
        timeline.sliderStyle = .thumbless
        timeline.minimumTrackTintColor = .white
        timeline.maximumTrackTintColor = UIColor.white.withAlphaComponent(0.35)
        timeline.accessibilityLabel = String(localized: .videoPlaybackPosition)
        timeline.addAction(UIAction { [weak self] _ in self?.model?.isScrubbing = true }, for: .touchDown)
        timeline.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.model?.progress = Double(self.timeline.value)
        }, for: .valueChanged)
        timeline.addAction(UIAction { [weak self] _ in self?.model?.isScrubbing = false },
                           for: [.touchUpInside, .touchUpOutside, .touchCancel])
        controls.addSubview(timeline)
        closeButton.addAction(UIAction { [weak self] _ in self?.close?() }, for: .primaryActionTriggered)
        expandButton.addAction(UIAction { [weak self] _ in self?.expand?() }, for: .primaryActionTriggered)
        playPause.addAction(UIAction { [weak self] _ in self?.model?.isPlaying.toggle() }, for: .primaryActionTriggered)
        backward.addAction(UIAction { [weak self] _ in self?.skip(forward: false) }, for: .primaryActionTriggered)
        forward.addAction(UIAction { [weak self] _ in self?.skip(forward: true) }, for: .primaryActionTriggered)
        for button in [closeButton, expandButton, backward, playPause, forward] {
            controls.addSubview(button)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(voiceOverChanged(_:)),
            name: UIAccessibility.voiceOverStatusDidChangeNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func mount(_ video: AVPlayerLayer, size: CGSize) {
        canvas.transform = .identity
        canvas.bounds = CGRect(origin: .zero, size: size)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        canvas.layer.addSublayer(video)
        video.frame = canvas.bounds
        CATransaction.commit()
    }

    func unmount(_ video: AVPlayerLayer) {
        if video.superlayer === canvas.layer { video.removeFromSuperlayer() }
        finishCollapse()
    }

    private func makeBackdrop(pageBounds: CGRect, hostRect: CGRect, snapshot: UIView) -> UIView {
        let backdrop = UIView(frame: CGRect(origin: .zero, size: pageBounds.size))
        backdrop.isUserInteractionEnabled = false
        snapshot.frame = backdrop.bounds
        backdrop.addSubview(snapshot)
        // Cover the player box so inline controls or danmaku in letterbox bars vanish immediately.
        let cover = UIView(frame: hostRect)
        cover.backgroundColor = .black
        backdrop.addSubview(cover)
        content.insertSubview(backdrop, belowSubview: canvas)
        return backdrop
    }

    func beginCollapse(
        pageBounds: CGRect, videoRect: CGRect, hostRect: CGRect,
        snapshot: UIView, startFrame: CGRect, radius: CGFloat
    ) {
        finishCollapse()
        let backdrop = makeBackdrop(pageBounds: pageBounds, hostRect: hostRect, snapshot: snapshot)
        pageCollapse = PageCollapse(backdrop: backdrop, pageBounds: pageBounds, videoRect: videoRect)

        let scale = startFrame.width / pageBounds.width
        center = CGPoint(x: startFrame.midX, y: startFrame.midY)
        bounds.size = startFrame.size
        content.frame = bounds
        content.layer.cornerRadius = radius
        content.layer.borderWidth = 0
        layer.cornerRadius = radius
        shadow.frame = bounds
        shadow.layer.cornerRadius = radius
        shadow.alpha = isTucked ? 0 : min(radius / 24, 1)

        backdrop.bounds = CGRect(origin: .zero, size: pageBounds.size)
        backdrop.center = CGPoint(x: bounds.midX, y: bounds.midY)
        backdrop.transform = CGAffineTransform(scaleX: scale, y: scale)

        canvas.center = CGPoint(
            x: (videoRect.midX - pageBounds.minX) * scale,
            y: (videoRect.midY - pageBounds.minY) * scale
        )
        canvas.transform = CGAffineTransform(scaleX: scale, y: scale)
        buffering.center = canvas.center
    }

    func beginExpand(
        pageBounds: CGRect, videoRect: CGRect, hostRect: CGRect, snapshot: UIView
    ) {
        finishCollapse()
        let backdrop = makeBackdrop(pageBounds: pageBounds, hostRect: hostRect, snapshot: snapshot)
        pageCollapse = PageCollapse(backdrop: backdrop, pageBounds: pageBounds, videoRect: videoRect)

        let scale = bounds.width / videoRect.width
        backdrop.bounds = CGRect(origin: .zero, size: pageBounds.size)
        backdrop.center = CGPoint(
            x: (pageBounds.midX - videoRect.minX) * scale,
            y: (pageBounds.midY - videoRect.minY) * scale
        )
        backdrop.transform = CGAffineTransform(scaleX: scale, y: scale)
    }

    func expandToPage(_ frame: CGRect, radius: CGFloat) {
        guard let collapse = pageCollapse else { return }
        let pageScale = frame.width / collapse.pageBounds.width
        let videoScale = collapse.videoRect.width * pageScale / canvas.bounds.width

        center = CGPoint(x: frame.midX, y: frame.midY)
        bounds.size = frame.size
        content.frame = bounds
        content.layer.cornerRadius = radius
        content.layer.borderWidth = 0
        layer.cornerRadius = radius
        shadow.frame = bounds
        shadow.layer.cornerRadius = radius
        shadow.alpha = 0
        collapse.backdrop.center = CGPoint(x: bounds.midX, y: bounds.midY)
        collapse.backdrop.transform = CGAffineTransform(scaleX: pageScale, y: pageScale)
        canvas.center = CGPoint(
            x: (collapse.videoRect.midX - collapse.pageBounds.minX) * pageScale,
            y: (collapse.videoRect.midY - collapse.pageBounds.minY) * pageScale
        )
        canvas.transform = CGAffineTransform(scaleX: videoScale, y: videoScale)
        buffering.center = canvas.center
    }

    func finishCollapse() {
        pageCollapse?.backdrop.removeFromSuperview()
        pageCollapse = nil
    }

    /// Current live video frame in the enclosing stage's coordinates, even mid-collapse.
    func visibleVideoFrame() -> CGRect {
        let panelFrame = (layer.presentation() ?? layer).frame
        let canvasFrame = (canvas.layer.presentation() ?? canvas.layer).frame
        return CGRect(
            x: panelFrame.minX + canvasFrame.minX,
            y: panelFrame.minY + canvasFrame.minY,
            width: canvasFrame.width,
            height: canvasFrame.height
        )
    }

    func place(_ rect: CGRect, radius: CGFloat) {
        center = CGPoint(x: rect.midX, y: rect.midY)
        resize(to: rect.size, radius: radius)
    }

    func resize(to size: CGSize, radius: CGFloat) {
        bounds.size = size
        content.frame = bounds
        content.layer.cornerRadius = radius
        content.layer.borderWidth = min(radius / 24, 1)
        layer.cornerRadius = radius
        shadow.frame = bounds
        shadow.layer.cornerRadius = radius
        shadow.alpha = isTucked ? 0 : min(radius / 24, 1)
        canvas.center = CGPoint(x: bounds.midX, y: bounds.midY)
        buffering.center = canvas.center
        let scale = size.width / canvas.bounds.width
        canvas.transform = CGAffineTransform(scaleX: scale, y: scale)
        if let collapse = pageCollapse {
            collapse.backdrop.center = CGPoint(
                x: (collapse.pageBounds.midX - collapse.videoRect.minX) * scale,
                y: (collapse.pageBounds.midY - collapse.videoRect.minY) * scale
            )
            collapse.backdrop.transform = CGAffineTransform(scaleX: scale, y: scale)
        }
    }

    func activateControls(for playback: PictureInPictureCoordinator.Playback) {
        self.playback = playback
        playback.model.isScrubbing = false
        playback.model.voiceOverEnabled = UIAccessibility.isVoiceOverRunning
        if playback.model.isPlaying && !playback.model.voiceOverEnabled {
            playback.model.hideControls()
        } else {
            playback.model.showControls()
        }
        setNeedsUpdateProperties()
    }

    func deactivateControls(animated: Bool) {
        endScrubbing()
        playback = nil
        buffering.stopAnimating()
        setControlsVisible(false, animated: animated)
    }

    func isTimelineTouch(_ view: UIView) -> Bool {
        view === timeline || view.isDescendant(of: timeline)
    }

    private func endScrubbing() {
        if timeline.isTracking { timeline.cancelTracking(with: nil) }
        model?.isScrubbing = false
    }

    func toggleControls() {
        model?.toggleControls()
    }

    private func skip(forward: Bool) {
        guard let model, model.canSeek else { return }
        model.skip(by: forward ? 10 : -10)
        (forward ? forwardIcon : backwardIcon).spin()
    }

    func hideControls(animated: Bool = true) {
        endScrubbing()
        model?.hideControls()
        setControlsVisible(false, animated: animated)
    }

    private func setControlsVisible(_ visible: Bool, animated: Bool) {
        guard visible != (controls.alpha > 0) else { return }
        controls.isUserInteractionEnabled = visible
        controls.accessibilityElementsHidden = !visible
        if visible { setNeedsLayout() }
        let scale: CGFloat = visible || UIAccessibility.isReduceMotionEnabled ? 1 : 0.94
        UIView.animate(withDuration: animated ? 0.16 : 0, delay: 0,
                       options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut]) {
            self.controls.alpha = visible ? 1 : 0
            self.playPause.transform = CGAffineTransform(scaleX: scale, y: scale)
        }
    }

    // UIKit tracks the playhead here only while the controls are visible.
    override func updateProperties() {
        super.updateProperties()
        guard !isTucked, let model else {
            buffering.stopAnimating()
            setControlsVisible(false, animated: false)
            return
        }
        if !model.controlsVisible && model.canPlay && model.isPlaying && !model.isAdvancing {
            buffering.startAnimating()
        } else {
            buffering.stopAnimating()
        }
        let wasVisible = controls.alpha > 0
        setControlsVisible(model.controlsVisible, animated: true)
        guard model.controlsVisible else { return }
        if playing != model.isPlaying {
            playing = model.isPlaying
            // Revealing the controls should already show the current symbol.
            playPauseIcon.setPlaying(playing, animated: wasVisible)
            playPause.accessibilityLabel = String(localized: playing ? .videoPlaybackPause : .videoPlaybackPlay)
        }
        playPause.isEnabled = model.canPlay
        if timeline.isEnabled != model.canSeek {
            if !model.canSeek { endScrubbing() }
            timeline.isEnabled = model.canSeek
            setNeedsLayout()
        }
        if model.canSeek {
            if !timeline.isTracking { timeline.value = Float(model.progress) }
            timeline.accessibilityValue = model.elapsedText
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard controls.alpha > 0, !bounds.isEmpty else { return }
        let layout = MiniPlayerControlLayout(size: bounds.size)
        closeButton.place(layout.close, symbolSize: 8.25 * layout.scale)
        expandButton.place(layout.expand, symbolSize: 8.25 * layout.scale)
        playPause.place(layout.play, symbolSize: 20.5 * layout.scale)
        let showSkips = timeline.isEnabled && layout.showsSkips
        backward.isHidden = !showSkips
        forward.isHidden = !showSkips
        if showSkips {
            backward.place(layout.backward, symbolSize: 16 * layout.scale)
            forward.place(layout.forward, symbolSize: 16 * layout.scale)
        }
        timeline.isHidden = !timeline.isEnabled || !layout.showsTimeline
        timeline.frame = layout.timeline
        timeline.trackHeight = 6 * layout.scale
    }

    @objc private func voiceOverChanged(_ notification: Notification) {
        model?.voiceOverEnabled = UIAccessibility.isVoiceOverRunning
    }
}

private final class MiniPlayerButton: UIButton {
    private var symbolSize: CGFloat = 0
    private let glyph: UIView?

    init(_ symbol: String? = nil, glyph: UIView? = nil, label: LocalizedStringResource) {
        self.glyph = glyph
        super.init(frame: .zero)
        var config = UIButton.Configuration.glass()
        config.buttonSize = .small
        if let symbol { config.image = UIImage(systemName: symbol) }
        config.baseForegroundColor = .white
        config.contentInsets = .zero
        config.cornerStyle = .capsule
        configuration = config
        if let glyph { addSubview(glyph) }
        accessibilityLabel = String(localized: label)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isEnabled: Bool {
        didSet { glyph?.alpha = isEnabled ? 1 : 0.4 }
    }

    func place(_ rect: CGRect, symbolSize: CGFloat) {
        bounds.size = rect.size
        center = CGPoint(x: rect.midX, y: rect.midY)
        guard self.symbolSize != symbolSize else { return }
        self.symbolSize = symbolSize
        if let glyph {
            let side = symbolSize * 1.25
            glyph.bounds.size = CGSize(width: side, height: side)
            glyph.center = CGPoint(x: bounds.midX, y: bounds.midY)
        } else {
            configuration?.preferredSymbolConfigurationForImage = .init(pointSize: symbolSize, weight: .semibold)
        }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        hypot(point.x - bounds.midX, point.y - bounds.midY) <= max(22, bounds.width / 2)
    }
}

private final class MiniPlayerTimeline: UISlider {
    var trackHeight: CGFloat = 6 {
        didSet { if oldValue != trackHeight { setNeedsLayout() } }
    }

    override func trackRect(forBounds bounds: CGRect) -> CGRect {
        var rect = super.trackRect(forBounds: bounds)
        rect.origin.y = rect.midY - trackHeight / 2
        rect.size.height = trackHeight
        return rect
    }
}
