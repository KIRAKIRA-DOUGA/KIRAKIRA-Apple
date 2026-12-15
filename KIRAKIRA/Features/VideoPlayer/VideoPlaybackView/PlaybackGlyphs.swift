import UIKit

/// The two symbols overlap briefly as they cross through the center of the button.
final class PlayPauseGlyph: UIView {
    private let play = UIImageView(image: UIImage(systemName: "play.fill"))
    private let pause = UIImageView(image: UIImage(systemName: "pause.fill"))
    private var playing = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        tintColor = .white
        for image in [play, pause] {
            image.contentMode = .center
            addSubview(image)
        }
        pause.alpha = 0
        pause.transform = CGAffineTransform(scaleX: 0.01, y: 0.01)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(bounds.width, bounds.height)
        guard side > 0 else { return }
        for image in [play, pause] {
            image.bounds = bounds
            image.center = CGPoint(x: bounds.midX, y: bounds.midY)
            let pointSize = side * (image === play ? 0.8 : 0.92)
            image.preferredSymbolConfiguration = .init(pointSize: pointSize, weight: .semibold)
        }
    }

    func setPlaying(_ playing: Bool, animated: Bool) {
        guard self.playing != playing else { return }
        self.playing = playing
        let animate = animated && window != nil && !UIAccessibility.isReduceMotionEnabled
        for image in [play, pause] {
            let entering = (image === pause) == playing
            let layer = image.layer
            let current = layer.presentation() ?? layer
            let scale = current.transform.m11
            let opacity = current.opacity
            let target: CGFloat = entering ? 1 : 0.01
            UIView.performWithoutAnimation {
                image.transform = CGAffineTransform(scaleX: target, y: target)
                image.alpha = entering ? 1 : 0
            }

            // Retarget both layers from the visible frame on rapid play/pause taps.
            guard animate else {
                layer.removeAnimation(forKey: "transform.scale")
                layer.removeAnimation(forKey: "opacity")
                continue
            }
            func spring(_ key: String, from: CGFloat, to: CGFloat, damping: CGFloat) {
                let animation = CASpringAnimation(keyPath: key)
                animation.fromValue = from
                animation.toValue = to
                animation.stiffness = entering ? (playing ? 145 : 165) : 920
                animation.damping = entering ? damping : 59
                animation.duration = animation.settlingDuration
                layer.add(animation, forKey: key)
            }
            spring("transform.scale", from: scale, to: target, damping: 15)
            spring("opacity", from: CGFloat(opacity), to: image.alpha, damping: playing ? 15 : 26)
        }
    }
}

/// AVKit's seek arrow winds up by shortening its tail. The number stays still
/// while the head travels a full turn and settles just past twelve o'clock.
final class SkipGlyph: UIView {
    private let arrow = CAShapeLayer()
    private let arc = CAShapeLayer()
    private let seconds = UILabel()
    private let forward: Bool
    private var trigger = 0

    init(forward: Bool) {
        self.forward = forward
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        seconds.text = "10"
        seconds.textAlignment = .center
        seconds.textColor = .white
        addSubview(seconds)
        arrow.fillColor = UIColor.white.cgColor
        arrow.strokeColor = UIColor.white.cgColor
        arrow.lineJoin = .round
        arc.fillColor = nil
        arc.strokeColor = UIColor.white.cgColor
        arc.lineCap = .round
        arrow.addSublayer(arc)
        layer.addSublayer(arrow)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(bounds.width, bounds.height)
        guard side > 0 else { return }
        let center = CGPoint(x: bounds.midX, y: bounds.midY + side * 0.02)
        let radius = side * 0.375
        let font = UIFont.systemFont(ofSize: side * 0.43, weight: .bold)
        let rounded = font.fontDescriptor.withDesign(.rounded) ?? font.fontDescriptor
        let scale = CGAffineTransform(scaleX: 0.9, y: 1)
        #if targetEnvironment(macCatalyst)
            seconds.font = UIFont(descriptor: rounded, size: font.pointSize)
            seconds.transform = scale
        #else
            seconds.font = UIFont(descriptor: rounded.withMatrix(scale), size: font.pointSize)
        #endif
        seconds.bounds = bounds
        seconds.center = center

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        arrow.bounds = CGRect(x: -side / 2, y: -side / 2, width: side, height: side)
        arrow.position = center
        arc.bounds = arrow.bounds
        arc.position = .zero
        let direction: CGFloat = forward ? 1 : -1
        let head = UIBezierPath()
        head.move(to: CGPoint(x: -direction * radius * 0.14, y: -radius * 1.28))
        head.addLine(to: CGPoint(x: direction * radius * 0.27, y: -radius))
        head.addLine(to: CGPoint(x: -direction * radius * 0.14, y: -radius * 0.72))
        head.close()
        arrow.path = head.cgPath
        arrow.lineWidth = side * 0.05
        arc.path = UIBezierPath(arcCenter: .zero, radius: radius, startAngle: -.pi / 2 + direction * .pi / 5,
                                endAngle: -.pi / 2, clockwise: forward).cgPath
        arc.lineWidth = side * 0.082
        CATransaction.commit()
    }

    func update(trigger: Int) {
        guard self.trigger != trigger else { return }
        self.trigger = trigger
        spin()
    }

    func spin() {
        guard window != nil, !UIAccessibility.isReduceMotionEnabled else { return }
        let rotation = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        let turn: CGFloat = forward ? 2 * .pi : -2 * .pi
        rotation.values = [0, 0.03, 0.11, 0.24, 0.5, 0.72, 0.9, 1, 1.02, 1].map { $0 * turn }
        rotation.keyTimes = [0, 0.032, 0.065, 0.113, 0.19, 0.26, 0.36, 0.49, 0.61, 1]
        rotation.calculationMode = .cubic
        rotation.duration = 0.68
        // Each tap adds one turn to any rotation still in flight.
        rotation.isAdditive = true
        arrow.add(rotation, forKey: nil)

        let tail = CAKeyframeAnimation(keyPath: "strokeStart")
        tail.values = [arc.presentation()?.strokeStart ?? 0, 0.12, 0.46, 0.37, 0.24, 0.12, 0]
        tail.keyTimes = [0, 0.055, 0.21, 0.36, 0.54, 0.74, 1]
        tail.calculationMode = .cubic
        tail.duration = 0.24
        arc.add(tail, forKey: "strokeStart")
    }
}
