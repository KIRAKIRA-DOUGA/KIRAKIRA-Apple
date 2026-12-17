import CoreGraphics
import Foundation
import Testing

@testable import KIRAKIRA

struct DanmakuTimelineTests {
    private let singleRow = DanmakuLayout(viewport: CGSize(width: 300, height: 22))
    private let box = CGSize(width: 30, height: 20)

    @Test func seekingAndChangingSpeedUseMediaTimeIncludingSimultaneousMessages() {
        let items = [0.0, 1, 1, 3, 9].map { message($0) }
        #expect(DanmakuTimeline.window(items, at: 1, duration: 6) == 0..<3)
        #expect(DanmakuTimeline.window(items, at: 3, duration: 3) == 1..<4)
        #expect(DanmakuTimeline.window(items, at: 10, duration: 6) == 4..<5)
        #expect(DanmakuTimeline.window(items, at: .nan, duration: 6).isEmpty)
        #expect(DanmakuTimeline.window(items, at: 0, duration: 6) == 0..<1)
    }

    @Test(arguments: [DanmakuPosition.rtl, .ltr])
    func scrollingReusesLanesButPreventsOvertakingAndHeadOnCollisions(_ mode: DanmakuPosition) throws {
        let opposite: DanmakuPosition = mode == .rtl ? .ltr : .rtl
        let items = [
            message(0, mode), message(0.5, mode), message(1, mode, "long"), message(1.1, mode),
            message(3, opposite), message(7.5, opposite),
        ]
        let layout = DanmakuLayout(viewport: CGSize(width: 300, height: 110))
        var timeline = DanmakuTimeline(layout: layout)
        try timeline.prepare(items, from: 0, through: 7.5) { item in
            item.text == "long" ? CGSize(width: 180, height: 20) : box
        }
        #expect(timeline.flights.map(\.top) == [1, 23, 45, 1, 67, 1])
        let first = try #require(timeline.flights.first)
        #expect(first.left(at: 0, width: 300) == (mode == .rtl ? 300 : -30))
        #expect(first.left(at: 3, width: 300) == 135)
        #expect(first.left(at: 6, width: 300) == (mode == .rtl ? -30 : 300))
    }

    @Test func fixedLinesPackFromBothEdgesInsideTheRequestedRegion() throws {
        let layout = DanmakuLayout(viewport: CGSize(width: 300, height: 132), region: 50)
        var timeline = DanmakuTimeline(layout: layout)
        let items = [
            message(0, .top), message(0, .bottom), message(0, .top, "short"), message(0, .bottom, "tiny"),
            message(0, .top),
        ]
        try timeline.prepare(items, from: 0, through: 1) { item in
            CGSize(width: 30, height: item.text == "short" ? 12 : item.text == "tiny" ? 6 : 20)
        }
        #expect(timeline.flights.map(\.top) == [1, 45, 23, 37, 1])
        #expect(timeline.flights.allSatisfy { $0.left(at: 1, width: 300) == 135 })
    }

    @Test(arguments: [DanmakuPosition.top, .bottom], [DanmakuPosition.rtl, .ltr])
    func fixedAndMovingMessagesShareEvenASingleRow(_ fixed: DanmakuPosition, _ moving: DanmakuPosition) throws {
        for modes in [[fixed, moving], [moving, fixed]] {
            let items = modes.map { message(0, $0) }
            var timeline = DanmakuTimeline(layout: singleRow)
            for time in [0.0, 3, 90, 3] {
                try timeline.prepare(items, from: time, through: time + 1) { _ in box }
                #expect(timeline.flights.map(\.index) == (time == 90 ? [] : [0, 1]))
                #expect(timeline.flights.allSatisfy { $0.top == 1 })
            }
        }
    }

    @Test func fullScrollingCapacityDoesNotSuppressPinnedMessages() throws {
        let layout = DanmakuLayout(viewport: CGSize(width: 1400, height: 440))
        let scrolling = (0..<12).flatMap { Array(repeating: message(Double($0) * 0.25), count: 20) }
        let items = scrolling + [message(3, .top), message(3, .bottom)]
        var timeline = DanmakuTimeline(layout: layout)
        try timeline.prepare(items, from: 0, through: 3) { _ in box }
        #expect(timeline.flights.filter { $0.mode.moving }.count == scrolling.count)
        #expect(timeline.flights.suffix(2).map(\.mode) == [.top, .bottom])
    }

    @Test func disabledAndEmptyMessagesConsumeNoSpaceAndSpeedOnlyAffectsScrolling() throws {
        let layout = DanmakuLayout(viewport: CGSize(width: 390, height: 88), speed: 2, modes: [.top, .ltr])
        let items = [
            message(-1, .top), message(0, .rtl), message(0, .top, ""), message(0, .bottom), message(0, .ltr),
            message(0, .top),
        ]
        var timeline = DanmakuTimeline(layout: layout)
        var measured = 0
        try timeline.prepare(items, from: 0, through: 1) { _ in
            measured += 1
            return box
        }
        #expect(measured == 2)
        #expect(timeline.flights.map(\.index) == [4, 5])
        #expect(timeline.flights.map(\.duration) == [3, 4])
        #expect(DanmakuLayout(viewport: CGSize(width: 1366, height: 900), speed: 0.5).scrollDuration == 16)
    }

    @Test func overflowStartsAndExpiresOnItsOriginalSchedule() throws {
        var timeline = DanmakuTimeline(layout: singleRow)
        let items = [message(0, .top), message(1, .bottom), message(5, .bottom), message(90)]
        for (time, expected) in [
            (0.0, [0]), (1, [0, 1]), (4.25, [1]), (5, [2]), (92, [3]), (96, []), (2, [0, 1]), (0, [0]),
        ] {
            try timeline.prepare(items, from: time, through: time + 0.5) { _ in box }
            #expect(timeline.flights.map(\.index) == expected)
        }
    }

    @Test(arguments: DanmakuPosition.allCases)
    func overflowCyclesThroughAllRowsWithoutDelayingOrDropping(_ mode: DanmakuPosition) throws {
        let layout = DanmakuLayout(viewport: CGSize(width: 300, height: 132), region: 50)
        var timeline = DanmakuTimeline(layout: layout)
        let items = Array(repeating: message(0, mode), count: 8)
        try timeline.prepare(items, from: 0, through: 1) { _ in box }
        let rows: [CGFloat] = mode == .bottom ? [45, 23, 1] : [1, 23, 45]
        #expect(timeline.flights.map(\.top) == rows + rows + rows.prefix(2))
        #expect(timeline.flights.allSatisfy { $0.start == 0 })
    }

    @Test func saturatedBurstKeepsEveryIndexWithoutReschedulingOnTheNextTick() throws {
        let items = Array(repeating: message(0), count: 100_000)
        var timeline = DanmakuTimeline(layout: singleRow)
        try timeline.prepare(items, from: 0, through: 1.5) { _ in box }
        try timeline.prepare(items, from: 1, through: 2.5) { _ in
            Issue.record("An existing placement should not be measured again")
            return box
        }
        #expect(timeline.flights.lazy.map(\.index).elementsEqual(items.indices))
    }

    @Test func smallerTextStillUsesAnOpenGapAfterLargeTextOverflows() throws {
        let layout = DanmakuLayout(viewport: CGSize(width: 300, height: 40))
        var timeline = DanmakuTimeline(layout: layout)
        let items = [message(0), message(0), message(0), message(0, font: .small)]
        try timeline.prepare(items, from: 0, through: 1) { item in
            item.fontSize == .small ? CGSize(width: 30, height: 16) : box
        }
        #expect(timeline.flights.map(\.top) == [1, 1, 1, 23])
    }

    @Test func jumpingNearTheEndOfALargeVideoMeasuresOnlyTheLocalWindowOnce() throws {
        let items = (0..<100_000).map { message(Double($0)) }
        var timeline = DanmakuTimeline(layout: singleRow)
        var measured = 0
        for time in [99_998.0, 99_998.0, 99_998.5] {
            try timeline.prepare(items, from: time, through: time + 1) { _ in
                measured += 1
                return box
            }
        }
        #expect(measured == 13)
        #expect(timeline.flights.map(\.index) == Array(99_993...99_999))
        #expect(timeline.nextStart(in: items) == .infinity)
    }

    @Test func shortRewindsPreserveOverlapsAndNeverPrefetchTheEntireFutureAgain() throws {
        let items = (0...25).map { message(Double($0), .top) }
        var timeline = DanmakuTimeline(layout: singleRow)
        for second in 0...18 {
            try timeline.prepare(items, from: Double(second), through: Double(second + 1)) { _ in box }
        }
        #expect(timeline.flights.map(\.index) == [15, 16, 17, 18, 19])
        for time in [13.0, 14, 13, 15, 16] {
            try timeline.prepare(items, from: time, through: time + 0.5) { _ in
                Issue.record("A seek in the recent window must not reshape text")
                return box
            }
            #expect(timeline.flights.map(\.index) == Array((Int(time) - 3)...Int(time)))
            #expect(timeline.nextStart(in: items) == time + 1)
        }
    }

    @Test func mixedDensityKeepsEveryFlightWithinTheDisplayRegion() throws {
        let layout = DanmakuLayout(viewport: CGSize(width: 844, height: 390), speed: 1.6, region: 75)
        let modes: [DanmakuPosition] = [.top, .rtl, .rtl, .ltr, .bottom, .ltr, .rtl]
        let items = (0..<1500).map { index in message(Double(index / 3) / 30, modes[index % modes.count], String(index))
        }
        var timeline = DanmakuTimeline(layout: layout)
        try timeline.prepare(items, from: 0, through: 17) { item in
            let value = Int(item.text) ?? 0
            return CGSize(width: 18 + (value * 43 % 305), height: 14 + (value * 17 % 18))
        }
        let flights = timeline.flights
        #expect(flights.map(\.index) == Array(items.indices))
        #expect(flights.allSatisfy { $0.top >= 1 && $0.top + $0.size.height <= layout.size.height - 1 })
    }
}

struct DanmakuRendererTests {
    private let viewport = CGSize(width: 390, height: 220)

    @Test func overlappingMessagesReachTheRendererAndExpireTogether() async throws {
        let items = (0..<250).map { message(0, .rtl, "弹幕 \($0 % 10)") }
        let renderer = DanmakuRenderer(items: items, layout: DanmakuLayout(viewport: viewport, region: 25))
        let batch = try await renderer.batch(at: 0)
        #expect(batch.sprites.map(\.flight.index) == Array(items.indices))
        #expect(try await renderer.batch(at: 6).sprites.isEmpty)
    }

    @Test func prefetchesOnlyUpcomingMessagesAndReusesImagesOnPlaybackAndRewind() async throws {
        let items = [message(0), message(1.5), message(10, .bottom)]
        let renderer = DanmakuRenderer(items: items, layout: DanmakuLayout(viewport: viewport))
        let initial = try await renderer.batch(at: 0)
        #expect(initial.sprites.map(\.flight.index) == [0, 1])
        #expect(initial.refreshAt == 6)
        let first = try #require(initial.sprites.first)
        let advancing = try await renderer.batch(at: 2)
        #expect(advancing.sprites.first?.image === first.image)
        let quiet = try await renderer.batch(at: 8)
        #expect(quiet.sprites.isEmpty)
        #expect(quiet.refreshAt > 8 && quiet.refreshAt < 10)
        let seek = try await renderer.batch(at: 10)
        #expect(seek.sprites.map(\.flight.index) == [2])
        let rewind = try await renderer.batch(at: 0)
        #expect(rewind.sprites.map(\.flight.index) == [0, 1])
        #expect(try await renderer.batch(at: .nan).sprites.isEmpty)
    }

    @Test func textCacheRespectsColorAndRainbowAndDoesNotRasterizeWhitespace() async throws {
        let label = "弹幕 👩🏽‍🚀 Hello"
        let items = [
            message(0, .top, " \n\t "), message(0, .top, label), message(0, .bottom, label, color: "FFF8"),
            message(0, .top, label, color: "000F"), message(0, .top, label, rainbow: true),
        ]
        let renderer = DanmakuRenderer(items: items, layout: DanmakuLayout(viewport: viewport))
        let sprites = try await renderer.batch(at: 0).sprites
        try #require(sprites.count == 4)
        #expect(sprites[0].image === sprites[1].image)
        func pixels(_ sprite: DanmakuSprite) throws -> Data {
            try #require(sprite.image.dataProvider?.data) as Data
        }
        let white = try pixels(sprites[0])
        #expect(white.contains { $0 != 0 })
        #expect(try pixels(sprites[2]) != white)
        #expect(try pixels(sprites[3]) != white)
    }

    @Test func extremeTextSizesFitTheRegionAndLimitTextureWidth() async throws {
        let layout = DanmakuLayout(viewport: CGSize(width: 340, height: 180), displayScale: 3, fontScale: 2, region: 25)
        let label = String(repeating: "👩🏽‍🚀中文🧑‍🎨", count: 1000)
        let items = [message(0, .top, label), message(4, .rtl, label)]
        let renderer = DanmakuRenderer(items: items, layout: layout)
        let fixed = try #require(try await renderer.batch(at: 0).sprites.first)
        let scrolling = try #require(try await renderer.batch(at: 4).sprites.first)
        #expect(fixed.flight.size.width <= layout.size.width)
        #expect(scrolling.flight.size.width > fixed.flight.size.width)
        for sprite in [fixed, scrolling] {
            #expect(sprite.flight.size.height + 2 <= layout.size.height)
            #expect(sprite.image.width <= 4096)
            #expect(sprite.image.height == Int(sprite.flight.size.height * 3))
        }
    }

    @Test func cancelledWindowDoesNotPreventTheNextSeek() async throws {
        let renderer = DanmakuRenderer(items: [message(0), message(90)], layout: DanmakuLayout(viewport: viewport))
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await renderer.batch(at: 0)
        }
        await #expect(throws: CancellationError.self) { try await cancelled.value }
        let latest = try await renderer.batch(at: 90)
        #expect(latest.sprites.map(\.flight.index) == [1])
    }
}

private func message(
    _ time: Double, _ mode: DanmakuPosition = .rtl, _ text: String = "测试",
    color: String = "#FFFFFF", rainbow: Bool = false, font: DanmakuFontSize = .medium
) -> DanmakuDTO {
    DanmakuDTO(
        _id: String(time), text: text, color: color, fontSize: font, mode: mode, time: time, enableRainbow: rainbow)
}
