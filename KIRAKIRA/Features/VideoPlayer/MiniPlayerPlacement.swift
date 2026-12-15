import CoreGraphics

/// Geometry is local to the presenting window. Remember an anchor and a preferred
/// width, not a screen coordinate that becomes stale at rotation or keyboard changes.
struct MiniPlayerPlacement: Equatable {
    enum VerticalDock: CGFloat, CaseIterable {
        case top = 0, middle = 0.5, bottom = 1
    }

    static let edgeWidth: CGFloat = 24
    static let edgeRadius: CGFloat = 16

    var right = true
    var vertical: VerticalDock = .bottom
    var tucked = false
    var preferredWidth: CGFloat?

    private func clampedWidth(_ width: CGFloat, in area: CGRect, aspect: CGFloat) -> CGFloat {
        let limit = min(area.width, area.height * aspect)
        return min(limit, max(156, min(width, 560)))
    }

    func size(in area: CGRect, aspect: CGFloat) -> CGSize {
        let initial = min(340, max(200, (area.width * 0.59).rounded(.up))) * min(1, aspect)
        let width = clampedWidth(preferredWidth ?? initial, in: area, aspect: aspect)
        return CGSize(width: width, height: width / aspect)
    }

    static func cornerRadius(for size: CGSize) -> CGFloat {
        min(32, min(size.width, size.height) * 0.28)
    }

    func frame(in area: CGRect, aspect: CGFloat) -> CGRect {
        let size = size(in: area, aspect: aspect)
        return CGRect(
            x: right ? area.maxX - size.width : area.minX,
            y: edgeOrigin(in: area, height: size.height),
            width: size.width, height: size.height)
    }

    /// A pinch changes size only. At full width the midpoint no longer
    /// identifies which side to return to when the picture shrinks again.
    mutating func resize(to width: CGFloat, in area: CGRect, aspect: CGFloat) {
        preferredWidth = clampedWidth(width, in: area, aspect: aspect)
    }

    func pinchWidth(from start: CGFloat, scale: CGFloat, in area: CGRect, aspect: CGFloat) -> CGFloat {
        let desired = start * scale
        let width = clampedWidth(desired, in: area, aspect: aspect)
        // A spring can be grabbed while still oversize. Don't apply resistance
        // twice to the overshoot already visible under the fingers.
        return Self.resisted(desired, lower: min(start, width), upper: max(start, width),
                             limit: min(width * 0.18, 40))
    }

    mutating func settle(_ frame: CGRect, velocity: CGPoint, in area: CGRect, allowTuck: Bool) {
        let x = frame.midX + velocity.x * 0.18
        if abs(x - area.midX) > 1 { right = x > area.midX }
        settleVertically(frame, velocity: velocity.y, in: area)
        // A flick across the window docks, not hides. Hiding requires an outward
        // push past the edge, or a deliberate sideways swipe from that edge.
        let overrun = right ? frame.maxX - area.maxX : area.minX - frame.minX
        let outwardSpeed = right ? velocity.x : -velocity.x
        tucked = allowTuck && outwardSpeed > -200 && (overrun > frame.width * 0.32
            || (overrun > 0 && outwardSpeed > max(850, abs(velocity.y) * 1.3)))
    }

    /// Use the travel of the object under the finger, so both the handle and
    /// the full picture select the nearest of their three actual resting positions.
    mutating func settleVertically(_ frame: CGRect, velocity: CGFloat, in area: CGRect, span: CGFloat? = nil) {
        let travel = area.height - (span ?? frame.height)
        guard travel > 1 else { return }
        let offset = frame.midY + velocity * 0.18 - area.midY
        if offset < -travel / 4 {
            vertical = .top
        } else if offset > travel / 4 {
            vertical = .bottom
        } else {
            vertical = .middle
        }
    }

    private func edgeOrigin(in area: CGRect, height: CGFloat) -> CGFloat {
        area.minY + max(0, area.height - height) * vertical.rawValue
    }

    /// Preserve the full picture offscreen so a drag can bring it back at its original size.
    func tuckedFrame(in area: CGRect, bounds: CGRect, size: CGSize) -> CGRect {
        let x = right ? bounds.maxX : bounds.minX - size.width
        return CGRect(origin: CGPoint(x: x, y: edgeOrigin(in: area, height: size.height)), size: size)
    }

    func handleFrame(in area: CGRect, bounds: CGRect, pictureHeight: CGFloat) -> CGRect {
        let height = min(96, area.height)
        let width: CGFloat = 44
        let x = right ? bounds.maxX - width : bounds.minX
        let span = min(area.height, max(height, pictureHeight))
        let y = edgeOrigin(in: area, height: span) + (span - height) / 2
        return CGRect(x: x, y: y, width: width, height: height)
    }

    static func dragged(_ frame: CGRect, grab: CGPoint, offset: CGPoint, scale: CGFloat) -> CGRect {
        CGRect(x: grab.x + offset.x + (frame.minX - grab.x) * scale,
               y: grab.y + offset.y + (frame.minY - grab.y) * scale,
               width: frame.width * scale, height: frame.height * scale)
    }

    /// Linear in the usable region, then progressively resistant past either edge.
    static func resisted(_ value: CGFloat, lower: CGFloat, upper: CGFloat, limit: CGFloat) -> CGFloat {
        let edge = min(max(value, lower), max(lower, upper))
        let delta = value - edge
        return edge + delta / (1 + abs(delta) / max(1, limit))
    }

    static func relativeVelocity(_ velocity: CGPoint, from start: CGRect, to end: CGRect) -> CGVector {
        func component(_ speed: CGFloat, _ distance: CGFloat) -> CGFloat {
            abs(distance) < 12 ? 0 : min(12, max(-6, speed / distance))
        }
        return CGVector(dx: component(velocity.x, end.midX - start.midX),
                        dy: component(velocity.y, end.midY - start.midY))
    }
}

/// A vertical drag can turn into a pull without lifting the finger. Give it
/// room for sideways drift before the picture starts to peek out.
struct MiniPlayerHandleDrag {
    let start: CGRect
    let span: CGFloat
    private let direction: CGFloat
    private let tolerance: CGFloat

    init(start: CGRect, right: Bool, initialDirection: CGPoint, pictureHeight: CGFloat = 0) {
        self.start = start
        span = max(start.height, pictureHeight)
        direction = right ? -1 : 1
        tolerance = abs(initialDirection.y) > abs(initialDirection.x) ? 28 : 0
    }

    func pullDistance(_ translation: CGPoint) -> CGFloat {
        max(0, direction * translation.x - tolerance)
    }

    func shouldReveal(pull: CGFloat, velocity: CGPoint) -> Bool {
        let inward = direction * velocity.x
        if inward < -350 { return false }
        return pull >= 36 || (pull >= 10 && inward > max(450, abs(velocity.y)))
    }

    func handleCenter(translation: CGPoint, in area: CGRect) -> CGFloat {
        let halfSpan = min(area.height, span) / 2
        return MiniPlayerPlacement.resisted(
            start.midY + translation.y,
            lower: area.minY + halfSpan,
            upper: area.maxY - halfSpan,
            limit: 32
        )
    }

    func pictureFrame(from picture: CGRect, pull: CGFloat, centerY: CGFloat, in area: CGRect, bounds: CGRect) -> CGRect {
        // Map the handle's travel onto the picture's travel, keeping the same
        // alignment at the top, middle and bottom even for tall or short videos.
        let effectiveSpan = min(area.height, max(start.height, picture.height))
        let travel = area.height - effectiveSpan
        let fraction = travel > 1 ? min(1, max(0, (centerY - effectiveSpan / 2 - area.minY) / travel)) : 0.5
        let x = min(bounds.maxX, max(bounds.minX - picture.width, picture.minX + direction * pull))
        let y = area.minY + fraction * max(0, area.height - picture.height)
        return CGRect(origin: CGPoint(x: x, y: y), size: picture.size)
    }
}
