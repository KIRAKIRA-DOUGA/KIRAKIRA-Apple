import CoreGraphics
import Testing

@testable import KIRAKIRA

@MainActor
struct VideoPullDismissalTests {
    @Test func edgeBackCommitsOnceAndDoesNotBecomeADownwardPull() throws {
        let pull = VideoPullDismissal()
        pull.beginEdge(width: 402)
        pull.moveEdge(134)
        #expect(!pull.end(translation: 200, velocity: 1200))
        #expect(pull.endEdge(translation: 134, velocity: 0))
        #expect(pull.fromEdge && pull.distance == 0)
        #expect(!pull.endEdge(translation: 220, velocity: 1000))
        let token = try #require(pull.requestClose())
        #expect(pull.requestClose() == nil)
        pull.reset()
        pull.dismiss(token) { Issue.record("A stale gesture dismissed the next video") }
        #expect(!pull.fromEdge && pull.phase == .idle)
    }

    @Test func edgeBackCanReverseOrCancelAndRetry() {
        let pull = VideoPullDismissal()
        pull.beginEdge(width: 402)
        #expect(!pull.endEdge(translation: 100, velocity: 0))
        pull.beginEdge(width: 402)
        pull.moveEdge(210)
        #expect(!pull.endEdge(translation: 160, velocity: 0))
        pull.beginEdge(width: 402)
        pull.cancel()
        #expect(!pull.endEdge(translation: 200, velocity: 1100))
        pull.beginEdge(width: 402)
        #expect(pull.endEdge(translation: 40, velocity: 1100))
    }

    @Test func onlyPredominantlyDownwardPansBegin() {
        #expect(!VideoPullDismissal.isDownward(.zero))
        #expect(!VideoPullDismissal.isDownward(CGPoint(x: 0, y: -20)))
        #expect(!VideoPullDismissal.isDownward(CGPoint(x: 16, y: 20)))
        #expect(!VideoPullDismissal.isDownward(CGPoint(x: -16, y: 19)))
        #expect(VideoPullDismissal.isDownward(CGPoint(x: -16, y: 21)))
    }

    @Test(arguments: [(400.0, 100.0), (800.0, 144.0), (1200.0, 160.0)])
    func distanceThreshold(height: Double, threshold: Double) {
        let pull = VideoPullDismissal()
        pull.begin(height: height)
        pull.move(10)
        #expect(pull.distance == 0)
        #expect(!pull.end(translation: threshold - 1, velocity: 0))
        #expect(pull.phase == .idle && pull.distance == 0)
        pull.begin(height: height)
        #expect(pull.end(translation: threshold, velocity: 0))
        #expect(pull.phase == .committed)
        #expect(!pull.end(translation: threshold, velocity: 1000))
    }

    @Test func flickNeedsBothSpeedAndTravel() {
        let pull = VideoPullDismissal()
        pull.begin(height: 800)
        #expect(!pull.end(translation: 23, velocity: 1200))
        pull.begin(height: 800)
        #expect(!pull.end(translation: 30, velocity: 900))
        pull.begin(height: 800)
        #expect(pull.end(translation: 24, velocity: 901))
    }

    @Test func dismissIgnoresDuplicateAndInvalidatedCompletions() throws {
        let pull = VideoPullDismissal()
        var dismissals = 0
        pull.begin(height: 874)
        #expect(pull.end(translation: 215, velocity: 0))
        let token = try #require(pull.requestClose())
        #expect(pull.requestClose() == nil)
        pull.dismiss(token) { dismissals += 1 }
        pull.dismiss(token) { dismissals += 1 }
        #expect(dismissals == 1 && pull.isLeaving)

        pull.reset()
        pull.begin(height: 874)
        #expect(pull.end(translation: 215, velocity: 0))
        let stale = try #require(pull.requestClose())
        pull.reset() // The account changed while waiting for PiP.
        #expect(!pull.isLeaving && pull.distance == 0)
        let buttonClose = try #require(pull.requestClose())
        pull.dismiss(stale) { dismissals += 1 }
        #expect(dismissals == 1 && pull.isLeaving)
        pull.dismiss(buttonClose) { dismissals += 1 }
        #expect(dismissals == 2)
    }

    @Test func reversingAndInterruptionCancelEvenPastThreshold() {
        let pull = VideoPullDismissal()
        pull.begin(height: 800)
        pull.move(240)
        #expect(pull.progress == 1)
        #expect(!pull.end(translation: 200, velocity: 0))
        pull.begin(height: 800)
        #expect(!pull.end(translation: 200, velocity: -500))
        pull.begin(height: 800)
        pull.move(240)
        pull.cancel()
        pull.move(250)
        #expect(!pull.end(translation: 260, velocity: 1200))
        #expect(pull.phase == .idle && pull.progress == 0)
    }
}
