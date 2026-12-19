import AVFoundation
import SwiftUI

struct DanmakuOverlay: View {
    enum Source {
        case playback(VideoPlaybackModel)
        case preview(style: DanmakuStyle, opacity: Double, reduceMotion: Bool)
    }

    let items: [DanmakuDTO]
    let source: Source
    @Environment(\.scenePhase) private var phase
    @AppSetting(\.danmakuVisible) private var danmakuVisible
    @AppSetting(\.danmakuOpacity) private var danmakuOpacity
    @AppSetting(\.danmakuScale) private var danmakuScale
    @AppSetting(\.danmakuSpeed) private var danmakuSpeed
    @AppSetting(\.danmakuRegion) private var danmakuRegion
    @AppSetting(\.danmakuRTL) private var danmakuRTL
    @AppSetting(\.danmakuLTR) private var danmakuLTR
    @AppSetting(\.danmakuTop) private var danmakuTop
    @AppSetting(\.danmakuBottom) private var danmakuBottom

    var body: some View {
        if !items.isEmpty, phase != .background {
            Group {
                switch source {
                case .playback(let model):
                    if danmakuVisible, let item = model.player.currentItem {
                        let modes = Set(
                            DanmakuPosition.allCases.filter { mode in
                                switch mode {
                                case .rtl: danmakuRTL
                                case .ltr: danmakuLTR
                                case .top: danmakuTop
                                case .bottom: danmakuBottom
                                }
                            })
                        if !modes.isEmpty {
                            let style = DanmakuStyle(
                                scale: danmakuScale, speed: danmakuSpeed,
                                region: danmakuRegion, modes: modes)
                            DanmakuLayerView(
                                items: items, style: style, opacity: danmakuOpacity,
                                item: item, position: model.elapsed)
                        }
                    }
                case .preview(let style, let opacity, let reduceMotion):
                    if !style.modes.isEmpty {
                        DanmakuLayerView(
                            items: items, style: style, opacity: opacity,
                            reduceMotion: reduceMotion)
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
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
    private var installedLayout: DanmakuLayout?
    private var renderer: DanmakuRenderer?
    private(set) var preparation: Task<Void, Never>?
    private var generation = 0
    private var position: TimeInterval = 0
    private var refreshAt: TimeInterval = 0
    private var layers: [Int: CALayer] = [:]
    private var layerModes: [Int: DanmakuPosition] = [:]
    private var pool: [CALayer] = []
    private var previewAnimations: [Int: (beginTime: CFTimeInterval, duration: TimeInterval)] = [:]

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
        let resetRequired =
            self.item !== item || self.items != items || self.reduceMotion != reduceMotion
        let styleChanged = self.style != style
        let jumped = position < self.position || position - self.position >= DanmakuRenderer.lookahead
        self.position = position
        if resetRequired {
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
        } else if styleChanged {
            self.style = style
            updateLayout()
        } else if jumped || position >= refreshAt {
            updateWindow(cancelExisting: jumped)
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { invalidateSchedule() } else { setNeedsLayout() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateLayout()
    }

    private func updateLayout() {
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
        layout = target
        applyScalePreview()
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
        generation &+= 1
        preparation?.cancel()
        preparation = nil
        renderer = nil
        layout = nil
        installedLayout = nil
        refreshAt = 0
        previewAnimations.removeAll(keepingCapacity: true)
        updateLayers {
            for layer in layers.values { recycle(layer) }
        }
        layers.removeAll(keepingCapacity: true)
        layerModes.removeAll(keepingCapacity: true)
    }

    private func applyScalePreview() {
        guard let installed = installedLayout, let target = layout, installed.size == target.size,
            installed.fontScale > 0
        else { return }
        let ratio = target.fontScale / installed.fontScale
        updateLayers {
            for (index, layer) in layers {
                if abs(ratio - 1) < 0.0001 {
                    layer.setAffineTransform(.identity)
                } else {
                    let mode = layerModes[index] ?? .rtl
                    let tx: CGFloat
                    let ty: CGFloat
                    switch mode {
                    case .rtl, .ltr:
                        tx = 0
                        ty = 0
                    case .top:
                        tx = (1 - ratio) * layer.bounds.width / 2
                        ty = 0
                    case .bottom:
                        tx = (1 - ratio) * layer.bounds.width / 2
                        ty = (1 - ratio) * layer.bounds.height
                    }
                    layer.setAffineTransform(CGAffineTransform(a: ratio, b: 0, c: 0, d: ratio, tx: tx, ty: ty))
                }
            }
        }
    }

    private func updateWindow(cancelExisting: Bool = false) {
        guard let layout, position.isFinite, position >= 0 else { return }
        if preparation != nil {
            guard cancelExisting else { return }
            preparation?.cancel()
        }
        if renderer == nil {
            renderer = DanmakuRenderer(items: items, layout: layout)
        }
        guard let renderer else { return }
        let generation = self.generation
        // Coalesce ordinary ticks and rapid style drags while a batch is being drawn.
        refreshAt = .infinity
        preparation = Task { [weak self, position] in
            guard let batch = try? await renderer.batch(at: position, layout: layout), !Task.isCancelled,
                let self, self.generation == generation
            else { return }
            self.preparation = nil
            self.refreshAt = batch.refreshAt
            self.updateLayers { self.install(batch.sprites, layout: layout) }
            if self.layout != layout || self.position >= batch.refreshAt {
                self.updateWindow()
            }
        }
    }

    private func recycle(_ layer: CALayer) {
        layer.removeFromSuperlayer()
        layer.removeAllAnimations()
        layer.transform = CATransform3DIdentity
        layer.contents = nil
        if pool.count < 48 { pool.append(layer) }
    }

    private func install(_ sprites: [DanmakuSprite], layout: DanmakuLayout) {
        let required = Set(sprites.map(\.flight.index))
        for (index, layer) in layers where !required.contains(index) {
            recycle(layer)
            layers[index] = nil
            layerModes[index] = nil
        }
        let layoutChanged = installedLayout != layout
        installedLayout = layout
        for sprite in sprites {
            let flight = sprite.flight
            let existing = layers[flight.index]
            if let existing, !layoutChanged {
                // A backward seek may have rebuilt the same flight from a different pre-roll.
                if existing.position.y != flight.top { existing.position.y = flight.top }
                continue
            }
            let layer: CALayer
            if let existing {
                existing.removeAllAnimations()
                layer = existing
            } else {
                layer = pool.popLast() ?? CALayer()
                layer.anchorPoint = .zero
                clock.addSublayer(layer)
                layers[flight.index] = layer
            }
            layer.transform = CATransform3DIdentity
            layer.bounds = CGRect(origin: .zero, size: flight.size)
            layer.contentsScale = layout.displayScale
            layer.contents = sprite.image
            layer.opacity = 1
            // Keep newer messages in front within each group, even after a backward seek.
            layer.zPosition = (flight.mode.moving ? 0 : 1) + CGFloat(flight.index) / CGFloat(items.count)
            layer.position = CGPoint(x: flight.left(at: flight.start, width: layout.size.width), y: flight.top)
            layerModes[flight.index] = flight.mode

            if item == nil && (!flight.mode.moving || reduceMotion) {
                layer.position.x = flight.left(at: flight.start + flight.duration / 2, width: layout.size.width)
                continue
            }
            // Moving text rests offscreen. Fixed text rests transparent. Neither can flash outside its interval.
            let animation: CABasicAnimation
            if flight.mode.moving {
                animation = CABasicAnimation(keyPath: "position.x")
                animation.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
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
                let now = CACurrentMediaTime()
                let progress: Double
                if let previous = previewAnimations[flight.index], previous.duration > 0 {
                    let elapsed = (now - previous.beginTime).truncatingRemainder(dividingBy: previous.duration)
                    progress = elapsed >= 0 ? elapsed / previous.duration : elapsed / previous.duration + 1
                } else {
                    progress = 0.25
                }
                let beginTime = now - flight.duration * progress
                animation.beginTime = beginTime
                animation.repeatCount = .infinity
                previewAnimations[flight.index] = (beginTime, flight.duration)
            }
            layer.add(animation, forKey: "flight")
        }
        if item == nil {
            previewAnimations = previewAnimations.filter { layers[$0.key] != nil }
        }
        if self.layout != layout {
            applyScalePreview()
        }
    }
}
