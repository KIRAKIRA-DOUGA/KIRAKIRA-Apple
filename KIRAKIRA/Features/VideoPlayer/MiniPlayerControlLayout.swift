import CoreGraphics

/// Interpolate between the compact and expanded picture sizes. The transport
/// row grows with the picture while the two window actions stay near its corners.
struct MiniPlayerControlLayout {
    let scale: CGFloat
    let close, expand, backward, play, forward, timeline: CGRect
    let showsSkips, showsTimeline: Bool

    init(size: CGSize) {
        let width = size.width
        let height = size.height
        let span = min(width, height * 16 / 9)
        let fraction = min(1, max(-0.45, (span - 226) / (380 - 226)))
        let scale = (52 + 22 * fraction) / 52
        self.scale = scale

        func circle(_ diameter: CGFloat, x: CGFloat, y: CGFloat) -> CGRect {
            let side = diameter * scale
            return CGRect(x: x - side / 2, y: y - side / 2, width: side, height: side)
        }

        let inset = min(27.5 + fraction * 4, width / 4, height / 3)
        close = circle(28, x: inset, y: inset)
        expand = circle(28, x: width - inset, y: inset)

        let midX = width / 2
        let spacing = min(105, max(44, width * 0.276))
        let bottom = 16 + 9 * fraction
        let margin = min(width / 4, 26 + 3 * fraction)
        timeline = CGRect(x: margin, y: height - bottom - 22, width: width - margin * 2, height: 44)
        showsTimeline = width >= 120 && height >= (width < 132 ? 110 : 86)
        showsSkips = width >= 156 && height >= (width < 180 ? 116 : 100)

        let midY = height / 2 + (showsTimeline ? min(7, height * 0.055) : 0)
        let playY = width < 132 ? max(midY, min(inset + 44, height - 22)) : midY
        play = circle(52, x: midX, y: playY)
        backward = circle(40, x: midX - spacing, y: midY + 1)
        forward = circle(40, x: midX + spacing, y: midY + 1)
    }
}
