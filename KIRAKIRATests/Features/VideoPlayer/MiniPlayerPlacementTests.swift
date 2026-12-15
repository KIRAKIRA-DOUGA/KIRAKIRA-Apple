import CoreGraphics
import Testing

@testable import KIRAKIRA

struct MiniPlayerPlacementTests {
    private let safeArea = CGRect(x: 12, y: 70, width: 360, height: 680)

    @Test(arguments: [CGFloat(226), 300, 380])
    func floatingControlsScaleTogether(width: CGFloat) {
        let size = CGSize(width: width, height: width * 9 / 16)
        let layout = MiniPlayerControlLayout(size: size)
        #expect(layout.showsTimeline && layout.showsSkips)
        #expect(layout.close.size == layout.expand.size)
        #expect(layout.backward.size == layout.forward.size)
        #expect(layout.close.width < layout.backward.width && layout.backward.width < layout.play.width)
        #expect(abs(layout.play.midX - width / 2) < 0.01)
        #expect(abs(layout.backward.midX + layout.forward.midX - width) < 0.01)
        #expect(layout.backward.maxX < layout.play.minX && layout.play.maxX < layout.forward.minX)
        #expect(layout.close.maxY < layout.backward.minY)
        #expect(layout.play.maxY < layout.timeline.midY)
    }

    @Test func smallPanelsKeepWindowActionsClearOfPlayback() {
        for size in [CGSize(width: 156, height: 88), CGSize(width: 110, height: 190)] {
            let layout = MiniPlayerControlLayout(size: size)
            #expect(!layout.showsSkips)
            #expect(!layout.play.intersects(layout.close) && !layout.play.intersects(layout.expand))
            #expect(CGRect(origin: .zero, size: size).contains(layout.play))
        }
    }

    @Test func resistanceIsContinuousAndBounded() {
        func limited(_ value: CGFloat) -> CGFloat {
            MiniPlayerPlacement.resisted(value, lower: 50, upper: 400, limit: 40)
        }
        #expect(limited(50) == 50 && limited(175) == 175 && limited(400) == 400)
        #expect(limited(10) == 30 && limited(440) == 420)
        #expect(limited(-1_000) > 10 && limited(1_000) < 440)
    }

    @Test func scalingKeepsTheVideoUnderTheFinger() {
        let frame = CGRect(x: 20, y: 80, width: 360, height: 200)
        let result = MiniPlayerPlacement.dragged(frame, grab: CGPoint(x: 110, y: 230),
                                                 offset: CGPoint(x: 30, y: 150), scale: 0.75)
        #expect(result.minX + result.width / 4 == 140)
        #expect(result.minY + result.height * 0.75 == 380)
    }

    @Test(arguments: [true, false], MiniPlayerPlacement.VerticalDock.allCases)
    func resizeKeepsDockEvenAtFullWidth(right: Bool, vertical: MiniPlayerPlacement.VerticalDock) {
        var placement = MiniPlayerPlacement(right: right, vertical: vertical)
        placement.resize(to: 500, in: safeArea, aspect: 16 / 9)
        #expect(placement.preferredWidth == safeArea.width)
        placement.resize(to: 100, in: safeArea, aspect: 16 / 9)
        let small = placement.frame(in: safeArea, aspect: 16 / 9)
        #expect(small.width > 0 && small.width < safeArea.width)
        #expect(small.minX == (right ? safeArea.maxX - small.width : safeArea.minX))
        switch vertical {
        case .top: #expect(small.minY == safeArea.minY)
        case .middle: #expect(small.midY == safeArea.midY)
        case .bottom: #expect(small.maxY == safeArea.maxY)
        }
        #expect(!placement.tucked)
    }

    @Test(arguments: [CGFloat(136), 240, 380])
    func regrabbingASpringStartsAtTheVisibleWidth(width: CGFloat) {
        let placement = MiniPlayerPlacement()
        #expect(placement.pinchWidth(from: width, scale: 1, in: safeArea, aspect: 16 / 9) == width)
        let larger = placement.pinchWidth(from: width, scale: 1.5, in: safeArea, aspect: 16 / 9)
        #expect(larger > width && larger <= width * 1.5)
    }

    @Test(arguments: [true, false], [true, false])
    func respectsCornersAndShrinksAboveTheKeyboard(right: Bool, bottom: Bool) {
        let placement = MiniPlayerPlacement(right: right, vertical: bottom ? .bottom : .top, preferredWidth: 320)
        let aboveKeyboard = CGRect(x: 12, y: 70, width: 360, height: 144)
        let small = placement.frame(in: aboveKeyboard, aspect: 16 / 9)
        let normal = placement.frame(in: safeArea, aspect: 16 / 9)
        #expect(aboveKeyboard.contains(small) && small.width == 256)
        #expect(safeArea.contains(normal) && normal.width == 320)
        #expect(normal.minX == (right ? 52 : 12))
        #expect(normal.minY == (bottom ? 570 : 70))
    }

    @Test func flickAcrossScreenDoesNotHideUntilPushedPastEdge() {
        var placement = MiniPlayerPlacement()
        let start = placement.frame(in: safeArea, aspect: 16 / 9)
        placement.settle(start, velocity: CGPoint(x: -1600, y: -2600), in: safeArea, allowTuck: true)
        #expect(!placement.right && placement.vertical == .top && !placement.tucked)
        let outside = placement.frame(in: safeArea, aspect: 16 / 9).offsetBy(dx: -100, dy: 0)
        placement.settle(outside, velocity: .zero, in: safeArea, allowTuck: true)
        #expect(placement.tucked)
        placement.settle(outside, velocity: .zero, in: safeArea, allowTuck: false)
        #expect(!placement.tucked)
    }

    @Test(arguments: [true, false])
    func tuckingNearMiddleSnapsBothHandleAndPictureToMiddle(right: Bool) {
        let bounds = CGRect(x: 0, y: 0, width: 384, height: 820)
        let frame = CGRect(x: right ? 280 : -96, y: 245, width: 200, height: 112)
        var placement = MiniPlayerPlacement()
        placement.settle(frame, velocity: .zero, in: safeArea, allowTuck: true)
        let tucked = placement.tuckedFrame(in: safeArea, bounds: bounds, size: frame.size)
        #expect(placement.tucked && placement.right == right)
        #expect(tucked.size == frame.size)
        #expect(tucked.midY == safeArea.midY)
        #expect(right ? tucked.minX >= bounds.maxX : tucked.maxX <= bounds.minX)
        let handle = placement.handleFrame(in: safeArea, bounds: bounds, pictureHeight: tucked.height)
        #expect(bounds.contains(handle) && !handle.isEmpty)
        #expect(handle.midY == safeArea.midY)
        #expect(right ? handle.maxX == bounds.maxX : handle.minX == bounds.minX)
    }

    @Test(arguments: [true, false], [true, false])
    func tuckingFromACornerPreservesTheEdgeAndRestoresTheFullPicture(right: Bool, bottom: Bool) {
        let bounds = CGRect(x: 0, y: 0, width: 384, height: 820)
        var placement = MiniPlayerPlacement(right: right, vertical: bottom ? .bottom : .top, preferredWidth: 320)
        let picture = placement.frame(in: safeArea, aspect: 16 / 9)
        let release = picture.offsetBy(dx: right ? 160 : -160, dy: 0)
        placement.settle(release, velocity: .zero, in: safeArea, allowTuck: true)
        let tucked = placement.tuckedFrame(in: safeArea, bounds: bounds, size: picture.size)
        #expect(placement.tucked)
        #expect(bottom ? tucked.maxY == picture.maxY : tucked.minY == picture.minY)
        #expect(tucked.size == picture.size)
        let handle = placement.handleFrame(in: safeArea, bounds: bounds, pictureHeight: tucked.height)
        #expect(handle.midY == picture.midY)
        placement.tucked = false
        #expect(placement.frame(in: safeArea, aspect: 16 / 9) == picture)
    }

    @Test(arguments: [true, false])
    func slidingThenPullingOutUsesSameSideAndHeight(right: Bool) {
        let bounds = CGRect(x: 0, y: 0, width: 384, height: 820)
        var placement = MiniPlayerPlacement(right: right, tucked: true, preferredWidth: 240)
        let size = placement.size(in: safeArea, aspect: 16 / 9)
        let handle = placement.handleFrame(in: safeArea, bounds: bounds, pictureHeight: size.height)
        let drag = MiniPlayerHandleDrag(
            start: handle, right: right, initialDirection: CGPoint(x: 2, y: -10), pictureHeight: size.height
        )
        let slide = CGPoint(x: right ? -18 : 18, y: safeArea.midY - handle.midY)
        let center = drag.handleCenter(translation: slide, in: safeArea)
        #expect(center == safeArea.midY && drag.pullDistance(slide) == 0)
        placement.settleVertically(
            handle.offsetBy(dx: 0, dy: slide.y), velocity: 0, in: safeArea, span: drag.span
        )
        #expect(placement.tucked && placement.vertical == .middle && placement.right == right)
        let start = placement.tuckedFrame(in: safeArea, bounds: bounds, size: size)
        let pull = drag.pullDistance(CGPoint(x: right ? -92 : 92, y: slide.y))
        let picture = drag.pictureFrame(from: start, pull: pull, centerY: center, in: safeArea, bounds: bounds)
        #expect(drag.shouldReveal(pull: pull, velocity: .zero))
        #expect(picture.midY == center && picture.size == size)
        #expect(bounds.intersection(picture).width == pull)
        placement.settle(picture, velocity: .zero, in: safeArea, allowTuck: false)
        #expect(!placement.tucked && placement.vertical == .middle && placement.right == right)
    }

    @Test(arguments: [MiniPlayerPlacement.VerticalDock.top, .bottom])
    func pullingOutFromTopOrBottomStartsAlignedWithoutJumping(vertical: MiniPlayerPlacement.VerticalDock) {
        let bounds = CGRect(x: 0, y: 0, width: 384, height: 820)
        let aspect: CGFloat = 9 / 16
        var placement = MiniPlayerPlacement(right: true, vertical: vertical, tucked: true, preferredWidth: 160)
        let size = placement.size(in: safeArea, aspect: aspect)
        let start = placement.tuckedFrame(in: safeArea, bounds: bounds, size: size)
        let handle = placement.handleFrame(in: safeArea, bounds: bounds, pictureHeight: size.height)
        #expect(abs(handle.midY - start.midY) < 0.01)

        let drag = MiniPlayerHandleDrag(
            start: handle, right: true, initialDirection: CGPoint(x: -10, y: 0), pictureHeight: size.height
        )
        let center = drag.handleCenter(translation: CGPoint(x: -50, y: 0), in: safeArea)
        let pulled = drag.pictureFrame(from: start, pull: 50, centerY: center, in: safeArea, bounds: bounds)
        #expect(abs(pulled.midY - handle.midY) < 0.01)

        let opposite: CGFloat = vertical == .top ? 1 : -1
        let toOpposite = opposite * (safeArea.height - drag.span)
        let movedCenter = drag.handleCenter(translation: CGPoint(x: 0, y: toOpposite), in: safeArea)
        let movedHandle = CGRect(x: handle.minX, y: movedCenter - handle.height / 2,
                                 width: handle.width, height: handle.height)
        placement.settleVertically(movedHandle, velocity: 0, in: safeArea, span: drag.span)
        #expect(placement.vertical == (vertical == .top ? .bottom : .top))
    }

    @Test(arguments: [MiniPlayerPlacement.VerticalDock.top, .bottom])
    func shortVideoKeepsHandleInsideAreaAndPullsWithoutJumping(vertical: MiniPlayerPlacement.VerticalDock) {
        let bounds = CGRect(x: 0, y: 0, width: 384, height: 820)
        let placement = MiniPlayerPlacement(right: true, vertical: vertical, tucked: true, preferredWidth: 160)
        let size = placement.size(in: safeArea, aspect: 21 / 9)
        #expect(size.height < 96)
        let start = placement.tuckedFrame(in: safeArea, bounds: bounds, size: size)
        let handle = placement.handleFrame(in: safeArea, bounds: bounds, pictureHeight: size.height)
        #expect(handle.minY >= safeArea.minY && handle.maxY <= safeArea.maxY)

        let drag = MiniPlayerHandleDrag(
            start: handle, right: true, initialDirection: CGPoint(x: -10, y: 0), pictureHeight: size.height
        )
        let center = drag.handleCenter(translation: CGPoint(x: -50, y: 0), in: safeArea)
        let pulled = drag.pictureFrame(from: start, pull: 50, centerY: center, in: safeArea, bounds: bounds)
        #expect(abs(pulled.minY - start.minY) < 0.01)
    }

    @Test(arguments: [true, false])
    func pullThresholdAndReversal(right: Bool) {
        let sign: CGFloat = right ? -1 : 1
        let drag = MiniPlayerHandleDrag(start: .zero, right: right, initialDirection: CGPoint(x: 10 * sign, y: 1))
        #expect(!drag.shouldReveal(pull: 20, velocity: .zero))
        #expect(drag.shouldReveal(pull: 20, velocity: CGPoint(x: 750 * sign, y: 0)))
        #expect(!drag.shouldReveal(pull: 20, velocity: CGPoint(x: 500 * sign, y: 800)))
        #expect(!drag.shouldReveal(pull: 60, velocity: CGPoint(x: -500 * sign, y: 0)))
    }

    @Test func verticalFlickProjectsToNextDockAndPreservesItWhenSpaceIsLimited() {
        var placement = MiniPlayerPlacement(vertical: .middle, preferredWidth: 320)
        let frame = placement.frame(in: safeArea, aspect: 16 / 9)
        placement.settleVertically(frame, velocity: -900, in: safeArea)
        #expect(placement.vertical == .top)
        placement.settleVertically(frame, velocity: 900, in: safeArea)
        #expect(placement.vertical == .bottom)
        placement.settleVertically(frame, velocity: 0, in: safeArea)
        let narrow = CGRect(x: 12, y: 70, width: 360, height: 144)
        placement.settleVertically(placement.frame(in: narrow, aspect: 16 / 9), velocity: 800, in: narrow)
        #expect(placement.vertical == .middle)
        #expect(placement.frame(in: safeArea, aspect: 16 / 9).midY == safeArea.midY)
    }
}
