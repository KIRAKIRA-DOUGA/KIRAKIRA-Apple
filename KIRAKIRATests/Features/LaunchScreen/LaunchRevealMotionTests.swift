import SwiftUI
import Testing
@testable import KIRAKIRA

@Suite
struct LaunchRevealMotionTests {
    private let geometry = LaunchRevealGeometry(windowSize: CGSize(width: 393, height: 852))

    @Test
    func unscaledLogoMatchesStoryboard() {
        let logoBounds = CGRect(x: (393 - 128) / 2, y: (852 - 128) / 2, width: 128, height: 128)
        #expect(logoBounds.contains(geometry.logoPath(scale: 1).boundingRect))
    }

    @Test
    func shrinkEndsAtSpringsFirstArrival() {
        let spring = LaunchRevealMotion.shrinkSpring
        #expect(abs(spring.stiffness - 800) <= 5)
        #expect(abs(spring.dampingRatio - 0.6) <= 1e-9)
        #expect(abs(LaunchRevealMotion.shrinkDuration - 0.0979) <= 0.0005)

        let target = LaunchRevealMotion.shrinkScale
        let end = spring.value(fromValue: 1.0, toValue: target, initialVelocity: 0, time: LaunchRevealMotion.shrinkDuration)
        #expect(abs(end - target) <= 1e-6)

        var previous = 1.0
        for step in 1..<20 {
            let time = LaunchRevealMotion.shrinkDuration * Double(step) / 20
            let value = spring.value(fromValue: 1.0, toValue: target, initialVelocity: 0, time: time)
            #expect(value < previous)
            #expect(value > target)
            previous = value
        }
    }

    @Test
    func revealScalesGrowFromShrunkenLogoToEndScale() {
        let scales = LaunchRevealMotion.revealScales(endScale: geometry.endScale)
        #expect(scales.count == LaunchRevealMotion.revealKeyframeCount + 1)
        #expect(abs((scales.first ?? 0) - LaunchRevealMotion.shrinkScale) <= 1e-9)
        #expect(abs((scales.last ?? 0) - geometry.endScale) <= 1e-6)
        for (smaller, larger) in zip(scales, scales.dropFirst()) {
            #expect(larger > smaller)
            #expect(larger / smaller < 1.09)
        }
    }

    @Test
    func finalStarContainsWindow() {
        let star = geometry.logoPath(scale: geometry.endScale)
        for corner in [CGPoint(x: 0, y: 0), CGPoint(x: 393, y: 0), CGPoint(x: 0, y: 852), CGPoint(x: 393, y: 852)] {
            #expect(star.contains(corner))
        }
    }

    @Test
    func fadesStartInRevealOrder() {
        #expect(LaunchRevealMotion.iconFadeStart > LaunchRevealMotion.shrinkDuration)
        #expect(LaunchRevealMotion.iconFadeStart < LaunchRevealMotion.backgroundFadeStart)
        #expect(LaunchRevealMotion.backgroundFadeStart < LaunchRevealMotion.duration)
        // The fill has gone before the outline starts dissolving.
        #expect(
            LaunchRevealMotion.iconFadeStart + LaunchRevealMotion.fadeSpring.settlingDuration
                < LaunchRevealMotion.backgroundFadeStart
        )
    }
}
