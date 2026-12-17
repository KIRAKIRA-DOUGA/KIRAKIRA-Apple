import AVFoundation
import SwiftUI

struct DanmakuOverlay: View {
    enum Source {
        case playback(VideoPlaybackModel)
        case preview(reduceMotion: Bool)
    }

    let items: [DanmakuDTO]
    let source: Source
    @Environment(\.scenePhase) private var phase
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        if settings.danmakuVisible, !items.isEmpty, phase != .background {
            let modes = Set(
                DanmakuPosition.allCases.filter { mode in
                    switch mode {
                    case .rtl: settings.danmakuRTL
                    case .ltr: settings.danmakuLTR
                    case .top: settings.danmakuTop
                    case .bottom: settings.danmakuBottom
                    }
                })
            if !modes.isEmpty {
                let style = DanmakuStyle(
                    scale: settings.danmakuScale, speed: settings.danmakuSpeed, region: settings.danmakuRegion,
                    modes: modes)
                Group {
                    switch source {
                    case .playback(let model):
                        if let item = model.player.currentItem {
                            DanmakuLayerView(
                                items: items, style: style, opacity: settings.danmakuOpacity,
                                item: item, position: model.elapsed)
                        }
                    case .preview(let reduceMotion):
                        DanmakuLayerView(
                            items: items, style: style, opacity: settings.danmakuOpacity,
                            reduceMotion: reduceMotion)
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}

struct DanmakuStyle: Equatable {
    let scale: Double
    let speed: Double
    let region: Int
    let modes: Set<DanmakuPosition>
}

private struct DanmakuLayerView: UIViewRepresentable {
    let items: [DanmakuDTO]
    let style: DanmakuStyle
    let opacity: Double
    var item: AVPlayerItem?
    var position: Double = 0
    var reduceMotion = false

    func makeUIView(context: Context) -> DanmakuRenderView { DanmakuRenderView() }

    func updateUIView(_ view: DanmakuRenderView, context: Context) {
        view.configure(
            items: items, style: style, item: item, position: position,
            reduceMotion: reduceMotion, opacity: opacity)
    }

    static func dismantleUIView(_ view: DanmakuRenderView, coordinator: ()) { view.reset() }
}

/// The main actor only installs and retires layers. AVPlayerItem drives animation time, even during stalls and seeks.
final class DanmakuRenderView: UIView {
    private let viewport = CALayer()
    private var clock = CALayer()
    private var videoSizeObservation: NSKeyValueObservation?
    private var item: AVPlayerItem?
    private var items: [DanmakuDTO] = []
    private var style: DanmakuStyle?
    private var reduceMotion = false
    private var layout: DanmakuLayout?
    private var renderer: DanmakuRenderer?
    private(set) var preparation: Task<Void, Never>?
    private var position: TimeInterval = 0
    private var refreshAt: TimeInterval = 0
    private var layers: [Int: CALayer] = [:]
    private var pool: [CALayer] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        viewport.masksToBounds = true
        // Apply opacity per message, including where scrolling and pinned text cross.
        viewport.allowsGroupOpacity = false
        layer.addSublayer(viewport)
        viewport.addSublayer(clock)
        registerForTraitChanges([UITraitDisplayScale.self]) { (view: DanmakuRenderView, _) in view.setNeedsLayout() }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(
        items: [DanmakuDTO], style: DanmakuStyle, item: AVPlayerItem?, position: Double,
        reduceMotion: Bool, opacity: Double = 1
    ) {
        let alpha = Float(min(1, max(0, opacity)))
        if viewport.opacity != alpha {
            updateLayers { viewport.opacity = alpha }
        }
        let changed =
            self.item !== item || self.items != items || self.style != style || self.reduceMotion != reduceMotion
        let jumped = position < self.position || position - self.position >= DanmakuRenderer.lookahead
        self.position = position
        if changed {
            invalidateSchedule()
            self.items = items
            self.style = style
            self.reduceMotion = reduceMotion
            if self.item !== item {
                self.item = item
                updateLayers {
                    clock.removeFromSuperlayer()
                    clock = item.map { AVSynchronizedLayer(playerItem: $0) } ?? CALayer()
                    viewport.addSublayer(clock)
                }
                videoSizeObservation = item?.observe(\.presentationSize, options: [.new]) { [weak self] _, _ in
                    Task { @MainActor [weak self] in self?.setNeedsLayout() }
                }
            }
            setNeedsLayout()
        } else if jumped || position >= refreshAt {
            updateWindow()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { invalidateSchedule() } else { setNeedsLayout() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard window != nil, let style else { return }
        guard !bounds.isEmpty else {
            invalidateSchedule()
            return
        }
        var rect = bounds
        if let size = item?.presentationSize, size.width > 0, size.height > 0 {
            rect = AVMakeRect(aspectRatio: size, insideRect: bounds)
        }
        let target = DanmakuLayout(
            viewport: rect.size, displayScale: traitCollection.displayScale,
            fontScale: style.scale, speed: style.speed, region: style.region, modes: style.modes, isPreview: item == nil)
        updateLayers {
            viewport.frame = CGRect(origin: rect.origin, size: target.size)
            clock.frame = viewport.bounds
        }
        guard layout != target else { return }
        invalidateSchedule()
        layout = target
        renderer = DanmakuRenderer(items: items, layout: target)
        updateWindow()
    }

    func reset() {
        invalidateSchedule()
        videoSizeObservation = nil
        (clock as? AVSynchronizedLayer)?.playerItem = nil
        item = nil
        items = []
        style = nil
        pool.removeAll()
    }

    // Even removing a child can create an implicit transition on AVSynchronizedLayer.
    // At a paused media time that transition would hide the entire new batch indefinitely.
    private func updateLayers(_ changes: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        changes()
    }

    private func invalidateSchedule() {
        preparation?.cancel()
        preparation = nil
        renderer = nil
        layout = nil
        refreshAt = 0
        updateLayers {
            for layer in layers.values { recycle(layer) }
        }
        layers.removeAll(keepingCapacity: true)
    }

    private func updateWindow() {
        guard let renderer, let layout, position.isFinite, position >= 0 else { return }
        preparation?.cancel()
        // Coalesce ordinary ticks while a batch is being drawn. A seek can still supersede it.
        refreshAt = .infinity
        preparation = Task { [weak self, position] in
            guard let batch = try? await renderer.batch(at: position), !Task.isCancelled,
                let self, self.renderer === renderer
            else { return }
            self.preparation = nil
            self.refreshAt = batch.refreshAt
            self.updateLayers { self.install(batch.sprites, layout: layout) }
            if self.position >= batch.refreshAt { self.updateWindow() }
        }
    }

    private func recycle(_ layer: CALayer) {
        layer.removeFromSuperlayer()
        layer.removeAllAnimations()
        layer.contents = nil
        if pool.count < 48 { pool.append(layer) }
    }

    private func install(_ sprites: [DanmakuSprite], layout: DanmakuLayout) {
        let required = Set(sprites.map(\.flight.index))
        for (index, layer) in layers where !required.contains(index) {
            recycle(layer)
            layers[index] = nil
        }
        for sprite in sprites {
            let flight = sprite.flight
            if let existing = layers[flight.index] {
                // A backward seek may have rebuilt the same flight from a different pre-roll.
                if existing.position.y != flight.top { existing.position.y = flight.top }
                continue
            }
            let layer = pool.popLast() ?? CALayer()
            layer.anchorPoint = .zero
            layer.bounds = CGRect(origin: .zero, size: flight.size)
            layer.contentsScale = layout.displayScale
            layer.contents = sprite.image
            layer.opacity = 1
            // Keep newer messages in front within each group, even after a backward seek.
            layer.zPosition = (flight.mode.moving ? 0 : 1) + CGFloat(flight.index) / CGFloat(items.count)
            layer.position = CGPoint(x: flight.left(at: flight.start, width: layout.size.width), y: flight.top)
            clock.addSublayer(layer)
            layers[flight.index] = layer

            if item == nil && (!flight.mode.moving || reduceMotion) {
                layer.position.x = flight.left(at: flight.start + flight.duration / 2, width: layout.size.width)
                continue
            }
            // Moving text rests offscreen. Fixed text rests transparent. Neither can flash outside its interval.
            let animation: CABasicAnimation
            if flight.mode.moving {
                animation = CABasicAnimation(keyPath: "position.x")
                animation.fromValue = layer.position.x
                animation.toValue = flight.left(at: flight.end, width: layout.size.width)
            } else {
                layer.opacity = 0
                animation = CABasicAnimation(keyPath: "opacity")
                animation.fromValue = 1
                animation.toValue = 1
            }
            animation.duration = flight.duration
            animation.timingFunction = CAMediaTimingFunction(name: .linear)
            animation.isRemovedOnCompletion = false
            if item != nil {
                animation.beginTime = flight.start == 0 ? AVCoreAnimationBeginTimeAtZero : flight.start
            } else {
                animation.beginTime = CACurrentMediaTime() - flight.duration * 0.25
                animation.repeatCount = .infinity
            }
            layer.add(animation, forKey: "flight")
        }
    }
}
