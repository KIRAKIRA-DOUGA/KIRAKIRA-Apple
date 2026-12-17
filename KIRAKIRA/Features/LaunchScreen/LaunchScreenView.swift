import SwiftUI
import UIKit

/// Continues `LaunchScreen.storyboard` and reveals the app through the logo.
///
/// The logo first shrinks slightly, then expands about a point inside the star until the star
/// contains the whole window. Its fill fades early, so the page shows through the logo outline.
///
/// The motion runs as Core Animation animations, which the render server plays at the display's
/// refresh rate. Launch work on the main thread therefore cannot drop its frames.
struct LaunchScreenView: View {
    var onFinished: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        LaunchRevealRepresentable(reduceMotion: reduceMotion, onFinished: onFinished)
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

private struct LaunchRevealRepresentable: UIViewRepresentable {
    var reduceMotion: Bool
    var onFinished: () -> Void

    func makeUIView(context: Context) -> LaunchRevealView {
        LaunchRevealView(reduceMotion: reduceMotion)
    }

    func updateUIView(_ view: LaunchRevealView, context: Context) {
        view.onFinished = onFinished
    }
}

private final class LaunchRevealView: UIView, CAAnimationDelegate {
    var onFinished: () -> Void = {}

    private let reduceMotion: Bool
    /// The window color with a logo-shaped hole. The view's own background stays behind it and
    /// keeps the hole closed until the logo starts fading, so the first frames match the
    /// storyboard exactly, antialiased edges included.
    private let backgroundLayer = CAShapeLayer()
    // 白色层
    private let iconLayer = CAShapeLayer()
    private var revealBounds: CGRect?
    private var isFinished = false

    init(reduceMotion: Bool) {
        self.reduceMotion = reduceMotion
        super.init(frame: .zero)
        clipsToBounds = true
        backgroundLayer.fillRule = .evenOdd
        layer.addSublayer(backgroundLayer)
        layer.addSublayer(iconLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !bounds.isEmpty, !isFinished else { return }
        guard let revealBounds else {
            revealBounds = bounds
            startReveal()
            return
        }
        // The animations are laid out for one window size; end early rather than show them misplaced.
        if revealBounds != bounds {
            finish()
        }
    }

    private func startReveal() {
        let geometry = LaunchRevealGeometry(windowSize: bounds.size)
        let backgroundColor = UIColor(resource: .launchScreenBackground).resolvedColor(with: traitCollection).cgColor
        let start = CACurrentMediaTime() + LaunchRevealMotion.hold

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let logo = geometry.logoPath(scale: 1).cgPath
        for sublayer in [backgroundLayer, iconLayer] {
            // Scale about the pivot inside the star.
            sublayer.bounds = bounds
            sublayer.anchorPoint = CGPoint(x: geometry.pivot.x / bounds.width, y: geometry.pivot.y / bounds.height)
            sublayer.position = geometry.pivot
            sublayer.contentsScale = traitCollection.displayScale
        }
        backgroundLayer.fillColor = backgroundColor
        backgroundLayer.path = holedPath(logo)
        iconLayer.fillColor = UIColor(resource: .launchScreenForeground).resolvedColor(with: traitCollection).cgColor
        iconLayer.path = logo

        if reduceMotion {
            layer.backgroundColor = backgroundColor
            layer.opacity = 0
            layer.add(fade(beginTime: start, duration: LaunchRevealMotion.fadeSpring.settlingDuration), forKey: "fade")
        } else {
            addRevealAnimations(geometry: geometry, start: start, backgroundColor: backgroundColor)
        }
        CATransaction.commit()
    }

    private func addRevealAnimations(geometry: LaunchRevealGeometry, start: CFTimeInterval, backgroundColor: CGColor) {
        let scales = LaunchRevealMotion.revealScales(endScale: geometry.endScale)

        // Animate the transform rather than the path: Core Animation plays path animations at
        // 48 Hz at most, whereas transform animations honor the 120 Hz hint on ProMotion displays.
        for shapeLayer in [backgroundLayer, iconLayer] {
            let shrink = CASpringAnimation(keyPath: "transform.scale")
            shrink.mass = LaunchRevealMotion.shrinkSpring.mass
            shrink.stiffness = LaunchRevealMotion.shrinkSpring.stiffness
            shrink.damping = LaunchRevealMotion.shrinkSpring.damping
            shrink.fromValue = 1
            shrink.toValue = LaunchRevealMotion.shrinkScale
            shrink.beginTime = start
            // Ending at the spring's first arrival cuts it off before its rebound.
            shrink.duration = LaunchRevealMotion.shrinkDuration
            shrink.fillMode = .backwards
            shrink.preferHighFrameRate()

            let reveal = CAKeyframeAnimation(keyPath: "transform.scale")
            reveal.values = scales
            reveal.timingFunction = LaunchRevealMotion.revealTimingFunction
            reveal.beginTime = start + LaunchRevealMotion.shrinkDuration
            reveal.duration = LaunchRevealMotion.revealDuration
            reveal.preferHighFrameRate()
            if shapeLayer === backgroundLayer {
                reveal.delegate = self
            }

            let endScale = scales.last ?? 1
            shapeLayer.transform = CATransform3DMakeScale(endScale, endScale, 1)
            shapeLayer.add(shrink, forKey: "shrink")
            shapeLayer.add(reveal, forKey: "reveal")
        }

        let closedHole = CABasicAnimation(keyPath: "backgroundColor")
        closedHole.fromValue = backgroundColor
        closedHole.toValue = backgroundColor
        closedHole.beginTime = start
        closedHole.duration = LaunchRevealMotion.iconFadeStart
        closedHole.fillMode = .backwards
        layer.backgroundColor = nil
        layer.add(closedHole, forKey: "closedHole")

        iconLayer.opacity = 0
        iconLayer.add(
            fade(beginTime: start + LaunchRevealMotion.iconFadeStart, duration: LaunchRevealMotion.fadeSpring.settlingDuration),
            forKey: "fade",
        )
        // By the end of the reveal the star contains the whole window, so the background fade
        // stops there instead of settling invisibly.
        backgroundLayer.opacity = 0
        backgroundLayer.add(
            fade(
                beginTime: start + LaunchRevealMotion.backgroundFadeStart,
                duration: LaunchRevealMotion.duration - LaunchRevealMotion.backgroundFadeStart,
            ),
            forKey: "fade",
        )
    }

    /// The window rectangle scales with the logo, so it is three windows wide to keep covering
    /// the window while the logo is shrunk.
    private func holedPath(_ logo: CGPath) -> CGPath {
        let path = CGMutablePath()
        path.addRect(bounds.insetBy(dx: -bounds.width, dy: -bounds.height))
        path.addPath(logo)
        return path
    }

    private func fade(beginTime: CFTimeInterval, duration: CFTimeInterval) -> CASpringAnimation {
        let fade = CASpringAnimation(keyPath: "opacity")
        fade.mass = LaunchRevealMotion.fadeSpring.mass
        fade.stiffness = LaunchRevealMotion.fadeSpring.stiffness
        fade.damping = LaunchRevealMotion.fadeSpring.damping
        fade.fromValue = 1
        fade.toValue = 0
        fade.beginTime = beginTime
        fade.duration = duration
        fade.fillMode = .backwards
        fade.preferHighFrameRate()
        if reduceMotion {
            fade.delegate = self
        }
        return fade
    }

    nonisolated func animationDidStop(_ animation: CAAnimation, finished: Bool) {
        MainActor.assumeIsolated { finish() }
    }

    private func finish() {
        guard !isFinished else { return }
        isFinished = true
        onFinished()
    }
}

private extension CAAnimation {
    func preferHighFrameRate() {
        preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
    }
}

/// Mirrors the Android client's `SplashReveal` motion. Its Material 3 Expressive springs map onto
/// SwiftUI's own presets; the reveal curve has no system preset, so it uses the same Bézier curve.
nonisolated enum LaunchRevealMotion {
    /// Lets launch work settle before the first animated frame, so the reveal does not start with a hitch.
    static let hold: CFTimeInterval = 0.25

    static let shrinkScale = 0.92
    /// Material 3 Expressive `fastSpatial`: stiffness 800, damping ratio 0.6.
    static let shrinkSpring = Spring.bouncy(duration: 0.222, extraBounce: 0.1)

    static let revealDuration = 0.6
    private static let revealControlPoints = (UnitPoint(x: 0.65, y: 0), UnitPoint(x: 0.15, y: 1))
    static let revealCurve = UnitCurve.bezier(
        startControlPoint: revealControlPoints.0,
        endControlPoint: revealControlPoints.1,
    )
    static var revealTimingFunction: CAMediaTimingFunction {
        CAMediaTimingFunction(
            controlPoints: Float(revealControlPoints.0.x),
            Float(revealControlPoints.0.y),
            Float(revealControlPoints.1.x),
            Float(revealControlPoints.1.y),
        )
    }
    /// Keyframes along the reveal progress. Core Animation interpolates linearly between them, and
    /// adjacent magnifications differ by under 9% even on large Mac windows, which keeps that
    /// linear approximation of the log-space curve within 0.1%.
    static let revealKeyframeCount = 60
    static let iconFadeStartProgress = 0.02
    /// Keeps the background opaque through most of the reveal so the logo outline stays visible.
    static let backgroundFadeStartProgress = 0.92

    /// Material 3 Expressive `fastEffects`: critically damped, stiffness 3800.
    static let fadeSpring = Spring.smooth(duration: 0.1)

    /// The anticipation spring stops as it first reaches its target, before its rebound.
    /// The reveal that follows is monotonic, so the logo never covers the page again.
    static let shrinkDuration: Double = {
        let naturalFrequency = (shrinkSpring.stiffness / shrinkSpring.mass).squareRoot()
        let dampingRatio = shrinkSpring.dampingRatio
        let dampedFrequency = naturalFrequency * (1 - dampingRatio * dampingRatio).squareRoot()
        return (.pi - atan2(dampedFrequency, dampingRatio * naturalFrequency)) / dampedFrequency
    }()

    static let duration = shrinkDuration + revealDuration

    static let iconFadeStart = revealStartTime(forProgress: iconFadeStartProgress)
    static let backgroundFadeStart = revealStartTime(forProgress: backgroundFadeStartProgress)

    /// Magnifications at evenly spaced reveal progress, from the shrunken logo to `endScale`.
    static func revealScales(endScale: Double) -> [Double] {
        (0...revealKeyframeCount).map { revealScale(progress: Double($0) / Double(revealKeyframeCount), endScale: endScale) }
    }

    /// Interpolates magnification in log space: halfway is the geometric mean rather than half of a
    /// potentially enormous final scale, which keeps the early logo legible.
    static func revealScale(progress: Double, endScale: Double) -> Double {
        shrinkScale * pow(max(endScale, 1) / shrinkScale, min(max(progress, 0), 1))
    }

    private static func revealStartTime(forProgress progress: Double) -> TimeInterval {
        shrinkDuration + revealDuration * revealCurve.inverse.value(at: progress)
    }
}

/// Places the logo exactly where `LaunchScreen.storyboard` draws it: 128 points, centered in the window.
nonisolated struct LaunchRevealGeometry {
    static let logoSize = 128.0

    // A circle wholly inside the star in Logo.svg's 256-unit view box, matching the Android client.
    // Keep aligned with that artwork.
    private static let starCenter = CGPoint(x: 76.93, y: 159.22)
    private static let starInnerRadius = 18.57

    let windowSize: CGSize

    private var unitScale: Double { Self.logoSize / LaunchLogo.viewBoxSize }

    private var logoOrigin: CGPoint {
        CGPoint(x: (windowSize.width - Self.logoSize) / 2, y: (windowSize.height - Self.logoSize) / 2)
    }

    var pivot: CGPoint {
        CGPoint(x: logoOrigin.x + Self.starCenter.x * unitScale, y: logoOrigin.y + Self.starCenter.y * unitScale)
    }

    /// The magnification at which the star's inner circle contains every window corner.
    var endScale: Double {
        let farthestCorner = [
            CGPoint.zero,
            CGPoint(x: windowSize.width, y: 0),
            CGPoint(x: 0, y: windowSize.height),
            CGPoint(x: windowSize.width, y: windowSize.height),
        ]
        .map { hypot($0.x - pivot.x, $0.y - pivot.y) }
        .max() ?? 0
        return max(1, farthestCorner / (Self.starInnerRadius * unitScale) * 1.05)
    }

    func logoPath(scale: Double) -> Path {
        LaunchLogo.path.applying(
            CGAffineTransform(scaleX: unitScale, y: unitScale)
                .concatenating(CGAffineTransform(translationX: logoOrigin.x - pivot.x, y: logoOrigin.y - pivot.y))
                .concatenating(CGAffineTransform(scaleX: scale, y: scale))
                .concatenating(CGAffineTransform(translationX: pivot.x, y: pivot.y)),
        )
    }
}

/// The paths of `Logo.svg`. Drawing them as vectors keeps the edges sharp at any magnification,
/// whereas scaling a rendered image blurs it. Keep aligned with that artwork.
nonisolated private enum LaunchLogo {
    static let viewBoxSize = 256.0

    static let path: Path = {
        var path = Path()
        path.move(to: CGPoint(x: 34.2984, y: 104.742))
        path.addCurve(to: CGPoint(x: 41.9473, y: 99.7777), control1: CGPoint(x: 33.5056, y: 100.423), control2: CGPoint(x: 38.3248, y: 97.2958))
        path.addLine(to: CGPoint(x: 74.5525, y: 122.115))
        path.addCurve(to: CGPoint(x: 79.6904, y: 122.385), control1: CGPoint(x: 76.0797, y: 123.161), control2: CGPoint(x: 78.0624, y: 123.266))
        path.addLine(to: CGPoint(x: 114.452, y: 103.577))
        path.addCurve(to: CGPoint(x: 121.538, y: 109.317), control1: CGPoint(x: 118.314, y: 101.488), control2: CGPoint(x: 122.779, y: 105.104))
        path.addLine(to: CGPoint(x: 110.367, y: 147.226))
        path.addCurve(to: CGPoint(x: 111.698, y: 152.198), control1: CGPoint(x: 109.844, y: 149.001), control2: CGPoint(x: 110.358, y: 150.921))
        path.addLine(to: CGPoint(x: 140.33, y: 179.445))
        path.addCurve(to: CGPoint(x: 137.063, y: 187.958), control1: CGPoint(x: 143.51, y: 182.472), control2: CGPoint(x: 141.452, y: 187.835))
        path.addLine(to: CGPoint(x: 97.5532, y: 189.05))
        path.addCurve(to: CGPoint(x: 93.237, y: 191.854), control1: CGPoint(x: 95.7026, y: 189.101), control2: CGPoint(x: 94.0365, y: 190.184))
        path.addLine(to: CGPoint(x: 76.1687, y: 227.502))
        path.addCurve(to: CGPoint(x: 67.0656, y: 227.024), control1: CGPoint(x: 74.2717, y: 231.462), control2: CGPoint(x: 68.5377, y: 231.161))
        path.addLine(to: CGPoint(x: 53.816, y: 189.786))
        path.addCurve(to: CGPoint(x: 49.8161, y: 186.546), control1: CGPoint(x: 53.1952, y: 188.043), control2: CGPoint(x: 51.6508, y: 186.791))
        path.addLine(to: CGPoint(x: 10.642, y: 181.331))
        path.addCurve(to: CGPoint(x: 8.28136, y: 172.525), control1: CGPoint(x: 6.28871, y: 180.752), control2: CGPoint(x: 4.80111, y: 175.204))
        path.addLine(to: CGPoint(x: 39.6021, y: 148.421))
        path.addCurve(to: CGPoint(x: 41.4459, y: 143.615), control1: CGPoint(x: 41.0691, y: 147.292), control2: CGPoint(x: 41.7803, y: 145.436))
        path.closeSubpath()
        path.move(to: CGPoint(x: 214.566, y: 120.649))
        path.addCurve(to: CGPoint(x: 224.811, y: 122.829), control1: CGPoint(x: 217.996, y: 118.422), control2: CGPoint(x: 222.583, y: 119.4))
        path.addCurve(to: CGPoint(x: 222.636, y: 133.073), control1: CGPoint(x: 227.038, y: 126.259), control2: CGPoint(x: 226.066, y: 130.846))
        path.addLine(to: CGPoint(x: 164.665, y: 170.72))
        path.addCurve(to: CGPoint(x: 154.42, y: 168.541), control1: CGPoint(x: 161.235, y: 172.947), control2: CGPoint(x: 156.648, y: 171.97))
        path.addCurve(to: CGPoint(x: 156.596, y: 158.296), control1: CGPoint(x: 152.195, y: 165.111), control2: CGPoint(x: 153.167, y: 160.523))
        path.closeSubpath()
        path.move(to: CGPoint(x: 236.225, y: 24.6388))
        path.addCurve(to: CGPoint(x: 246.47, y: 26.8142), control1: CGPoint(x: 239.654, y: 22.4117), control2: CGPoint(x: 244.241, y: 23.3863))
        path.addCurve(to: CGPoint(x: 244.294, y: 37.0591), control1: CGPoint(x: 248.697, y: 30.2441), control2: CGPoint(x: 247.723, y: 34.8311))
        path.addLine(to: CGPoint(x: 144.916, y: 101.598))
        path.addCurve(to: CGPoint(x: 134.671, y: 99.419), control1: CGPoint(x: 141.486, y: 103.825), control2: CGPoint(x: 136.899, y: 102.849))
        path.addCurve(to: CGPoint(x: 136.847, y: 89.1742), control1: CGPoint(x: 132.446, y: 95.9894), control2: CGPoint(x: 133.418, y: 91.4018))
        path.closeSubpath()
        return path
    }()
}

#Preview {
    @Previewable @State var replay = 0

    ZStack {
        Color.gray
        LaunchScreenView()
            .id(replay)
    }
    .onTapGesture { replay += 1 }
}
