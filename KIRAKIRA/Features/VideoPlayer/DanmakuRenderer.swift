import CoreText
import UIKit

nonisolated struct DanmakuSprite: Sendable {
    let flight: DanmakuFlight
    let image: CGImage
}

nonisolated struct DanmakuBatch: Sendable {
    let sprites: [DanmakuSprite]
    let refreshAt: TimeInterval
}

/// Each surface owns one worker. Core Text, collision checks and image creation never run on the UI actor.
actor DanmakuRenderer {
    static let lookahead: TimeInterval = 1.5
    private let items: [DanmakuDTO]
    private var timeline: DanmakuTimeline
    private lazy var text = DanmakuTextRenderer(layout: timeline.layout)
    private var resident: [Int: CGImage] = [:]

    init(items: [DanmakuDTO], layout: DanmakuLayout) {
        self.items = items
        timeline = DanmakuTimeline(layout: layout)
    }

    func batch(at time: TimeInterval) throws -> DanmakuBatch {
        try Task.checkCancellation()
        guard time.isFinite, time >= 0 else { return DanmakuBatch(sprites: [], refreshAt: 0) }
        try timeline.prepare(items, from: time, through: time + Self.lookahead, measure: text.measure)
        var sprites: [DanmakuSprite] = []
        var next: [Int: CGImage] = [:]
        // The player's existing time observer wakes us shortly before the next launch, not on every display frame.
        var refresh = timeline.nextStart(in: items) - Self.lookahead / 2
        for flight in timeline.flights {
            try Task.checkCancellation()
            guard let image = resident[flight.index] ?? text.image(for: items[flight.index]) else { continue }
            next[flight.index] = image
            sprites.append(DanmakuSprite(flight: flight, image: image))
            refresh = min(refresh, flight.end)
        }
        resident = next
        return DanmakuBatch(sprites: sprites, refreshAt: refresh)
    }
}

/// The worker confines all access to these caches. Only immutable CGImages leave it.
nonisolated private final class DanmakuTextRenderer {
    private struct Key: Hashable {
        let text: String
        let font: DanmakuFontSize
        let moving: Bool

        init(_ item: DanmakuDTO) {
            // Bound both cache keys and shaping work, even for a single pathological grapheme.
            text =
                item.text.utf8.count <= 512 ? item.text : String(item.text.unicodeScalars.prefix(512))
            font = item.fontSize
            moving = item.mode.moving
        }
    }

    private struct Line {
        let text: CTLine
        let size: CGSize
        let baseline: CGFloat
        let scale: CGFloat
    }

    private let layout: DanmakuLayout
    private let padding: CGFloat
    private let fonts: [DanmakuFontSize: UIFont]
    private let colorSpace = CGColorSpaceCreateDeviceRGB()
    private lazy var rainbow = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(red: 0.949, green: 0.314, blue: 0.620, alpha: 1),
            CGColor(red: 0.188, green: 0.545, blue: 0.804, alpha: 1),
        ] as CFArray, locations: nil)
    private var lines: [Key: Line] = [:]
    private let images = NSCache<NSString, CGImage>()

    init(layout: DanmakuLayout) {
        self.layout = layout
        padding = ceil(layout.fontScale) + 1
        fonts = [
            .small: .systemFont(ofSize: 14 * layout.fontScale, weight: .semibold),
            .medium: .systemFont(ofSize: 17 * layout.fontScale, weight: .semibold),
            .large: .systemFont(ofSize: 21 * layout.fontScale, weight: .semibold),
        ]
        images.countLimit = 256
        images.totalCostLimit = 16 * 1024 * 1024
    }

    func measure(_ item: DanmakuDTO) -> CGSize { line(for: Key(item))?.size ?? .zero }

    private func line(for key: Key) -> Line? {
        if let cached = lines[key] { return cached }
        let clean = key.text.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isNewline || $0 == "\t" }).joined(separator: " ")
        guard !clean.isEmpty, let font = fonts[key.font], layout.maximumLineHeight > 0 else { return nil }
        let width = min(key.moving ? layout.size.width * 4 : layout.size.width, 4096 / layout.displayScale)
        let limit = floor(width - 2 * padding)
        guard limit > 0 else { return nil }
        func makeLine(_ text: String) -> CTLine {
            CTLineCreateWithAttributedString(
                NSAttributedString(
                    string: text,
                    attributes: [
                        .font: font, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
                    ]))
        }
        var glyphs = makeLine(clean)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var advance = CTLineGetTypographicBounds(glyphs, &ascent, &descent, nil)
        if advance > limit {
            guard let truncated = CTLineCreateTruncatedLine(glyphs, limit, .end, makeLine("…")) else { return nil }
            glyphs = truncated
            advance = CTLineGetTypographicBounds(glyphs, &ascent, &descent, nil)
        }
        guard advance > 0 else { return nil }
        // At 200% text size in a 25% region even a single line can otherwise disappear entirely.
        let baseline = ceil(max(-font.descender, descent)) + padding
        let height = ceil(max(font.ascender, ascent)) + padding + baseline
        let fit = min(1, layout.maximumLineHeight / height)
        let size = CGSize(width: ceil((advance + 2 * padding) * fit), height: min(height, layout.maximumLineHeight))
        let line = Line(text: glyphs, size: size, baseline: baseline, scale: fit)
        if lines.count >= 256 { lines.removeAll(keepingCapacity: true) }
        lines[key] = line
        return line
    }

    func image(for item: DanmakuDTO) -> CGImage? {
        let glyphs = Key(item)
        let rgb = Self.rgb(item.color)
        let key =
            "\(glyphs.font.rawValue):\(glyphs.moving):\(item.enableRainbow == true):\(rgb):\(glyphs.text)" as NSString
        if let image = images.object(forKey: key) { return image }
        guard let line = line(for: glyphs) else { return nil }
        let scale = layout.displayScale
        guard
            let context = CGContext(
                data: nil, width: Int(ceil(line.size.width * scale)), height: Int(ceil(line.size.height * scale)),
                bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
            )
        else { return nil }
        context.scaleBy(x: scale * line.scale, y: scale * line.scale)
        context.setLineJoin(.round)
        context.setLineWidth(max(1.5, 2 * layout.fontScale))
        context.textPosition = CGPoint(x: padding, y: line.baseline)
        context.setTextDrawingMode(.stroke)
        let red = CGFloat(rgb >> 16) / 255
        let green = CGFloat((rgb >> 8) & 255) / 255
        let blue = CGFloat(rgb & 255) / 255
        let dark = red * 0.299 + green * 0.587 + blue * 0.114 < 0.28
        context.setStrokeColor(gray: dark ? 1 : 0, alpha: 0.88)
        CTLineDraw(line.text, context)
        if item.enableRainbow == true, let gradient = rainbow {
            context.setBlendMode(.sourceIn)
            context.drawLinearGradient(
                gradient, start: .zero, end: CGPoint(x: line.size.width / line.scale, y: 0), options: [])
            context.setBlendMode(.normal)
        }
        context.setFillColor(red: red, green: green, blue: blue, alpha: 1)
        context.setTextDrawingMode(.fill)
        context.textPosition = CGPoint(x: padding, y: line.baseline)
        CTLineDraw(line.text, context)
        guard let image = context.makeImage() else { return nil }
        images.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }

    // Rosales accepts RGB, RGBA, RRGGBB and RRGGBBAA. The viewer controls opacity.
    private static func rgb(_ raw: String) -> Int {
        guard raw.utf8.count <= 9 else { return 0xFFFFFF }
        let hex = raw.hasPrefix("#") ? raw.dropFirst() : raw[...]
        let short = hex.count == 3 || hex.count == 4
        guard short || hex.count == 6 || hex.count == 8, hex.allSatisfy(\.isHexDigit),
            let value = Int(hex.prefix(short ? 3 : 6), radix: 16)
        else { return 0xFFFFFF }
        guard short else { return value }
        let red = (value >> 8) * 17
        let green = ((value >> 4) & 15) * 17
        let blue = (value & 15) * 17
        return red << 16 | green << 8 | blue
    }
}
