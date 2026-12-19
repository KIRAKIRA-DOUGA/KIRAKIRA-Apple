import Foundation

nonisolated struct DanmakuLayout: Equatable, Sendable {
    let size: CGSize
    let displayScale: CGFloat
    let fontScale: CGFloat
    let scrollDuration: TimeInterval
    let modes: Set<DanmakuPosition>
    let isPreview: Bool
    static let verticalGap: CGFloat = 2

    var maximumLineHeight: CGFloat { size.height - Self.verticalGap }

    func hasSameTextMetrics(as other: DanmakuLayout) -> Bool {
        size.width == other.size.width && maximumLineHeight == other.maximumLineHeight
            && displayScale == other.displayScale && fontScale == other.fontScale
    }

    init(
        viewport: CGSize, displayScale: CGFloat = 2, fontScale: Double = 1, speed: Double = 1, region: Int = 100,
        modes: Set<DanmakuPosition> = Set(DanmakuPosition.allCases), isPreview: Bool = false
    ) {
        size = CGSize(
            width: floor(viewport.width), height: floor(viewport.height * CGFloat(min(100, max(25, region))) / 100))
        self.displayScale = min(4, max(1, displayScale))
        self.fontScale = min(2, max(0.5, fontScale))
        scrollDuration = min(8, max(6, size.width / 144)) / min(2, max(0.5, speed))
        self.modes = modes
        self.isPreview = isPreview
    }
}

extension DanmakuPosition {
    nonisolated var moving: Bool { self == .rtl || self == .ltr }
}

/// A placement is final at launch. It never changes lanes or appears partway through its lifetime.
nonisolated struct DanmakuFlight: Sendable {
    let index: Int
    let start: TimeInterval
    let duration: TimeInterval
    let mode: DanmakuPosition
    let size: CGSize
    let top: CGFloat

    var end: TimeInterval { start + duration }

    func left(at time: TimeInterval, width: CGFloat) -> CGFloat {
        let distance = (width + size.width) * ((time - start) / duration)
        switch mode {
        case .rtl: return width - distance
        case .ltr: return distance - size.width
        case .top, .bottom: return (width - size.width) / 2
        }
    }
}

/// Keep the active window and a short lookahead. A seek starts from a bounded pre-roll,
/// never from the beginning of the video. Input is stably sorted by media time at decode.
nonisolated struct DanmakuTimeline {
    let layout: DanmakuLayout
    private var cursor = 0
    private var nextIndex = 0
    // Pinned and scrolling messages use the full display region independently.
    private var fixed = Tracks()
    private var scrolling = Tracks()
    private var replayStart: TimeInterval = -.infinity
    private var placements: [DanmakuFlight] = []
    private var requested: ClosedRange<TimeInterval> = 0...0
    static let fixedDuration: TimeInterval = 4

    init(layout: DanmakuLayout) { self.layout = layout }

    var flights: [DanmakuFlight] {
        placements.filter { $0.end > requested.lowerBound && $0.start <= requested.upperBound }
    }

    mutating func prepare(
        _ items: [DanmakuDTO], from time: TimeInterval, through horizon: TimeInterval,
        measure: (DanmakuDTO) -> CGSize
    ) throws {
        try Task.checkCancellation()
        let lifetime = max(layout.scrollDuration, Self.fixedDuration)
        let range = Self.window(items, at: horizon, duration: horizon - time + 2 * lifetime)
        let rebuild = time < replayStart || cursor < range.lowerBound
        if rebuild {
            fixed = Tracks()
            scrolling = Tracks()
            placements.removeAll(keepingCapacity: true)
            cursor = range.lowerBound
        }
        // Retain one lifetime of placement metadata (not bitmaps) for scrubbing. Never move
        // the replay boundary backward unless a seek rebuilt the pre-roll from scratch.
        replayStart = rebuild ? time - lifetime : max(replayStart, time - lifetime)
        placements.removeAll { $0.end <= replayStart }
        requested = time...horizon
        nextIndex = range.upperBound
        while cursor < range.upperBound {
            if cursor.isMultiple(of: 32) { try Task.checkCancellation() }
            let item = items[cursor]
            let index = cursor
            cursor += 1
            guard item.time.isFinite, item.time >= 0, layout.modes.contains(item.mode), !item.text.isEmpty else {
                continue
            }
            let size = measure(item)
            guard size.width > 0, size.height > 0, size.height <= layout.maximumLineHeight else { continue }
            // Keep the static settings examples apart when possible, including under Reduce Motion.
            let y =
                item.mode.moving || layout.isPreview
                ? scrolling.place(item, size: size, layout: layout)
                : fixed.place(item, size: size, layout: layout)
            let duration = item.mode.moving ? layout.scrollDuration : Self.fixedDuration
            let flight = DanmakuFlight(
                index: index, start: item.time, duration: duration, mode: item.mode, size: size, top: y)
            if flight.end > replayStart { placements.append(flight) }
        }
    }

    // Keep collision metadata separate from the flights we display. Thousands of messages can
    // cover the same strip, but only the latest launch and slowest entry clearance matter.
    private struct Reservation {
        let mode: DanmakuPosition
        let top: CGFloat
        let height: CGFloat
        var start: TimeInterval
        var clear: TimeInterval
        let duration: TimeInterval

        var end: TimeInterval { start + duration }
    }

    private struct Tracks {
        private var active: [Reservation] = []  // Sorted by top.
        private var nextExpiry: TimeInterval = .infinity
        private var topOffset: CGFloat = 0
        private var bottomOffset: CGFloat = 0

        mutating func place(_ item: DanmakuDTO, size: CGSize, layout: DanmakuLayout) -> CGFloat {
            if item.time >= nextExpiry {
                active.removeAll { $0.end <= item.time }
                if active.isEmpty {
                    topOffset = 0
                    bottomOffset = 0
                }
                nextExpiry = active.lazy.map(\.end).min() ?? .infinity
            }
            let duration = item.mode.moving ? layout.scrollDuration : DanmakuTimeline.fixedDuration
            // A scrolling follower must clear the leader both at entry and when the leader exits.
            let interval = duration * (size.width + 6) / (layout.size.width + size.width)
            let gap = DanmakuLayout.verticalGap
            let limit = layout.size.height - gap / 2 - size.height
            let y: CGFloat
            if let free = freeSpace(for: item, height: size.height, interval: interval, limit: limit) {
                y = free
            } else {
                // Wrap in the original packing direction rather than dropping or delaying overflow.
                let bottom = item.mode == .bottom
                var offset = bottom ? bottomOffset : topOffset
                if offset + size.height + gap > layout.size.height { offset = 0 }
                y = bottom ? limit - offset : gap / 2 + offset
                offset += size.height + gap
                if bottom { bottomOffset = offset } else { topOffset = offset }
            }
            let clear = item.time + interval
            if let index = active.firstIndex(where: { $0.top == y && $0.height == size.height && $0.mode == item.mode })
            {
                active[index].start = item.time
                active[index].clear = max(active[index].clear, clear)
            } else {
                let reservation = Reservation(
                    mode: item.mode, top: y, height: size.height, start: item.time,
                    clear: clear, duration: duration)
                active.insert(reservation, at: active.firstIndex { $0.top > y } ?? active.endIndex)
            }
            nextExpiry = min(nextExpiry, item.time + duration)
            return y
        }

        private func freeSpace(for item: DanmakuDTO, height: CGFloat, interval: TimeInterval, limit: CGFloat)
            -> CGFloat?
        {
            let gap = DanmakuLayout.verticalGap
            let fromBottom = item.mode == .bottom
            var y = gap / 2
            var lastSpace: CGFloat?
            for other in active {
                if item.mode.moving, other.mode == item.mode,
                    item.time >= max(other.clear, other.start + interval)
                {
                    continue
                }
                let above = other.top - gap - height
                if y <= above {
                    if !fromBottom { return y }
                    lastSpace = above
                }
                y = max(y, other.top + other.height + gap)
                if y > limit { return lastSpace }
            }
            return fromBottom ? limit : y
        }
    }

    func nextStart(in items: [DanmakuDTO]) -> TimeInterval {
        nextIndex < items.count ? items[nextIndex].time : .infinity
    }

    static func window(_ items: [DanmakuDTO], at second: TimeInterval, duration: TimeInterval) -> Range<Int> {
        guard second.isFinite, second >= 0, duration.isFinite, duration > 0 else { return 0..<0 }
        func upperBound(_ time: TimeInterval) -> Int {
            var low = 0
            var high = items.count
            while low < high {
                let mid = (low + high) / 2
                if items[mid].time <= time { low = mid + 1 } else { high = mid }
            }
            return low
        }
        return upperBound(second - duration)..<upperBound(second)
    }
}
