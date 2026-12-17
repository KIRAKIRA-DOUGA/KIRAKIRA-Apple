import UIKit

/// Sits behind the video panel so the material samples only the page underneath.
final class MiniPlayerEdgeHandle: UIButton {
    private let material = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterialDark))
    private let arrow = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 28))
    private var right = true
    private var dragStart: CGFloat = 0
    private var hiddenOffset: CGFloat { right ? bounds.width : -bounds.width }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        // Round all four corners on a wider material view and clip the outer overhang to avoid
        // CALayer's width/2 cutoff on asymmetric `.continuous` corners with `maskedCorners`.
        clipsToBounds = true
        accessibilityLabel = String(localized: .playbackMiniReveal)
        material.isUserInteractionEnabled = false
        material.clipsToBounds = true
        material.layer.cornerCurve = .continuous
        material.layer.cornerRadius = MiniPlayerPlacement.edgeRadius
        addSubview(material)

        let path = UIBezierPath()
        path.move(to: CGPoint(x: 7.35, y: 2.5))
        path.addLine(to: CGPoint(x: 2.65, y: 14))
        path.addLine(to: CGPoint(x: 7.35, y: 25.5))
        let chevron = CAShapeLayer()
        chevron.frame = arrow.bounds
        chevron.path = path.cgPath
        chevron.fillColor = nil
        chevron.strokeColor = UIColor.white.withAlphaComponent(0.8).cgColor
        chevron.lineWidth = 3.8
        chevron.lineJoin = .round
        chevron.lineCap = .round
        arrow.layer.addSublayer(chevron)
        material.contentView.addSubview(arrow)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isHighlighted: Bool {
        didSet { arrow.alpha = isHighlighted ? 0.55 : 1 }
    }

    func place(_ target: CGRect, right: Bool, velocityY: CGFloat, animated: Bool) {
        let slide = animated && !isHidden && self.right == right && !UIAccessibility.isReduceMotionEnabled
        self.right = right
        bounds.size = target.size
        arrow.transform = CGAffineTransform(scaleX: right ? 1 : -1, y: 1)
        setNeedsLayout()
        let destination = CGPoint(x: target.midX, y: target.midY)
        guard slide else {
            layer.removeAllAnimations()
            center = destination
            return
        }
        guard center != destination else { return }
        let visible = layer.presentation()?.frame ?? frame
        let speed = MiniPlayerPlacement.relativeVelocity(CGPoint(x: 0, y: velocityY), from: visible, to: target)
        UIView.animate(withDuration: 0.38, delay: 0, usingSpringWithDamping: 0.94, initialSpringVelocity: speed.dy,
                       options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.center = destination
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = MiniPlayerPlacement.edgeWidth
        let overhang = MiniPlayerPlacement.edgeRadius * 2
        material.frame = CGRect(
            x: right ? bounds.width - width : -overhang,
            y: 0,
            width: width + overhang,
            height: bounds.height
        )
        arrow.center = CGPoint(x: (right ? 0 : overhang) + width / 2, y: bounds.midY)
    }

    func beginDrag() -> CGRect {
        let visible = layer.presentation()
        dragStart = visible?.affineTransform().tx ?? transform.tx
        let position = visible?.position ?? center
        layer.removeAllAnimations()
        center = position
        transform = CGAffineTransform(translationX: dragStart, y: 0)
        return frame
    }

    func drag(centerY: CGFloat, progress: CGFloat) {
        center.y = centerY
        transform = CGAffineTransform(translationX: dragStart + (hiddenOffset - dragStart) * progress, y: 0)
    }

    func setVisible(_ visible: Bool, animated: Bool) {
        guard visible || !isHidden else { return }
        isUserInteractionEnabled = visible
        isAccessibilityElement = visible
        let offscreen = CGAffineTransform(translationX: hiddenOffset, y: 0)
        let destination: CGAffineTransform = visible ? .identity : offscreen
        guard animated, !UIAccessibility.isReduceMotionEnabled else {
            layer.removeAllAnimations()
            transform = destination
            isHidden = !visible
            return
        }
        if isHidden {
            transform = offscreen
            isHidden = false
        }
        UIView.animate(withDuration: visible ? 0.24 : 0.16, delay: 0,
                       options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut]) {
            self.transform = destination
        } completion: { [weak self] finished in
            guard finished, !visible, let self, !self.isUserInteractionEnabled else { return }
            self.isHidden = true
        }
    }
}
